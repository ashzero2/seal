package app.shuin.android.ui.account

import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.text.input.clearText
import androidx.compose.foundation.text.input.setTextAndPlaceCursorAtEnd
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import app.shuin.android.data.account.Credentials
import app.shuin.android.data.account.ServerAddress
import app.shuin.android.data.sync.SyncController
import app.shuin.android.data.sync.SyncService
import app.shuin.android.data.sync.SyncState
import app.shuin.core.SyncException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

enum class SignInMode { SIGN_IN, CREATE_ACCOUNT }

sealed interface SignInError {
    data object InvalidAddress : SignInError
    data object PublicUnencrypted : SignInError
    data object MissingFields : SignInError
    data object WrongCredentials : SignInError
    data object RateLimited : SignInError
    data object RegistrationClosed : SignInError
    data object UsernameTaken : SignInError
    data object Unreachable : SignInError
    data class Server(val detail: String) : SignInError
}

/** Signed in as another account than the one this library syncs with: upload or start fresh? */
data class AccountChoice(val previousAccount: String?, val unsyncedChanges: Int, val credentials: Credentials)

data class SignInForm(
    val mode: SignInMode = SignInMode.SIGN_IN,
    val submitting: Boolean = false,
    val error: SignInError? = null,
    /** `http://` to a private address: the user must confirm before anything is sent. */
    val confirmUnencrypted: String? = null,
    val choice: AccountChoice? = null,
)

data class AccountUiState(val sync: SyncState = SyncState(), val form: SignInForm = SignInForm())

class AccountViewModel(private val service: SyncService, private val sync: SyncController) : ViewModel() {
    private val form = MutableStateFlow(SignInForm())

    val state: StateFlow<AccountUiState> = combine(sync.state, form) { s, f -> AccountUiState(s, f) }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), AccountUiState(sync.state.value, form.value))

    // The fields own their text; copying it through UI state echoes typing back late and drops keystrokes.
    val server = TextFieldState()
    val username = TextFieldState()
    val password = TextFieldState()

    init {
        viewModelScope.launch {
            if (sync.state.value.account != null) return@launch
            val last = service.identity()
            if (server.text.isEmpty()) last.server?.let(server::setTextAndPlaceCursorAtEnd)
            if (username.text.isEmpty()) last.accountName?.let(username::setTextAndPlaceCursorAtEnd)
        }
    }

    fun setMode(mode: SignInMode) = form.update { it.copy(mode = mode, error = null) }

    fun clearError() = form.update { if (it.error == null) it else it.copy(error = null) }

    fun submit() {
        val f = form.value
        if (f.submitting) return
        val url = when (val address = ServerAddress.parse(server.text.toString())) {
            is ServerAddress.Secure -> address.url
            is ServerAddress.Unencrypted -> return form.update { it.copy(confirmUnencrypted = address.url) }
            ServerAddress.PublicUnencrypted -> return form.update { it.copy(error = SignInError.PublicUnencrypted) }
            ServerAddress.Invalid -> return form.update { it.copy(error = SignInError.InvalidAddress) }
        }
        signIn(url)
    }

    fun confirmUnencrypted() {
        val url = form.value.confirmUnencrypted ?: return
        form.update { it.copy(confirmUnencrypted = null) }
        signIn(url)
    }

    fun cancelUnencrypted() = form.update { it.copy(confirmUnencrypted = null) }

    private fun signIn(url: String) {
        val f = form.value
        val name = username.text.trim().toString()
        val secret = password.text.toString()
        if (name.isEmpty() || secret.isEmpty()) return form.update { it.copy(error = SignInError.MissingFields) }
        form.update { it.copy(submitting = true, error = null) }
        viewModelScope.launch {
            try {
                val session = service.signIn(url, name, secret, f.mode == SignInMode.CREATE_ACCOUNT)
                val credentials = Credentials(url, name, session.token, session.userId)
                if (service.needsAccountChoice(url, session.userId)) {
                    val choice = AccountChoice(service.identity().accountName, service.pendingChangeCount(), credentials)
                    password.clearText()
                    form.update { it.copy(submitting = false, choice = choice) }
                } else {
                    service.bind(url, session.userId, name)
                    finish(credentials)
                }
            } catch (e: SyncException) {
                form.update { it.copy(submitting = false, error = e.toSignInError()) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                form.update { it.copy(submitting = false, error = SignInError.Server(e.message ?: "Something went wrong.")) }
            }
        }
    }

    /** [keepNotes]: upload this device's notes to the new account; otherwise replace them with its notes. */
    fun resolveChoice(keepNotes: Boolean) {
        val choice = form.value.choice ?: return
        viewModelScope.launch {
            val c = choice.credentials
            try {
                service.switchAccount(c.server, c.userId, c.username, keepNotes)
                finish(c)
            } catch (e: SyncException) {
                form.update { it.copy(error = e.toSignInError()) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                form.update { it.copy(error = SignInError.Server(e.message ?: "Could not switch account.")) }
            }
        }
    }

    /** Nothing changes locally; the new session is discarded on the server too. */
    fun cancelChoice() {
        val choice = form.value.choice ?: return
        form.update { it.copy(choice = null) }
        viewModelScope.launch { runCatching { service.signOut(choice.credentials.server, choice.credentials.token) } }
    }

    fun syncNow() = sync.syncNow()

    fun signOut() {
        sync.signOut()
        form.update { SignInForm() }
    }

    private suspend fun finish(credentials: Credentials) {
        sync.signIn(credentials)
        password.clearText()
        form.update { SignInForm() }
    }

    private fun SyncException.toSignInError(): SignInError = when {
        code == "unauthorized" || serverCode == "invalid_credentials" -> SignInError.WrongCredentials
        serverCode == "rate_limited" -> SignInError.RateLimited
        serverCode == "registration_closed" -> SignInError.RegistrationClosed
        serverCode == "username_taken" -> SignInError.UsernameTaken
        serverCode == "invalid_credentials_format" -> SignInError.Server(detail.replaceFirstChar { it.uppercase() })
        code == "network" -> SignInError.Unreachable
        else -> SignInError.Server(detail)
    }
}
