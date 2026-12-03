package app.shuin.android.data.sync

import app.shuin.android.data.account.CredentialStore
import app.shuin.android.data.account.Credentials
import app.shuin.core.Session
import app.shuin.core.SyncException
import app.shuin.core.SyncIdentity
import app.shuin.core.SyncSummary
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

fun summary(
    conflictedCopies: List<String> = emptyList(),
    conflictedNotes: List<String> = emptyList(),
    rejected: List<SyncSummary.Rejection> = emptyList(),
) = SyncSummary(0, 0, 0, 0, 0, 0, conflictedCopies, conflictedNotes, rejected)

class FakeSyncService : SyncService {
    val calls = mutableListOf<String>()
    var signInFailure: SyncException? = null
    var syncFailure: SyncException? = null
    var syncResult = summary()
    var needsChoice = false
    var identity = SyncIdentity(null, null, null)
    var pending = 0
    var syncCount = 0

    /** When set, each sync waits for it, so a test can act while a cycle is running. */
    var gate: CompletableDeferred<Unit>? = null

    override suspend fun signIn(server: String, username: String, password: String, register: Boolean): Session {
        calls += "signIn $server $username register=$register"
        signInFailure?.let { throw it }
        return Session("token-$username", "id-$username", "device")
    }

    override suspend fun signOut(server: String, token: String) {
        calls += "signOut $token"
    }

    override suspend fun sync(server: String, token: String, account: String): SyncSummary {
        syncCount++
        gate?.await()
        syncFailure?.let { throw it }
        return syncResult
    }

    override suspend fun needsAccountChoice(server: String, account: String) = needsChoice

    override suspend fun bind(server: String, account: String, accountName: String) {
        calls += "bind $account"
    }

    override suspend fun switchAccount(server: String, account: String, accountName: String, keepNotes: Boolean) {
        calls += "switch $account keepNotes=$keepNotes"
    }

    override suspend fun identity() = identity

    override suspend fun pendingChangeCount() = pending
}

class FakeCredentialStore(initial: Credentials? = null) : CredentialStore {
    private val value = MutableStateFlow(initial)
    override val credentials = value
    val current get() = value.value

    override suspend fun save(credentials: Credentials) {
        value.value = credentials
    }

    override suspend fun clear() {
        value.value = null
    }
}

class FakeLibraryEvents : LibraryEvents {
    override val localEdits = MutableSharedFlow<Unit>(extraBufferCapacity = 16)
    var remoteChanges = 0
    val conflicted = mutableListOf<String>()

    override fun remoteChanged(conflictedNotes: List<String>) {
        remoteChanges++
        conflicted += conflictedNotes
    }
}

class FakeSyncController : SyncController {
    val mutableState = MutableStateFlow(SyncState())
    override val state: StateFlow<SyncState> = mutableState.asStateFlow()
    val mutableNotices = MutableStateFlow(emptyList<SyncNotice>())
    override val notices: StateFlow<List<SyncNotice>> = mutableNotices.asStateFlow()
    var syncRequests = 0
    var signedIn: Credentials? = null

    override fun syncNow() {
        syncRequests++
    }

    override fun dismiss(notice: SyncNotice) {
        mutableNotices.value -= notice
    }

    override suspend fun signIn(credentials: Credentials) {
        signedIn = credentials
        mutableState.value = SyncState(account = SyncState.Account(credentials.server, credentials.username))
    }

    override fun signOut() {
        signedIn = null
        mutableState.value = SyncState()
    }
}
