package app.shuin.android.data.sync

import app.shuin.core.ShuinStore
import app.shuin.core.ShuinSync
import app.shuin.core.Session
import app.shuin.core.SyncIdentity
import app.shuin.core.SyncSummary
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.withContext

/** [SyncService] over the shared Swift sync engine; [deviceName] labels this device's session on the server. */
class CoreSyncService(
    private val store: Deferred<ShuinStore>,
    private val deviceName: String,
    private val io: CoroutineDispatcher,
) : SyncService {
    private suspend fun <T> withStore(block: ShuinStore.() -> T): T = withContext(io) { store.await().block() }

    override suspend fun signIn(server: String, username: String, password: String, register: Boolean): Session =
        withContext(io) { ShuinSync.signIn(server, username, password, deviceName, register) }

    override suspend fun signOut(server: String, token: String) = withContext(io) { ShuinSync.signOut(server, token) }

    override suspend fun sync(server: String, token: String, account: String): SyncSummary =
        withStore { ShuinSync.sync(this, server, token, account) }

    override suspend fun needsAccountChoice(server: String, account: String) =
        withStore { needsAccountChoice(server, account) }

    override suspend fun bind(server: String, account: String, accountName: String) =
        withStore { bind(server, account, accountName) }

    override suspend fun switchAccount(server: String, account: String, accountName: String, keepNotes: Boolean) =
        withStore { switchAccount(server, account, accountName, keepNotes) }

    override suspend fun identity(): SyncIdentity = withStore { identity() }

    override suspend fun pendingChangeCount(): Int = withStore { pendingChangeCount() }
}
