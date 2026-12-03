package app.shuin.android

import android.content.Context
import android.os.Build
import android.util.Log
import app.shuin.android.data.NotesRepository
import app.shuin.android.data.StoreNotesRepository
import app.shuin.android.data.account.KeystoreCredentialStore
import app.shuin.android.data.settings.PreferencesSettingsStore
import app.shuin.android.data.settings.SettingsStore
import app.shuin.android.data.sync.CoreSyncService
import app.shuin.android.data.sync.SyncManager
import app.shuin.android.data.sync.SyncService
import app.shuin.android.data.sync.WorkManagerBackgroundSync
import app.shuin.core.ShuinStore
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import java.io.File

/** The app's object graph, built once in [ShuinApplication]. */
class AppContainer(context: Context) {
    private val failureLog = CoroutineExceptionHandler { _, e -> Log.e("Shuin", "background task failed", e) }

    /** Outlives screens: finishing a save after its screen is gone. */
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default + failureLog)

    // Opening the store also loads the Swift library, so it starts at launch, off the main thread.
    private val store = appScope.async(Dispatchers.IO) {
        ShuinStore(File(context.filesDir, "shuin.db").path)
    }

    private val library = StoreNotesRepository(store, Dispatchers.IO)
    val notes: NotesRepository = library

    val syncService: SyncService = CoreSyncService(store, "${Build.MANUFACTURER} ${Build.MODEL}", Dispatchers.IO)

    val settings: SettingsStore = PreferencesSettingsStore(context)

    val sync = SyncManager(
        service = syncService,
        credentials = KeystoreCredentialStore(context),
        library = library,
        background = WorkManagerBackgroundSync(context),
        scope = CoroutineScope(SupervisorJob() + Dispatchers.Default.limitedParallelism(1) + failureLog),
        paused = settings.settings.map { it.syncPaused }.distinctUntilChanged(),
    )

    /** At launch and on each return to the app, per the "Empty Trash" setting. */
    fun purgeOldTrash() {
        val days = settings.settings.value.trashRetention.days ?: return
        appScope.launch { notes.purgeTrash(System.currentTimeMillis() - days * DAY_MS) }
    }

    private companion object {
        const val DAY_MS = 86_400_000L
    }
}
