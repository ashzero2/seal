package app.shuin.spike

import android.util.Log
import app.shuin.core.EditOutcome
import app.shuin.core.FormatCommand
import app.shuin.core.NoteFilter
import app.shuin.core.NoteSort
import app.shuin.core.ShuinStore
import app.shuin.core.TextFormat
import java.io.File

// Drives the store facade end to end (Kotlin -> JNI -> Swift NoteStore -> SQLite) and logs a verdict.
object FacadeCheck {
    private var total = 0
    private var failures = 0

    private fun expect(ok: Boolean, what: String) {
        total++
        if (!ok) {
            failures++
            Log.e(Bench.TAG, "FACADE FAIL: $what")
        }
    }

    fun run(dir: File): String {
        total = 0
        failures = 0
        val db = File(dir, "facade.db")
        listOf("", "-wal", "-shm").forEach { File(db.path + it).delete() }
        val t0 = System.nanoTime()
        ShuinStore(db.path).use { s ->
            val groceries = s.create("# Groceries\n#home/errands milk and eggs")
            val plan = s.create("# Plan 🦭\n#work/shuin\n- [ ] ship android")
            val loose = s.create("An untagged thought about android")
            expect(groceries.title == "Groceries" && groceries.body!!.startsWith("# Groceries"), "create returns the note")
            expect(s.notes().size == 3, "three notes listed")
            expect(s.note(plan.id)?.body == "# Plan 🦭\n#work/shuin\n- [ ] ship android", "body round-trips with emoji")
            expect(s.note(plan.id)?.title == "Plan 🦭", "title derived in Swift")
            expect(s.notes().all { it.body == null }, "list rows carry no body")

            expect(s.notes(NoteFilter.Tag("home")).map { it.id } == listOf(groceries.id), "tag filter")
            expect(s.notes(NoteFilter.Tag("work/shuin")).map { it.id } == listOf(plan.id), "nested tag filter")
            expect(s.notes(NoteFilter.Untagged).map { it.id } == listOf(loose.id), "untagged filter")
            expect(s.notes(NoteFilter.Todo).map { it.id } == listOf(plan.id), "todo filter")
            expect(s.notes(search = "android").size == 2, "full-text search")
            expect(s.notes(sort = NoteSort.TITLE).map { it.title }.first() == "An untagged thought about android", "title sort")

            val tree = s.tagTree()
            expect(tree.map { it.name } == listOf("home", "work"), "tag tree roots: ${tree.map { it.name }}")
            expect(tree.first().children.map { it.path } == listOf("home/errands"), "tag tree children")
            val counts = s.counts()
            expect(counts.all == 3 && counts.untagged == 1 && counts.todo == 1, "sidebar counts: $counts")

            s.setPinned(loose.id, true)
            expect(s.notes(NoteFilter.Pinned).map { it.id } == listOf(loose.id), "pin")
            s.trash(groceries.id)
            expect(s.counts().all == 2 && s.counts().trash == 1, "trash moves it out of all notes")
            expect(s.notes(NoteFilter.Trash).map { it.id } == listOf(groceries.id), "trash filter")
            val exported = s.exportNotes()
            expect(exported.map { it.fileName } == listOf("Plan 🦭.md", "An untagged thought about android.md"),
                "export skips Trash and names files: ${exported.map { it.fileName }}")
            expect(exported.first().body == s.note(plan.id)?.body, "export carries the body")
            expect(s.purgeTrash(System.currentTimeMillis() - 60_000) == 0, "purge keeps notes trashed after the cutoff")
            s.restore(groceries.id)
            expect(s.counts().all == 3, "restore")
            s.deleteForever(loose.id)
            expect(s.note(loose.id) == null && s.counts().all == 2, "delete forever")
            s.trash(groceries.id)
            expect(s.purgeTrash(System.currentTimeMillis() + 60_000) == 1 && s.note(groceries.id) == null,
                "purge deletes notes trashed before the cutoff")

            val base = s.note(plan.id)!!.body!!
            val typed = base.replace("ship android", "ship android today")
            expect(s.commitEdit(plan.id, base, typed) == EditOutcome.Saved, "plain save")
            val stale = base.replace("# Plan", "# Big plan")  // typed on the old text after the save above
            val merged = s.commitEdit(plan.id, base, stale)
            expect(merged == EditOutcome.Merged("# Big plan 🦭\n#work/shuin\n- [ ] ship android today"), "merge: $merged")
            val clash = base.replace("ship android", "ship ios")
            val conflicted = s.commitEdit(plan.id, base, clash)
            expect(conflicted is EditOutcome.Conflicted && s.note((conflicted as EditOutcome.Conflicted).copyId)
                ?.body?.contains("ship ios") == true, "conflict keeps a copy: $conflicted")
            expect(s.commitEdit("no-such-id", "", "x") == EditOutcome.Missing, "missing note")
        }

        val thrown = runCatching { ShuinStore("/proc/no/such/dir/x.db") }.exceptionOrNull()
        expect(thrown is IllegalStateException, "a Swift error arrives as IllegalStateException: $thrown")
        val closed = ShuinStore(db.path).also { it.close() }
        expect(runCatching { closed.counts() }.exceptionOrNull() is IllegalStateException, "closed store refuses calls")

        checkFormat()

        val ms = (System.nanoTime() - t0) / 1e6
        return "FACADE ${total - failures}/$total passed in %.0f ms".format(ms)
    }

    // The rules themselves run against spec/fixtures in ShuinFixtureCheck; these check the wrapper's encoding.
    private fun checkFormat() {
        fun apply(text: String, start: Int, end: Int, command: FormatCommand): Pair<String, IntRange>? =
            TextFormat.edit(command, text, start, end)?.let {
                text.replaceRange(it.rangeStart, it.rangeEnd, it.replacement) to it.selectionStart..it.selectionEnd
            }

        expect(apply("hello world", 6, 11, FormatCommand.Bold) == ("hello **world**" to 8..13), "bold wraps the selection")
        expect(apply("hello world", 11, 6, FormatCommand.Bold) == ("hello **world**" to 8..13), "a reversed selection")
        val emoji = apply("🦭 seal", 3, 7, FormatCommand.Italic)
        expect(emoji == ("🦭 *seal*" to 4..8), "UTF-16 offsets after an emoji: $emoji")
        expect(apply("a\nb", 0, 3, FormatCommand.TodoList)?.first == "- [ ] a\n- [ ] b", "lines across a newline")
        expect(apply("Plan", 0, 0, FormatCommand.Heading(2))?.first == "## Plan", "heading level crosses")
        expect(apply("a", 1, 1, FormatCommand.Outdent) == null, "no edit is null")
        expect(apply("x", 0, 1, FormatCommand.Link) == ("[x](url)" to 4..7), "link selects the url")
    }
}
