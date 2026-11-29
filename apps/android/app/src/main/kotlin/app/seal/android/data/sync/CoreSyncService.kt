package app.seal.android.data.sync

import app.seal.core.SealStore
import app.seal.core.SealSync
import app.seal.core.Session
import app.seal.core.SyncIdentity
import app.seal.core.SyncSummary
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.withContext

/** [SyncService] over the shared Swift sync engine; [deviceName] labels this device's session on the server. */
class CoreSyncService(
    private val store: Deferred<SealStore>,
    private val deviceName: String,
    private val io: CoroutineDispatcher,
) : SyncService {
    private suspend fun <T> withStore(block: SealStore.() -> T): T = withContext(io) { store.await().block() }

    override suspend fun signIn(server: String, username: String, password: String, register: Boolean): Session =
        withContext(io) { SealSync.signIn(server, username, password, deviceName, register) }

    override suspend fun signOut(server: String, token: String) = withContext(io) { SealSync.signOut(server, token) }

    override suspend fun sync(server: String, token: String, account: String): SyncSummary =
        withStore { SealSync.sync(this, server, token, account) }

    override suspend fun needsAccountChoice(server: String, account: String) =
        withStore { needsAccountChoice(server, account) }

    override suspend fun bind(server: String, account: String, accountName: String) =
        withStore { bind(server, account, accountName) }

    override suspend fun switchAccount(server: String, account: String, accountName: String, keepNotes: Boolean) =
        withStore { switchAccount(server, account, accountName, keepNotes) }

    override suspend fun identity(): SyncIdentity = withStore { identity() }

    override suspend fun pendingChangeCount(): Int = withStore { pendingChangeCount() }
}
