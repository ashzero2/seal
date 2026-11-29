package app.seal.spike

import android.util.Log
import app.seal.core.EditOutcome
import app.seal.core.NoteFilter
import app.seal.core.NoteSort
import app.seal.core.SealStore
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
        SealStore(db.path).use { s ->
            val groceries = s.create("# Groceries\n#home/errands milk and eggs")
            val plan = s.create("# Plan 🦭\n#work/seal\n- [ ] ship android")
            val loose = s.create("An untagged thought about android")
            expect(groceries.title == "Groceries" && groceries.body!!.startsWith("# Groceries"), "create returns the note")
            expect(s.notes().size == 3, "three notes listed")
            expect(s.note(plan.id)?.body == "# Plan 🦭\n#work/seal\n- [ ] ship android", "body round-trips with emoji")
            expect(s.note(plan.id)?.title == "Plan 🦭", "title derived in Swift")
            expect(s.notes().all { it.body == null }, "list rows carry no body")

            expect(s.notes(NoteFilter.Tag("home")).map { it.id } == listOf(groceries.id), "tag filter")
            expect(s.notes(NoteFilter.Tag("work/seal")).map { it.id } == listOf(plan.id), "nested tag filter")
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
            s.restore(groceries.id)
            expect(s.counts().all == 3, "restore")
            s.deleteForever(loose.id)
            expect(s.note(loose.id) == null && s.counts().all == 2, "delete forever")

            val base = s.note(plan.id)!!.body!!
            val typed = base.replace("ship android", "ship android today")
            expect(s.commitEdit(plan.id, base, typed) == EditOutcome.Saved, "plain save")
            val stale = base.replace("# Plan", "# Big plan")  // typed on the old text after the save above
            val merged = s.commitEdit(plan.id, base, stale)
            expect(merged == EditOutcome.Merged("# Big plan 🦭\n#work/seal\n- [ ] ship android today"), "merge: $merged")
            val clash = base.replace("ship android", "ship ios")
            val conflicted = s.commitEdit(plan.id, base, clash)
            expect(conflicted is EditOutcome.Conflicted && s.note((conflicted as EditOutcome.Conflicted).copyId)
                ?.body?.contains("ship ios") == true, "conflict keeps a copy: $conflicted")
            expect(s.commitEdit("no-such-id", "", "x") == EditOutcome.Missing, "missing note")
        }

        val thrown = runCatching { SealStore("/proc/no/such/dir/x.db") }.exceptionOrNull()
        expect(thrown is IllegalStateException, "a Swift error arrives as IllegalStateException: $thrown")
        val closed = SealStore(db.path).also { it.close() }
        expect(runCatching { closed.counts() }.exceptionOrNull() is IllegalStateException, "closed store refuses calls")

        val ms = (System.nanoTime() - t0) / 1e6
        return "FACADE ${total - failures}/$total passed in %.0f ms".format(ms)
    }
}
