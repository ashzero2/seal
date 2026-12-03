package app.shuin.android.data

import app.shuin.android.data.sync.LibraryEvents
import app.shuin.core.EditOutcome
import app.shuin.core.ExportedNote
import app.shuin.core.NoteRow
import app.shuin.core.ShuinStore
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.withContext

/** [NotesRepository] over the shared Swift store; every rule and merge decision happens there. */
class StoreNotesRepository(
    private val store: Deferred<ShuinStore>,
    private val io: CoroutineDispatcher,
) : NotesRepository, LibraryEvents {
    private val version = MutableStateFlow(0L)
    override val changes: StateFlow<Long> = version.asStateFlow()

    private val edits = MutableSharedFlow<Unit>(extraBufferCapacity = 1, onBufferOverflow = BufferOverflow.DROP_OLDEST)
    override val localEdits: SharedFlow<Unit> = edits.asSharedFlow()

    private val conflicts = MutableSharedFlow<String>(extraBufferCapacity = 16)
    override val conflictedNotes: SharedFlow<String> = conflicts.asSharedFlow()

    override fun remoteChanged(conflictedNotes: List<String>) {
        version.update { it + 1 }
        conflictedNotes.forEach(conflicts::tryEmit)
    }

    private suspend fun <T> read(block: ShuinStore.() -> T): T = withContext(io) { store.await().block() }

    private suspend fun <T> write(block: ShuinStore.() -> T): T = read(block).also { edited() }

    private fun edited() {
        version.update { it + 1 }
        edits.tryEmit(Unit)
    }

    override suspend fun notes(query: NoteQuery): List<NoteRow> =
        read { notes(query.filter, query.search, query.sort) }

    override suspend fun note(id: String): NoteRow? = read { note(id) }

    override suspend fun create(body: String): NoteRow = write { create(body) }

    override suspend fun commitEdit(id: String, base: String, text: String): EditOutcome {
        val outcome = read { commitEdit(id, base, text) }
        if (outcome != EditOutcome.Missing) edited()
        return outcome
    }

    override suspend fun setPinned(id: String, pinned: Boolean) = write { setPinned(id, pinned) }

    override suspend fun trash(id: String) = write { trash(id) }

    override suspend fun restore(id: String) = write { restore(id) }

    override suspend fun deleteForever(id: String) = write { deleteForever(id) }

    override suspend fun emptyTrash() = write { emptyTrash() }

    override suspend fun purgeTrash(beforeMillis: Long): Int {
        val purged = read { purgeTrash(beforeMillis) }
        if (purged > 0) edited()
        return purged
    }

    override suspend fun exportNotes(): List<ExportedNote> = read { exportNotes() }

    override suspend fun sidebar(): SidebarData = read { SidebarData(counts(), tagTree()) }
}
