package app.shuin.android.data.sync

import app.shuin.core.Session
import app.shuin.core.SyncIdentity
import app.shuin.core.SyncSummary

/**
 * The server and the library's binding to it. Every call blocks on I/O inside; implementations run them
 * off the main thread. Failures are [app.shuin.core.SyncException].
 */
interface SyncService {
    suspend fun signIn(server: String, username: String, password: String, register: Boolean): Session
    suspend fun signOut(server: String, token: String)
    suspend fun sync(server: String, token: String, account: String): SyncSummary

    /** After signing in: must the user choose between uploading this library and starting fresh? */
    suspend fun needsAccountChoice(server: String, account: String): Boolean
    suspend fun bind(server: String, account: String, accountName: String)
    suspend fun switchAccount(server: String, account: String, accountName: String, keepNotes: Boolean)

    /** The server and account this library is bound to; kept after signing out. */
    suspend fun identity(): SyncIdentity
    suspend fun pendingChangeCount(): Int
}
