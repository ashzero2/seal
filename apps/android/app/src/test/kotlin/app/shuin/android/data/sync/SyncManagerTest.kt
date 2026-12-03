package app.shuin.android.data.sync

import app.shuin.android.data.account.Credentials
import app.shuin.core.SyncException
import app.shuin.core.SyncSummary
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class SyncManagerTest {
    private val service = FakeSyncService()
    private val library = FakeLibraryEvents()
    private var scheduled = 0
    private val alice = Credentials("https://notes.example.com", "alice", "token-a", "id-a")

    // The manager's loops never end, so it gets its own scope on the test scheduler, cancelled after each test.
    private suspend fun TestScope.manager(
        credentials: FakeCredentialStore,
        paused: Flow<Boolean> = flowOf(false),
        block: suspend TestScope.(SyncManager) -> Unit,
    ) {
        val scope = CoroutineScope(StandardTestDispatcher(testScheduler) + Job())
        try {
            block(
                SyncManager(
                    service, credentials, library, { scheduled++ }, scope, now = { 42L }, editDelayMs = 2_000, pollMs = 60_000,
                    paused = paused,
                ),
            )
        } finally {
            scope.cancel()
        }
    }

    @Test
    fun signingInSyncsOnce() = runTest {
        val store = FakeCredentialStore()
        manager(store) { sync ->
            runCurrent()
            assertEquals(0, service.syncCount)
            backgroundScope.launch { sync.signIn(alice) }
            runCurrent()
            assertEquals(1, service.syncCount)
            assertEquals(SyncState(SyncState.Account(alice.server, "alice"), lastSyncAt = 42L), sync.state.value)
            assertEquals(1, library.remoteChanges)
        }
    }

    @Test
    fun pausedSyncsNothingAndResumingSyncsTheQueue() = runTest {
        val paused = MutableStateFlow(true)
        manager(FakeCredentialStore(alice), paused) { sync ->
            runCurrent()
            sync.syncNow()
            library.localEdits.tryEmit(Unit)
            advanceTimeBy(5_000)
            runCurrent()
            assertEquals(0, service.syncCount)
            assertTrue(sync.state.value.paused)
            assertTrue(sync.runOnce())
            assertEquals(0, service.syncCount)
            paused.value = false
            runCurrent()
            assertEquals(1, service.syncCount)
            assertFalse(sync.state.value.paused)
        }
    }

    @Test
    fun aBurstOfEditsSyncsOnceAfterTheyStop() = runTest {
        manager(FakeCredentialStore(alice)) { sync ->
            runCurrent()
            assertEquals(1, service.syncCount)
            repeat(3) {
                library.localEdits.tryEmit(Unit)
                advanceTimeBy(500)
            }
            assertEquals(1, service.syncCount)
            advanceTimeBy(2_001)
            assertEquals(2, service.syncCount)
            assertNull(sync.state.value.problem)
        }
    }

    @Test
    fun aRequestDuringASyncRunsOneMoreAfterIt() = runTest {
        manager(FakeCredentialStore(alice)) { sync ->
            val gate = CompletableDeferred<Unit>()
            service.gate = gate
            runCurrent()
            assertTrue(sync.state.value.syncing)
            sync.syncNow()
            sync.syncNow()
            runCurrent()
            assertEquals(1, service.syncCount)
            gate.complete(Unit)
            runCurrent()
            assertEquals(2, service.syncCount)
            assertFalse(sync.state.value.syncing)
        }
    }

    @Test
    fun aRevokedTokenSignsOutAndSaysWhy() = runTest {
        val store = FakeCredentialStore(alice)
        service.syncFailure = SyncException("unauthorized: token revoked")
        manager(store) { sync ->
            runCurrent()
            assertNull(store.current)
            assertNull(sync.state.value.account)
            assertEquals(SyncProblem.SignedOutByServer, sync.state.value.problem)
        }
    }

    @Test
    fun beingOfflineIsWorthRetrying() = runTest {
        service.syncFailure = SyncException("network: offline")
        manager(FakeCredentialStore(alice)) { sync ->
            runCurrent()
            assertEquals(SyncProblem.Offline, sync.state.value.problem)
            assertFalse(sync.runOnce())
            service.syncFailure = SyncException("server:rate_limited: slow down")
            assertFalse(sync.runOnce())
            service.syncFailure = SyncException("server:internal: boom")
            assertTrue(sync.runOnce())
            assertEquals(SyncProblem.Server("boom"), sync.state.value.problem)
            service.syncFailure = null
            assertTrue(sync.runOnce())
            assertNull(sync.state.value.problem)
        }
    }

    @Test
    fun conflictedCopiesAndRefusalsBecomeNotices() = runTest {
        service.syncResult = summary(
            conflictedCopies = listOf("c1", "c2"),
            rejected = listOf(SyncSummary.Rejection("n1", "too_large", "note too large")),
        )
        manager(FakeCredentialStore(alice)) { sync ->
            runCurrent()
            val notices = sync.notices.value
            assertEquals(2, notices.size)
            assertEquals(2, (notices[0] as SyncNotice.ConflictedCopies).count)
            assertEquals("note too large", (notices[1] as SyncNotice.Refused).reason)
            sync.dismiss(notices[0])
            assertEquals(listOf(notices[1]), sync.notices.value)
        }
    }

    @Test
    fun leavingWithUnsyncedEditsSchedulesABackgroundPush() = runTest {
        manager(FakeCredentialStore(alice)) { sync ->
            runCurrent()
            sync.onBackground()
            runCurrent()
            assertEquals(0, scheduled)
            service.pending = 2
            sync.onBackground()
            runCurrent()
            assertEquals(1, scheduled)
        }
    }

    @Test
    fun theForegroundPollStopsInTheBackground() = runTest {
        manager(FakeCredentialStore(alice)) { sync ->
            sync.onForeground()
            runCurrent()
            val afterOpen = service.syncCount
            advanceTimeBy(60_001)
            assertEquals(afterOpen + 1, service.syncCount)
            sync.onBackground()
            advanceTimeBy(180_000)
            assertEquals(afterOpen + 1, service.syncCount)
        }
    }

    @Test
    fun signingOutRevokesAndForgets() = runTest {
        val store = FakeCredentialStore(alice)
        manager(store) { sync ->
            runCurrent()
            sync.signOut()
            runCurrent()
            assertNull(store.current)
            assertEquals(SyncState(), sync.state.value)
            assertTrue("signOut token-a" in service.calls)
        }
    }
}
