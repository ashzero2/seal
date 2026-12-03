package app.shuin.android.ui.account

import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import app.shuin.android.data.account.Credentials
import app.shuin.android.data.sync.FakeSyncController
import app.shuin.android.data.sync.FakeSyncService
import app.shuin.core.SyncException
import app.shuin.core.SyncIdentity
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.test.setMain
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Before
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class AccountViewModelTest {
    private val dispatcher = StandardTestDispatcher()
    private val service = FakeSyncService()
    private val sync = FakeSyncController()

    @Before
    fun setUp() = Dispatchers.setMain(dispatcher)

    @After
    fun tearDown() = Dispatchers.resetMain()

    private fun TestScope.filledIn(server: String, mode: SignInMode = SignInMode.SIGN_IN): AccountViewModel {
        val vm = AccountViewModel(service, sync)
        backgroundScope.launch { vm.state.collect {} }
        vm.setMode(mode)
        vm.server.setTextAndPlaceCursorAtEnd(server)
        vm.username.setTextAndPlaceCursorAtEnd(" alice ")
        vm.password.setTextAndPlaceCursorAtEnd("secret")
        return vm
    }

    @Test
    fun signingInBindsTheLibraryAndStartsSyncing() = runTest(dispatcher) {
        val vm = filledIn("notes.example.com")
        vm.submit()
        advanceUntilIdle()
        assertEquals(listOf("signIn https://notes.example.com alice register=false", "bind id-alice"), service.calls)
        assertEquals(Credentials("https://notes.example.com", "alice", "token-alice", "id-alice"), sync.signedIn)
        val form = vm.state.value.form
        assertEquals("", vm.password.text.toString())
        assertNull(form.error)
        assertEquals("alice", vm.state.value.sync.account?.username)
    }

    @Test
    fun signingInAgainStartsFromTheLastAccount() = runTest(dispatcher) {
        service.identity = SyncIdentity("https://notes.example.com", "id-alice", "alice")
        val vm = AccountViewModel(service, sync)
        advanceUntilIdle()
        assertEquals("https://notes.example.com", vm.server.text.toString())
        assertEquals("alice", vm.username.text.toString())
        assertEquals("", vm.password.text.toString())
    }

    @Test
    fun creatingAnAccountRegisters() = runTest(dispatcher) {
        val vm = filledIn("notes.example.com", SignInMode.CREATE_ACCOUNT)
        vm.submit()
        advanceUntilIdle()
        assertEquals("signIn https://notes.example.com alice register=true", service.calls.first())
    }

    @Test
    fun cleartextToAPublicHostIsRefusedBeforeSending() = runTest(dispatcher) {
        val vm = filledIn("http://notes.example.com")
        vm.submit()
        advanceUntilIdle()
        assertEquals(SignInError.PublicUnencrypted, vm.state.value.form.error)
        assertEquals(emptyList<String>(), service.calls)
    }

    @Test
    fun cleartextToAPrivateHostWaitsForConfirmation() = runTest(dispatcher) {
        val vm = filledIn("http://192.168.1.20:8080")
        vm.submit()
        advanceUntilIdle()
        assertEquals("http://192.168.1.20:8080", vm.state.value.form.confirmUnencrypted)
        assertEquals(emptyList<String>(), service.calls)

        vm.cancelUnencrypted()
        advanceUntilIdle()
        assertNull(vm.state.value.form.confirmUnencrypted)
        vm.submit()
        vm.confirmUnencrypted()
        advanceUntilIdle()
        assertEquals("signIn http://192.168.1.20:8080 alice register=false", service.calls.first())
    }

    @Test
    fun missingFieldsAndBadAddressesAreCaughtHere() = runTest(dispatcher) {
        val vm = filledIn("")
        vm.submit()
        advanceUntilIdle()
        assertEquals(SignInError.InvalidAddress, vm.state.value.form.error)
        vm.server.setTextAndPlaceCursorAtEnd("notes.example.com")
        vm.password.setTextAndPlaceCursorAtEnd("")
        vm.submit()
        advanceUntilIdle()
        assertEquals(SignInError.MissingFields, vm.state.value.form.error)
        assertEquals(emptyList<String>(), service.calls)
    }

    @Test
    fun serverErrorsReadAsSignInErrors() = runTest(dispatcher) {
        val cases = mapOf(
            "server:invalid_credentials: wrong username or password" to SignInError.WrongCredentials,
            "server:rate_limited: too many attempts" to SignInError.RateLimited,
            "server:registration_closed: closed" to SignInError.RegistrationClosed,
            "server:username_taken: taken" to SignInError.UsernameTaken,
            "network: connection refused" to SignInError.Unreachable,
            "server:internal: database locked" to SignInError.Server("database locked"),
        )
        for ((message, expected) in cases) {
            service.signInFailure = SyncException(message)
            val vm = filledIn("notes.example.com")
            vm.submit()
            advanceUntilIdle()
            assertEquals(message, expected, vm.state.value.form.error)
            assertNull(sync.signedIn)
        }
    }

    @Test
    fun anotherAccountsLibraryAsksBeforeTouchingIt() = runTest(dispatcher) {
        service.needsChoice = true
        service.identity = SyncIdentity("https://notes.example.com", "id-bob", "bob")
        service.pending = 3
        val vm = filledIn("notes.example.com")
        vm.submit()
        advanceUntilIdle()
        val choice = vm.state.value.form.choice
        assertEquals("bob", choice?.previousAccount)
        assertEquals(3, choice?.unsyncedChanges)
        assertNull(sync.signedIn)

        vm.resolveChoice(keepNotes = false)
        advanceUntilIdle()
        assertEquals("switch id-alice keepNotes=false", service.calls.last())
        assertEquals("alice", sync.signedIn?.username)
        assertNull(vm.state.value.form.choice)
    }

    @Test
    fun cancellingTheChoiceDiscardsTheNewSession() = runTest(dispatcher) {
        service.needsChoice = true
        val vm = filledIn("notes.example.com")
        vm.submit()
        advanceUntilIdle()
        vm.cancelChoice()
        advanceUntilIdle()
        assertEquals("signOut token-alice", service.calls.last())
        assertNull(vm.state.value.form.choice)
        assertNull(sync.signedIn)
    }
}
