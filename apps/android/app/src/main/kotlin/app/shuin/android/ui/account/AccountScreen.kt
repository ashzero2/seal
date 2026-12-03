package app.shuin.android.ui.account

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.KeyboardActionHandler
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.TextObfuscationMode
import androidx.compose.foundation.text.input.TextFieldState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedSecureTextField
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import kotlinx.coroutines.flow.drop
import app.shuin.android.R
import app.shuin.android.data.sync.SyncState
import app.shuin.android.ui.theme.Radius
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Space

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AccountRoute(viewModel: AccountViewModel, onClose: () -> Unit) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = ShuinTheme.colors
    Scaffold(
        containerColor = colors.list,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(containerColor = colors.list, scrolledContainerColor = colors.list),
                navigationIcon = {
                    IconButton(onClick = onClose) {
                        Icon(painterResource(R.drawable.ic_arrow_back), stringResource(R.string.action_back))
                    }
                },
                title = { Text(stringResource(R.string.account_title), style = ShuinTheme.type.screenTitle) },
            )
        },
    ) { padding ->
        Column(
            Modifier.padding(padding).fillMaxSize().imePadding().verticalScroll(rememberScrollState())
                .padding(horizontal = Space.l, vertical = Space.m),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 480.dp).fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Space.l)) {
                val choice = state.form.choice
                when {
                    choice != null -> AccountChoiceContent(choice, viewModel::resolveChoice, viewModel::cancelChoice)
                    state.sync.account != null -> SignedInContent(state, viewModel::syncNow, viewModel::signOut)
                    else -> SignInContent(state, viewModel)
                }
            }
        }
    }
    state.form.confirmUnencrypted?.let { url ->
        AlertDialog(
            onDismissRequest = viewModel::cancelUnencrypted,
            containerColor = colors.editor,
            title = { Text(stringResource(R.string.unencrypted_title)) },
            text = { Text(stringResource(R.string.unencrypted_detail, url), color = colors.secondaryText) },
            confirmButton = { TextButton(onClick = viewModel::confirmUnencrypted) { Text(stringResource(R.string.action_continue)) } },
            dismissButton = { TextButton(onClick = viewModel::cancelUnencrypted) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun SignInContent(state: AccountUiState, viewModel: AccountViewModel) {
    val form = state.form
    val colors = ShuinTheme.colors
    if (state.sync.problem != null) StatusCard(state.sync)
    Text(stringResource(R.string.sign_in_intro), style = ShuinTheme.type.body, color = colors.secondaryText)
    SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
        SignInMode.entries.forEachIndexed { index, mode ->
            SegmentedButton(
                selected = form.mode == mode,
                onClick = { viewModel.setMode(mode) },
                shape = SegmentedButtonDefaults.itemShape(index, SignInMode.entries.size),
                colors = SegmentedButtonDefaults.colors(
                    activeContainerColor = colors.selection, activeContentColor = colors.text,
                    inactiveContainerColor = colors.list, inactiveContentColor = colors.secondaryText,
                    activeBorderColor = colors.divider, inactiveBorderColor = colors.divider,
                ),
                icon = {},
            ) {
                Text(stringResource(if (mode == SignInMode.SIGN_IN) R.string.sign_in else R.string.create_account))
            }
        }
    }
    Field(
        state = viewModel.server, onEdit = viewModel::clearError, label = R.string.field_server,
        placeholder = stringResource(R.string.field_server_hint),
        keyboard = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Next, autoCorrectEnabled = false),
    )
    Field(
        state = viewModel.username, onEdit = viewModel::clearError, label = R.string.field_username,
        keyboard = KeyboardOptions(imeAction = ImeAction.Next, autoCorrectEnabled = false),
    )
    Field(
        state = viewModel.password, onEdit = viewModel::clearError, label = R.string.field_password,
        keyboard = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go, autoCorrectEnabled = false),
        onAction = { viewModel.submit() },
        secret = true,
    )
    form.error?.let { Text(it.message(), style = ShuinTheme.type.notePreview, color = colors.destructive) }
    Button(
        onClick = viewModel::submit,
        enabled = !form.submitting,
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(Radius.field),
        colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
    ) {
        if (form.submitting) {
            CircularProgressIndicator(Modifier.size(18.dp), color = colors.onAccent, strokeWidth = 2.dp)
        } else {
            Text(stringResource(if (form.mode == SignInMode.SIGN_IN) R.string.sign_in else R.string.create_account))
        }
    }
}

