package app.shuin.android.data

import app.shuin.core.EditOutcome
import app.shuin.core.ExportedNote
import app.shuin.core.NoteFilter
import app.shuin.core.NoteRow
import app.shuin.core.NoteSort
import app.shuin.core.SidebarCounts
import app.shuin.core.TagNode
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow

data class NoteQuery(
    val filter: NoteFilter = NoteFilter.All,
    val search: String = "",
    val sort: NoteSort = NoteSort.UPDATED,
)

data class SidebarData(val counts: SidebarCounts, val tags: List<TagNode>)

/** The note library. Suspending calls run off the main thread; [changes] tells readers when to re-query. */
interface NotesRepository {
    /** Increases after every change to the library, local or synced. */
    val changes: StateFlow<Long>

    /** A sync kept the server text of this note and moved this device's text to a conflicted copy. */
    val conflictedNotes: Flow<String>

    suspend fun notes(query: NoteQuery): List<NoteRow>
    suspend fun note(id: String): NoteRow?
    suspend fun create(body: String = ""): NoteRow
    suspend fun commitEdit(id: String, base: String, text: String): EditOutcome
    suspend fun setPinned(id: String, pinned: Boolean)
    suspend fun trash(id: String)
    suspend fun restore(id: String)
    suspend fun deleteForever(id: String)
    suspend fun emptyTrash()

    /** Deletes notes trashed before [beforeMillis], as Empty Trash would; returns how many. */
    suspend fun purgeTrash(beforeMillis: Long): Int

    /** Every note outside Trash, named for export (RULES.md section 7). */
    suspend fun exportNotes(): List<ExportedNote>
    suspend fun sidebar(): SidebarData
}
