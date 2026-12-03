package app.shuin.android.ui.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.shuin.android.data.NotesExport
import app.shuin.android.data.NotesRepository
import app.shuin.android.data.settings.LineSpacing
import app.shuin.android.data.settings.NoteFont
import app.shuin.android.data.settings.Settings
import app.shuin.android.data.settings.SettingsStore
import app.shuin.android.data.settings.ThemeMode
import app.shuin.android.data.settings.TrashRetention
import app.shuin.android.data.sync.SyncController
import app.shuin.android.data.sync.SyncState
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.OutputStream

sealed interface ExportStatus {
    data object Running : ExportStatus
    data class Done(val count: Int) : ExportStatus
    data object Failed : ExportStatus
}

data class SettingsUiState(
    val settings: Settings = Settings(),
    val sync: SyncState = SyncState(),
    val export: ExportStatus? = null,
)

class SettingsViewModel(
    private val store: SettingsStore,
    private val notes: NotesRepository,
    private val sync: SyncController,
    private val io: CoroutineDispatcher = Dispatchers.IO,
) : ViewModel() {
    private val export = MutableStateFlow<ExportStatus?>(null)

    val state: StateFlow<SettingsUiState> = combine(store.settings, sync.state, export, ::SettingsUiState)
        .stateIn(
            viewModelScope, SharingStarted.WhileSubscribed(5_000),
            SettingsUiState(store.settings.value, sync.state.value),
        )

    fun setTheme(theme: ThemeMode) = store.update { it.copy(theme = theme) }
    fun setFont(font: NoteFont) = store.update { it.copy(font = font) }
    fun setTextSize(sp: Int) = store.update { it.copy(textSizeSp = sp.coerceIn(Settings.TEXT_SIZES)) }
    fun setLineSpacing(spacing: LineSpacing) = store.update { it.copy(lineSpacing = spacing) }
    fun setChecksSpelling(on: Boolean) = store.update { it.copy(checksSpelling = on) }
    fun setSyncPaused(paused: Boolean) = store.update { it.copy(syncPaused = paused) }
    fun restoreEditorDefaults() = store.update {
        val d = Settings()
        it.copy(font = d.font, textSizeSp = d.textSizeSp, lineSpacing = d.lineSpacing, checksSpelling = d.checksSpelling)
    }

    fun setTrashRetention(retention: TrashRetention) {
        store.update { it.copy(trashRetention = retention) }
        val days = retention.days ?: return
        viewModelScope.launch { notes.purgeTrash(System.currentTimeMillis() - days * 86_400_000L) }
    }

    fun syncNow() = sync.syncNow()

    /** [open] gives the stream of the file the user picked; null if it couldn't be opened. */
    fun export(open: () -> OutputStream?) {
        export.value = ExportStatus.Running
        viewModelScope.launch {
            export.value = runCatching {
                val all = notes.exportNotes()
                withContext(io) { (open() ?: error("no output")).use { NotesExport.write(all, it) } }
                ExportStatus.Done(all.size)
            }.getOrDefault(ExportStatus.Failed)
        }
    }
}