@Composable
private fun SignedInContent(state: AccountUiState, onSyncNow: () -> Unit, onSignOut: () -> Unit) {
    val colors = ShuinTheme.colors
    val account = state.sync.account ?: return
    var confirmSignOut by rememberSaveable { mutableStateOf(false) }
    Column(verticalArrangement = Arrangement.spacedBy(Space.xs)) {
        Text(stringResource(R.string.signed_in_as, account.username), style = ShuinTheme.type.noteTitle, color = colors.text)
        Text(account.server, style = ShuinTheme.type.notePreview, color = colors.secondaryText)
    }
    StatusCard(state.sync)
    Button(
        onClick = onSyncNow,
        enabled = !state.sync.syncing,
        modifier = Modifier.fillMaxWidth(),
        shape = RoundedCornerShape(Radius.field),
        colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.onAccent),
    ) { Text(stringResource(R.string.action_sync_now)) }
    OutlinedButton(onClick = { confirmSignOut = true }, modifier = Modifier.fillMaxWidth(), shape = RoundedCornerShape(Radius.field)) {
        Icon(painterResource(R.drawable.ic_logout), contentDescription = null, tint = colors.destructive, modifier = Modifier.size(18.dp))
        Text(stringResource(R.string.action_sign_out), color = colors.destructive, modifier = Modifier.padding(start = Space.s))
    }
    if (confirmSignOut) {
        AlertDialog(
            onDismissRequest = { confirmSignOut = false },
            containerColor = colors.editor,
            title = { Text(stringResource(R.string.sign_out_confirm_title)) },
            text = { Text(stringResource(R.string.sign_out_confirm_detail), color = colors.secondaryText) },
            confirmButton = {
                TextButton(onClick = { confirmSignOut = false; onSignOut() }) {
                    Text(stringResource(R.string.action_sign_out), color = colors.destructive)
                }
            },
            dismissButton = { TextButton(onClick = { confirmSignOut = false }) { Text(stringResource(R.string.cancel)) } },
        )
    }
}

@Composable
private fun ColumnScope.AccountChoiceContent(choice: AccountChoice, onResolve: (keepNotes: Boolean) -> Unit, onCancel: () -> Unit) {
    val colors = ShuinTheme.colors
    val newName = choice.credentials.username
    // A server reset can re-create the same username as a new account; naming both "alice" would read as nonsense.
    val oldName = choice.previousAccount?.takeIf { it != newName } ?: stringResource(R.string.choice_another_account)
    Text(stringResource(R.string.choice_title, oldName), style = ShuinTheme.type.screenTitle, color = colors.text)
    Text(stringResource(R.string.choice_detail, newName), style = ShuinTheme.type.body, color = colors.secondaryText)
    ChoiceCard(
        title = stringResource(R.string.choice_upload, newName),
        detail = stringResource(R.string.choice_upload_detail, newName),
        onClick = { onResolve(true) },
    )
    ChoiceCard(
        title = stringResource(R.string.choice_fresh, newName),
        detail = if (choice.unsyncedChanges > 0) {
            pluralStringResource(R.plurals.choice_fresh_loses, choice.unsyncedChanges, choice.unsyncedChanges)
        } else {
            stringResource(R.string.choice_fresh_detail)
        },
        destructive = true,
        onClick = { onResolve(false) },
    )
    TextButton(onClick = onCancel, modifier = Modifier.align(Alignment.End)) { Text(stringResource(R.string.cancel)) }
}

