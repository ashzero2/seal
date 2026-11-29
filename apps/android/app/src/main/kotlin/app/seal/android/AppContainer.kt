package app.seal.android

import android.content.Context
import app.seal.android.data.NotesRepository
import app.seal.android.data.StoreNotesRepository
import app.seal.core.SealStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import java.io.File

/** The app's object graph, built once in [SealApplication]. */
class AppContainer(context: Context) {
    /** Outlives screens: finishing a save after its screen is gone. */
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    // Opening the store also loads the Swift library, so it starts at launch, off the main thread.
    private val store = appScope.async(Dispatchers.IO) {
        SealStore(File(context.filesDir, "seal.db").path)
    }

    val notes: NotesRepository = StoreNotesRepository(store, Dispatchers.IO)
}
