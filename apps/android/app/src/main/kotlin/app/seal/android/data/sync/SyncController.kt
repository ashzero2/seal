package app.seal.android.data.sync

import app.seal.android.data.account.Credentials
import kotlinx.coroutines.flow.StateFlow

/** What screens see of sync; [SyncManager] in the app, a fake in tests. */
interface SyncController {
    val state: StateFlow<SyncState>
    val notices: StateFlow<List<SyncNotice>>

    fun syncNow()

    fun dismiss(notice: SyncNotice)

    suspend fun signIn(credentials: Credentials)

    fun signOut()
}
