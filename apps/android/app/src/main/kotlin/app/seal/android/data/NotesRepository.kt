package app.seal.android.data

import app.seal.core.EditOutcome
import app.seal.core.ExportedNote
import app.seal.core.NoteFilter
import app.seal.core.NoteRow
import app.seal.core.NoteSort
import app.seal.core.SidebarCounts
import app.seal.core.TagNode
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
