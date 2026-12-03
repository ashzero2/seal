package app.shuin.android.data.sync

import app.shuin.android.data.account.CredentialStore
import app.shuin.android.data.account.Credentials
import app.shuin.core.SyncException
import app.shuin.core.SyncSummary
import android.util.Log
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** What the library tells sync, and what sync tells the library. */
interface LibraryEvents {
    /** Emits after each change made on this device. */
    val localEdits: Flow<Unit>

    /** A sync changed the library; readers re-query. */
    fun remoteChanged(conflictedNotes: List<String>)
}

/** Runs a sync later, when the device has network, even if the app is gone by then. */
fun interface BackgroundSync {
    fun schedule()
}

/**
 * Decides when to sync — sign-in, launch, return to the app, shortly after edits, a poll while open — and
 * keeps the status. What a sync does (merge, conflicted copies, account binding) is the shared engine's job.
 * [scope] must run one coroutine at a time (e.g. `limitedParallelism(1)`): it owns the scheduling state.
 */
@OptIn(FlowPreview::class)
class SyncManager(
    private val service: SyncService,
    private val credentials: CredentialStore,
    private val library: LibraryEvents,
    private val background: BackgroundSync,
    private val scope: CoroutineScope,
    private val now: () -> Long = System::currentTimeMillis,
    private val editDelayMs: Long = 2_000,
    private val pollMs: Long = 60_000,
    paused: Flow<Boolean> = flowOf(false),
) : SyncController {
    private val mutable = MutableStateFlow(SyncState())
    override val state: StateFlow<SyncState> = mutable.asStateFlow()

    private val noticeList = MutableStateFlow(emptyList<SyncNotice>())
    override val notices: StateFlow<List<SyncNotice>> = noticeList.asStateFlow()

    private val cycle = Mutex()
    @Volatile private var current: Credentials? = null
    @Volatile private var isPaused = false
    private var running: Job? = null
    private var again = false
    private var polling: Job? = null
    private var noticeIds = 0L

    init {
        scope.launch {
            credentials.credentials.collect { c ->
                val changed = c?.token != current?.token
                current = c
                mutable.update {
                    it.copy(
                        account = c?.let { SyncState.Account(it.server, it.username) },
                        problem = if (c == null) it.problem.takeIf { p -> p == SyncProblem.SignedOutByServer } else null,
                    )
                }
                if (c != null && changed) syncNow()
            }
        }
        scope.launch { library.localEdits.debounce(editDelayMs).collect { syncNow() } }
        scope.launch {
            paused.collect { p ->
                isPaused = p
                mutable.update { it.copy(paused = p) }
                if (!p) syncNow()
            }
        }
    }

    /** One cycle now; a request during a cycle runs one more after it, since changes may have arrived meanwhile. */
    override fun syncNow() {
        scope.launch {
            if (current == null || isPaused) return@launch
            if (running?.isActive == true) {
                again = true
                return@launch
            }
            running = launch {
                do {
                    again = false
                    runOnce()
                } while (again)
            }
        }
    }

    fun onForeground() {
        syncNow()
        polling?.cancel()
        polling = scope.launch {
            while (true) {
                delay(pollMs)
                syncNow()
            }
        }
    }

    /** Leaving the app with edits the server hasn't seen hands them to [BackgroundSync]. */
    fun onBackground() {
        polling?.cancel()
        polling = null
        scope.launch {
            if (current == null) return@launch
            val pending = try {
                service.pendingChangeCount()
            } catch (e: Exception) {
                // Without the count the edits wait for the next foreground; do not schedule blind.
                Log.e("Shuin", "could not count pending edits", e)
                return@launch
            }
            if (pending > 0) background.schedule()
        }
    }

    /** Saving them starts the first sync. */
    override suspend fun signIn(credentials: Credentials) = this.credentials.save(credentials)

    override fun signOut() {
        val signedIn = current ?: return
        scope.launch {
            runCatching { service.signOut(signedIn.server, signedIn.token) }
            credentials.clear()
            mutable.update { SyncState(paused = isPaused) }
        }
    }

    override fun dismiss(notice: SyncNotice) = noticeList.update { list -> list.filterNot { it.id == notice.id } }

    /** Also for background work: true if done (or nothing to do), false if worth retrying later. */
    suspend fun runOnce(): Boolean = cycle.withLock {
        val c = current ?: return@withLock true
        if (isPaused) return@withLock true
        mutable.update { it.copy(syncing = true) }
        try {
            val summary = service.sync(c.server, c.token, c.userId)
            library.remoteChanged(summary.conflictedNotes)
            mutable.update { it.copy(syncing = false, lastSyncAt = now(), problem = null) }
            post(summary)
            true
        } catch (e: SyncException) {
            failed(e)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            // A decode or store failure must not take the process down; show it as a server problem.
            Log.e("Shuin", "sync failed", e)
            mutable.update { it.copy(syncing = false, problem = SyncProblem.Server(e.message ?: "Sync failed.")) }
            false
        }
    }

    private suspend fun failed(e: SyncException): Boolean {
        val problem = when (e.code) {
            "unauthorized" -> SyncProblem.SignedOutByServer
            "network" -> SyncProblem.Offline
            "account_changed" -> SyncProblem.AccountChanged
            else -> if (e.serverCode == "rate_limited") SyncProblem.Offline else SyncProblem.Server(e.detail)
        }
        mutable.update { it.copy(syncing = false, problem = problem) }
        if (problem == SyncProblem.SignedOutByServer) credentials.clear()
        return problem != SyncProblem.Offline
    }

    private fun post(summary: SyncSummary) {
        val added = buildList {
            if (summary.conflictedCopies.isNotEmpty()) add(SyncNotice.ConflictedCopies(++noticeIds, summary.conflictedCopies.size))
            if (summary.rejected.isNotEmpty()) {
                add(SyncNotice.Refused(++noticeIds, summary.rejected.size, summary.rejected.first().message))
            }
            if (summary.incomplete) add(SyncNotice.Incomplete(++noticeIds))
        }
        if (added.isNotEmpty()) noticeList.update { it + added }
    }
}
