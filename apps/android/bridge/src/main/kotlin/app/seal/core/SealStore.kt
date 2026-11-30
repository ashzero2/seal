package app.seal.core

import org.json.JSONArray
import org.json.JSONObject

// Typed Kotlin view of the shared NoteStore. Safe to call from any thread (GRDB serializes writes);
// keep calls off the main thread. Every rule and merge decision happens in Swift.

data class NoteRow(
    val id: String,
    val title: String,
    val preview: String,
    val pinned: Boolean,
    val archived: Boolean,
    val trashed: Boolean,
    val hasOpenTodo: Boolean,
    val createdAt: Long,
    val updatedAt: Long,
    /** Only filled by [SealStore.note] and [SealStore.create]. */
    val body: String? = null,
)

data class ExportedNote(val fileName: String, val body: String)

data class TagNode(val name: String, val path: String, val count: Int, val children: List<TagNode>)

data class SidebarCounts(val all: Int, val untagged: Int, val todo: Int, val today: Int, val pinned: Int, val trash: Int)

sealed interface NoteFilter {
    val code: Int
    data object All : NoteFilter { override val code = 0 }
    data object Untagged : NoteFilter { override val code = 1 }
    data object Todo : NoteFilter { override val code = 2 }
    data object Today : NoteFilter { override val code = 3 }
    data object Pinned : NoteFilter { override val code = 4 }
    data object Archive : NoteFilter { override val code = 5 }
    data object Trash : NoteFilter { override val code = 6 }
    /** Includes descendants: `Tag("work")` matches `work/projects`. */
    data class Tag(val path: String) : NoteFilter { override val code = 7 }
}

enum class NoteSort { UPDATED, CREATED, TITLE }

sealed interface EditOutcome {
    data object Saved : EditOutcome
    /** Typed text merged with a change that landed meanwhile; the editor must adopt [body]. */
    data class Merged(val body: String) : EditOutcome
    /** Stored text stands (adopt [body]); the typed text was kept as the note [copyId]. */
    data class Conflicted(val body: String, val copyId: String) : EditOutcome
    data object Missing : EditOutcome
}

class SealStore(path: String) : AutoCloseable {
    private var handle = SealCore.storeOpen(path)

    private fun live(): Long = handle.also { check(it != 0L) { "store is closed" } }

    fun notes(
        filter: NoteFilter = NoteFilter.All, search: String = "", sort: NoteSort = NoteSort.UPDATED, limit: Int = 0,
    ): List<NoteRow> {
        val tag = (filter as? NoteFilter.Tag)?.path ?: ""
        val array = JSONArray(SealCore.storeNotes(live(), filter.code, tag, search, sort.ordinal, limit))
        return List(array.length()) { row(array.getJSONObject(it)) }
    }

    fun note(id: String): NoteRow? {
        val raw = SealCore.storeNote(live(), id)
        return if (raw == "null") null else row(JSONObject(raw))
    }

    fun create(body: String = ""): NoteRow = row(JSONObject(SealCore.storeCreate(live(), body)))

    /** Saves [text] typed on top of [base]; see [EditOutcome] for what the editor must do next. */
    fun commitEdit(id: String, base: String, text: String): EditOutcome {
        val o = JSONObject(SealCore.storeCommitEdit(live(), id, base, text))
        return when (o.getString("outcome")) {
            "saved" -> EditOutcome.Saved
            "merged" -> EditOutcome.Merged(o.getString("body"))
            "conflicted" -> EditOutcome.Conflicted(o.getString("body"), o.getString("copyId"))
            else -> EditOutcome.Missing
        }
    }

    fun setPinned(id: String, pinned: Boolean) = SealCore.storeChange(live(), id, if (pinned) 0 else 1)
    fun setArchived(id: String, archived: Boolean) = SealCore.storeChange(live(), id, if (archived) 2 else 3)
    fun trash(id: String) = SealCore.storeChange(live(), id, 4)
    fun restore(id: String) = SealCore.storeChange(live(), id, 5)
    fun deleteForever(id: String) = SealCore.storeChange(live(), id, 6)
    fun emptyTrash() = SealCore.storeEmptyTrash(live())

    /** Deletes, as [emptyTrash] would, notes trashed before [beforeMillis]; returns how many. */
    fun purgeTrash(beforeMillis: Long): Int = SealCore.storePurgeTrash(live(), beforeMillis)

    /** Every note outside Trash, oldest first, with file names from RULES.md section 7. */
    fun exportNotes(): List<ExportedNote> {
        val array = JSONArray(SealCore.storeExport(live()))
        return List(array.length()) {
            val o = array.getJSONObject(it)
            ExportedNote(o.getString("fileName"), o.getString("body"))
        }
    }

    fun tagTree(): List<TagNode> = tags(JSONArray(SealCore.storeTagTree(live())))

    fun counts(): SidebarCounts {
        val o = JSONObject(SealCore.storeCounts(live()))
        return SidebarCounts(
            o.getInt("all"), o.getInt("untagged"), o.getInt("todo"), o.getInt("today"), o.getInt("pinned"),
            o.getInt("trash"),
        )
    }

    /** Notes with changes the server hasn't received yet, deletions included. */
    fun pendingChangeCount(): Int = SealCore.storePendingCount(live())

    /** The server account this library syncs with. */
    fun identity(): SyncIdentity {
        val o = JSONObject(SealCore.storeIdentity(live()))
        fun opt(k: String) = if (o.isNull(k)) null else o.getString(k)
        return SyncIdentity(opt("server"), opt("account"), opt("accountName"))
    }

    /** After signing in: must the user choose between uploading this library and starting fresh? */
    fun needsAccountChoice(server: String, account: String) = SealCore.storeNeedsAccountChoice(live(), server, account)

    fun bind(server: String, account: String, accountName: String) = SealCore.storeBind(live(), server, account, accountName)

    /** [keepNotes]: upload this library to the new account; otherwise replace it with that account's notes. */
    fun switchAccount(server: String, account: String, accountName: String, keepNotes: Boolean) =
        SealCore.storeSwitchAccount(live(), server, account, accountName, keepNotes)

    internal fun handleForBridge(): Long = live()

    override fun close() {
        if (handle != 0L) SealCore.storeClose(handle)
        handle = 0L
    }

    private fun row(o: JSONObject) = NoteRow(
        id = o.getString("id"), title = o.getString("title"), preview = o.getString("preview"),
        pinned = o.getBoolean("pinned"), archived = o.getBoolean("archived"), trashed = o.getBoolean("trashed"),
        hasOpenTodo = o.getBoolean("hasOpenTodo"), createdAt = o.getLong("createdAt"),
        updatedAt = o.getLong("updatedAt"), body = if (o.has("body")) o.getString("body") else null,
    )

    private fun tags(a: JSONArray): List<TagNode> = List(a.length()) {
        val o = a.getJSONObject(it)
        TagNode(o.getString("name"), o.getString("path"), o.getInt("count"), tags(o.getJSONArray("children")))
    }
}
