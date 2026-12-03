package app.shuin.android.ui.editor

import android.content.Intent
import android.graphics.Typeface
import android.view.inputmethod.InputMethodManager
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.isImeVisible
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.content.res.ResourcesCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.shuin.android.R
import app.shuin.android.data.settings.NoteFont
import app.shuin.android.data.settings.Settings
import app.shuin.android.ui.notes.EmptyState
import app.shuin.android.ui.notes.MenuItem
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Space
import app.shuin.editor.EditorTheme
import app.shuin.editor.ShuinEditText

@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun EditorRoute(viewModel: EditorViewModel, settings: Settings, focusOnOpen: Boolean, onClose: () -> Unit) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = ShuinTheme.colors
    val snackbars = remember { SnackbarHostState() }
    var editor by remember { mutableStateOf<ShuinEditText?>(null) }
    var suggestions by remember { mutableStateOf(emptyList<String>()) }
    val conflictText = stringResource(R.string.conflicted_copy_saved)
    val context = LocalContext.current

    LaunchedEffect(state.closed) { if (state.closed) onClose() }
    LaunchedEffect(state.adopt, editor) {
        val text = state.adopt ?: return@LaunchedEffect
        editor?.adoptText(text) ?: return@LaunchedEffect
        viewModel.adopted()
    }
    LaunchedEffect(state.conflictSaved) {
        if (state.conflictSaved) {
            // Acknowledge after: clearing the flag first changes this effect's key and cancels the snackbar.
            snackbars.showSnackbar(conflictText, withDismissAction = true, duration = SnackbarDuration.Long)
            viewModel.conflictNoticeShown()
        }
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_STOP) viewModel.saveNow() }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }

    Scaffold(
        containerColor = colors.editor,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(containerColor = colors.editor, scrolledContainerColor = colors.editor),
                navigationIcon = {
                    IconButton(onClick = onClose) {
                        Icon(painterResource(R.drawable.ic_arrow_back), stringResource(R.string.action_back))
                    }
                },
                title = {},
                actions = {
                    if (state.initialText != null && !state.trashed) {
                        IconButton(onClick = viewModel::togglePin) {
                            Icon(
                                painterResource(if (state.pinned) R.drawable.ic_push_pin_fill1 else R.drawable.ic_push_pin),
                                stringResource(if (state.pinned) R.string.action_unpin else R.string.action_pin),
                                tint = if (state.pinned) colors.text else colors.secondaryText,
                            )
                        }
                    }
                    if (state.initialText != null) {
                        EditorMenu(
                            trashed = state.trashed,
                            onShare = {
                                val text = editor?.text?.toString().orEmpty()
                                val send = Intent(Intent.ACTION_SEND).setType("text/markdown").putExtra(Intent.EXTRA_TEXT, text)
                                context.startActivity(Intent.createChooser(send, null))
                            },
                            onTrash = viewModel::trash,
                            onRestore = viewModel::restore,
                        )
                    }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbars, Modifier.imePadding()) },
    ) { padding ->
        val initial = state.initialText
        when {
            state.missing -> Box(Modifier.padding(padding).fillMaxSize(), contentAlignment = Alignment.Center) {
                EmptyState(stringResource(R.string.note_missing), null)
            }
            initial == null -> Unit
            else -> Column(Modifier.padding(padding).consumeWindowInsets(padding).fillMaxSize().imePadding()) {
                // Through Compose: a View-only focus let a hardware key move focus to Back, so Enter closed the note.
                val focus = remember { FocusRequester() }
                AndroidView(
                    factory = { ctx ->
                        ShuinEditText(ctx).apply {
                            configure(
                                EditorTheme(ctx, colors.isDark, settings.textSizeSp.toFloat(), settings.lineSpacing.dp),
                                settings.checksSpelling,
                            )
                            typeface = when (settings.font) {
                                NoteFont.SOURCE_SANS -> ResourcesCompat.getFont(ctx, R.font.source_sans)
                                NoteFont.SERIF -> Typeface.SERIF
                                NoteFont.MONO -> Typeface.MONOSPACE
                            }
                            setMarkdown(initial)
                            onTextChanged = viewModel::textChanged
                            onTagQuery = { query -> suggestions = if (query == null) emptyList() else suggestTags(query) }
                            editor = this
                        }
                    },
                    update = { it.readOnly = state.trashed },
                    modifier = Modifier.weight(1f).fillMaxWidth().focusRequester(focus),
                )
                LaunchedEffect(Unit) {
                    if (focusOnOpen && !state.trashed) {
                        focus.requestFocus()
                        editor?.post { editor?.showKeyboard() }
                    }
                }
                when {
                    suggestions.isNotEmpty() -> TagSuggestions(suggestions) { editor?.completeTag(it) }
                    WindowInsets.isImeVisible && !state.trashed -> FormatBar(
                        onFormat = { editor?.applyFormat(it) },
                        onHideKeyboard = { editor?.hideKeyboard() },
                    )
                }
            }
        }
    }
}

@Composable
private fun TagSuggestions(tags: List<String>, onPick: (String) -> Unit) {
    val colors = ShuinTheme.colors
    Row(
        Modifier.fillMaxWidth().background(colors.list).horizontalScroll(rememberScrollState())
            .padding(horizontal = Space.m, vertical = Space.s),
        horizontalArrangement = Arrangement.spacedBy(Space.s),
    ) {
        for (tag in tags) {
            Text(
                "#$tag",
                style = ShuinTheme.type.notePreview,
                color = colors.accent,
                modifier = Modifier.clip(RoundedCornerShape(50)).background(colors.controlFill).clickable { onPick(tag) }
                    .padding(horizontal = Space.m, vertical = Space.s),
            )
        }
    }
}

@Composable
private fun EditorMenu(trashed: Boolean, onShare: () -> Unit, onTrash: () -> Unit, onRestore: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    IconButton(onClick = { open = true }) {
        Icon(painterResource(R.drawable.ic_more_vert), stringResource(R.string.action_more))
    }
    DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
        MenuItem(R.string.action_share, R.drawable.ic_share) { open = false; onShare() }
        if (trashed) {
            MenuItem(R.string.action_restore, R.drawable.ic_restore_from_trash) { open = false; onRestore() }
        } else {
            MenuItem(R.string.action_move_to_trash, R.drawable.ic_delete) { open = false; onTrash() }
        }
    }
}

private fun ShuinEditText.hideKeyboard() {
    context.getSystemService(InputMethodManager::class.java)?.hideSoftInputFromWindow(windowToken, 0)
}

private fun ShuinEditText.showKeyboard() {
    context.getSystemService(InputMethodManager::class.java)
        ?.showSoftInput(this, 0)
}
