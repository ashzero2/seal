package app.shuin.android.ui.editor

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.shuin.android.data.NotesRepository
import app.shuin.core.EditOutcome
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

data class EditorUiState(
    /** The text to load into the editor once; afterwards the editor owns the live text. */
    val initialText: String? = null,
    val pinned: Boolean = false,
    val trashed: Boolean = false,
    val missing: Boolean = false,
    /** Text the editor must take over, e.g. its typing merged with a sync. Acknowledge with [EditorViewModel.adopted]. */
    val adopt: String? = null,
    val conflictSaved: Boolean = false,
    val closed: Boolean = false,
)

class EditorViewModel(
    private val noteId: String,
    private val isNew: Boolean,
    private val repository: NotesRepository,
    private val appScope: CoroutineScope,
) : ViewModel() {
    private val mutable = MutableStateFlow(EditorUiState())
    val state: StateFlow<EditorUiState> = mutable.asStateFlow()

    private val saving = Mutex()
    /** The text the store holds, as far as this editor knows: the base of the next save. */
    private var stored: String? = null
    private var initial: String? = null
    private var typed: String? = null
    private var pendingSave: Job? = null

    init {
        viewModelScope.launch {
            repository.conflictedNotes.filter { it == noteId }.collect { mutable.update { it.copy(conflictSaved = true) } }
        }
        viewModelScope.launch {
            val note = repository.note(noteId)
            if (note == null) {
                mutable.update { it.copy(missing = true) }
                return@launch
            }
            stored = note.body.orEmpty()
            initial = stored
            mutable.update { it.copy(initialText = stored, pinned = note.pinned, trashed = note.trashed) }
            repository.changes.collect { refreshFromLibrary() }
        }
    }

    /** A sync changed the open note: take it in place, unless typing is pending (the next save merges it). */
    private suspend fun refreshFromLibrary() = saving.withLock {
        if (pendingSave?.isActive == true || typed != null && typed != stored) return@withLock
        val note = repository.note(noteId) ?: return@withLock
        mutable.update { it.copy(pinned = note.pinned, trashed = note.trashed) }
        val body = note.body ?: return@withLock
        if (body != stored) adopt(body)
    }

    fun textChanged(text: String) {
        typed = text
        pendingSave?.cancel()
        pendingSave = viewModelScope.launch {
            delay(SAVE_DELAY_MS)
            // A save cancelled mid-commit has written but not advanced its base; the next save would then conflict.
            withContext(NonCancellable) { save() }
        }
    }

    fun adopted() = mutable.update { it.copy(adopt = null) }

    fun conflictNoticeShown() = mutable.update { it.copy(conflictSaved = false) }

    fun togglePin() {
        val pinned = !mutable.value.pinned
        mutable.update { it.copy(pinned = pinned) }
        viewModelScope.launch { repository.setPinned(noteId, pinned) }
    }

    fun trash() {
        viewModelScope.launch {
            flush()
            repository.trash(noteId)
            mutable.update { it.copy(closed = true) }
        }
    }

    fun restore() {
        viewModelScope.launch {
            repository.restore(noteId)
            mutable.update { it.copy(trashed = false) }
        }
    }

    /** Saves now, e.g. when the app goes to the background. */
    fun saveNow() {
        appScope.launch { flush() }
    }

    override fun onCleared() = finish()

    /** Saves what's left; a note created for this editor and left as it started (empty, or just its tag) is discarded. */
    internal fun finish() {
        appScope.launch {
            flush()
            val discard = withContext(Dispatchers.Main) { isNew && stored != null && stored == initial }
            if (discard) repository.deleteForever(noteId)
        }
    }

    private suspend fun flush() {
        withContext(Dispatchers.Main) { pendingSave?.cancel() }
        save()
    }

    private suspend fun save() = saving.withLock {
        // `stored` and `typed` belong to the main thread; save may run on the app scope after the screen is gone.
        val text = withContext(Dispatchers.Main) { typed } ?: return@withLock
        val base = withContext(Dispatchers.Main) { stored } ?: return@withLock
        if (text == base) return@withLock
        when (val outcome = repository.commitEdit(noteId, base, text)) {
            EditOutcome.Saved -> withContext(Dispatchers.Main) { stored = text }
            is EditOutcome.Merged -> withContext(Dispatchers.Main) { adoptUnlessTypedSince(text, outcome.body) }
            is EditOutcome.Conflicted -> withContext(Dispatchers.Main) {
                adoptUnlessTypedSince(text, outcome.body)
                mutable.update { it.copy(conflictSaved = true) }
            }
            EditOutcome.Missing -> withContext(Dispatchers.Main) { mutable.update { it.copy(missing = true) } }
        }
    }

    /** A merge must not overwrite keystrokes that arrived while the save was in flight. */
    private fun adoptUnlessTypedSince(snapshot: String, body: String) {
        if (typed == snapshot) adopt(body) else stored = body
    }

    private fun adopt(body: String) {
        stored = body
        typed = body
        mutable.update { it.copy(adopt = body) }
    }

    private companion object {
        const val SAVE_DELAY_MS = 400L
    }
}
