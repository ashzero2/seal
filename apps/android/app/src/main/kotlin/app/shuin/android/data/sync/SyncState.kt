package app.shuin.android.data.sync

data class SyncState(
    /** Null when signed out. */
    val account: Account? = null,
    val syncing: Boolean = false,
    val lastSyncAt: Long? = null,
    val problem: SyncProblem? = null,
    /** Paused in Settings: edits queue on this device until it resumes. */
    val paused: Boolean = false,
) {
    data class Account(val server: String, val username: String)
}

sealed interface SyncProblem {
    /** The server is unreachable; edits wait and the next sync retries. */
    data object Offline : SyncProblem

    /** The token stopped working (revoked, or the account removed); notes stay, sign in again. */
    data object SignedOutByServer : SyncProblem

    /** The library is bound to another account; signing in again leads to upload-or-start-fresh. */
    data object AccountChanged : SyncProblem

    data class Server(val detail: String) : SyncProblem
}

/** Something a sync did that the user should hear about once. */
sealed interface SyncNotice {
    val id: Long

    data class ConflictedCopies(override val id: Long, val count: Int) : SyncNotice

    /** Notes the server refused (e.g. too large); they stay queued. */
    data class Refused(override val id: Long, val count: Int, val reason: String) : SyncNotice

    /** Push rounds ran out before everything was uploaded; the next cycle carries on. */
    data class Incomplete(override val id: Long) : SyncNotice
}