@Composable
private fun ChoiceCard(title: String, detail: String, onClick: () -> Unit, destructive: Boolean = false) {
    val colors = ShuinTheme.colors
    Surface(
        onClick = onClick,
        shape = RoundedCornerShape(Radius.card),
        color = colors.controlFill,
        modifier = Modifier.fillMaxWidth(),
    ) {
        Column(Modifier.padding(Space.l), verticalArrangement = Arrangement.spacedBy(Space.xs)) {
            Text(title, style = ShuinTheme.type.noteTitle, color = if (destructive) colors.destructive else colors.text)
            Text(detail, style = ShuinTheme.type.notePreview, color = colors.secondaryText)
        }
    }
}

@Composable
private fun StatusCard(sync: SyncState) {
    val colors = ShuinTheme.colors
    Surface(shape = RoundedCornerShape(Radius.card), color = colors.controlFill, modifier = Modifier.fillMaxWidth()) {
        Row(Modifier.padding(Space.l), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.m)) {
            Icon(painterResource(sync.statusIcon()), contentDescription = null, tint = colors.secondaryText)
            Text(sync.statusText(), style = ShuinTheme.type.notePreview, color = colors.text)
        }
    }
}

@Composable
private fun Field(
    state: TextFieldState,
    onEdit: () -> Unit,
    label: Int,
    keyboard: KeyboardOptions,
    placeholder: String? = null,
    onAction: KeyboardActionHandler? = null,
    secret: Boolean = false,
) {
    val colors = ShuinTheme.colors
    LaunchedEffect(state) { snapshotFlow { state.text.toString() }.drop(1).collect { onEdit() } }
    val fieldColors = OutlinedTextFieldDefaults.colors(
        focusedBorderColor = colors.accent, unfocusedBorderColor = colors.divider,
        focusedLabelColor = colors.accent, unfocusedLabelColor = colors.secondaryText,
        cursorColor = colors.accent, focusedContainerColor = colors.editor, unfocusedContainerColor = colors.editor,
    )
    val labelText = stringResource(label)
    val placeholderText = placeholder?.let { text -> @Composable { Text(text, color = colors.tertiaryText) } }
    val shape = RoundedCornerShape(Radius.field)
    if (secret) {
        var visible by rememberSaveable { mutableStateOf(false) }
        OutlinedSecureTextField(
            state = state,
            label = { Text(labelText) },
            textObfuscationMode = if (visible) TextObfuscationMode.Visible else TextObfuscationMode.RevealLastTyped,
            keyboardOptions = keyboard,
            onKeyboardAction = onAction,
            trailingIcon = {
                IconButton(onClick = { visible = !visible }) {
                    Icon(
                        painterResource(if (visible) R.drawable.ic_visibility_off else R.drawable.ic_visibility),
                        stringResource(if (visible) R.string.action_hide_password else R.string.action_show_password),
                        tint = colors.secondaryText,
                    )
                }
            },
            shape = shape,
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )
    } else {
        OutlinedTextField(
            state = state,
            label = { Text(labelText) },
            placeholder = placeholderText,
            lineLimits = TextFieldLineLimits.SingleLine,
            keyboardOptions = keyboard,
            onKeyboardAction = onAction,
            shape = shape,
            colors = fieldColors,
            modifier = Modifier.fillMaxWidth(),
        )
    }
}

@Composable
private fun SignInError.message(): String = when (this) {
    SignInError.InvalidAddress -> stringResource(R.string.error_invalid_address)
    SignInError.PublicUnencrypted -> stringResource(R.string.error_public_unencrypted)
    SignInError.MissingFields -> stringResource(R.string.error_missing_fields)
    SignInError.WrongCredentials -> stringResource(R.string.error_wrong_credentials)
    SignInError.RateLimited -> stringResource(R.string.error_rate_limited)
    SignInError.RegistrationClosed -> stringResource(R.string.error_registration_closed)
    SignInError.UsernameTaken -> stringResource(R.string.error_username_taken)
    SignInError.Unreachable -> stringResource(R.string.error_unreachable)
    is SignInError.Server -> detail
}
