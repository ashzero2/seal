package app.seal.android.ui.notes

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.RadioButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberDrawerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.seal.android.R
import app.seal.android.data.sync.SyncNotice
import app.seal.android.ui.common.rememberNow
import app.seal.android.ui.theme.SealTheme
import app.seal.android.ui.theme.Size
import app.seal.android.ui.theme.Space
import app.seal.core.NoteRow
import app.seal.core.NoteSort
import kotlinx.coroutines.launch

@Composable
fun NotesRoute(viewModel: NotesViewModel, onOpenNote: (id: String, isNew: Boolean) -> Unit, onOpenAccount: () -> Unit) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val drawer = rememberDrawerState(DrawerValue.Closed)
    val snackbars = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    var confirm by remember { mutableStateOf<Confirm?>(null) }
    val movedToTrash = stringResource(R.string.moved_to_trash)
    val undo = stringResource(R.string.action_undo)

    BackHandler(drawer.isOpen) { scope.launch { drawer.close() } }
    BackHandler(state.searching && !drawer.isOpen) { viewModel.closeSearch() }

    val notice = state.notice
    val noticeText = notice?.let { noticeText(it) }
    val show = stringResource(R.string.action_show)
    LaunchedEffect(notice) {
        if (notice == null || noticeText == null) return@LaunchedEffect
        val action = if (notice is SyncNotice.ConflictedCopies) show else null
        val result = snackbars.showSnackbar(noticeText, action, withDismissAction = true, duration = SnackbarDuration.Long)
        if (result == SnackbarResult.ActionPerformed) viewModel.showConflictedCopies()
        viewModel.dismiss(notice)
    }

    fun trash(id: String) {
        viewModel.trash(id)
        scope.launch {
            snackbars.currentSnackbarData?.dismiss()
            val result = snackbars.showSnackbar(movedToTrash, undo, duration = SnackbarDuration.Short)
            if (result == SnackbarResult.ActionPerformed) viewModel.restore(id)
        }
    }

    ModalNavigationDrawer(
        drawerState = drawer,
        drawerContent = {
            ModalDrawerSheet(
                drawerContainerColor = SealTheme.colors.sidebar,
                modifier = Modifier.width(Size.drawerWidth),
            ) {
                Sidebar(
                    selection = state.selection,
                    counts = state.counts,
                    tags = state.tags,
                    onSelect = {
                        viewModel.select(it)
                        scope.launch { drawer.close() }
                    },
                    onToggleTag = viewModel::toggleTag,
                    sync = state.sync,
                    onOpenAccount = {
                        scope.launch { drawer.close() }
                        onOpenAccount()
                    },
                )
            }
        },
    ) {
        NotesScreen(
            state = state,
            snackbars = snackbars,
            onOpenSidebar = { scope.launch { drawer.open() } },
            onOpenSearch = viewModel::openSearch,
            onSearch = viewModel::setSearch,
            onCloseSearch = viewModel::closeSearch,
            onSort = viewModel::setSort,
            onEmptyTrash = { confirm = Confirm.EmptyTrash },
            onNewNote = { viewModel.newNote { onOpenNote(it, true) } },
            onRefresh = viewModel::refresh,
            actionsFor = { note ->
                if (state.selection == SidebarItem.Trash) {
                    NoteRowActions(
                        onOpen = { onOpenNote(note.id, false) },
                        onRestore = { viewModel.restore(note.id) },
                        onDeleteForever = { confirm = Confirm.DeleteForever(note.id) },
                    )
                } else {
                    NoteRowActions(
                        onOpen = { onOpenNote(note.id, false) },
                        onTogglePin = { viewModel.setPinned(note.id, !note.pinned) },
                        onTrash = { trash(note.id) },
                    )
                }
            },
        )
    }

    confirm?.let { pending ->
        ConfirmDialog(
            pending,
            onConfirm = {
                when (pending) {
                    Confirm.EmptyTrash -> viewModel.emptyTrash()
                    is Confirm.DeleteForever -> viewModel.deleteForever(pending.id)
                }
                confirm = null
            },
            onDismiss = { confirm = null },
        )
    }
}

private sealed interface Confirm {
    data object EmptyTrash : Confirm
    data class DeleteForever(val id: String) : Confirm
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun NotesScreen(
    state: NotesUiState,
    snackbars: SnackbarHostState,
    onOpenSidebar: () -> Unit,
    onOpenSearch: () -> Unit,
    onSearch: (String) -> Unit,
    onCloseSearch: () -> Unit,
    onSort: (NoteSort) -> Unit,
    onEmptyTrash: () -> Unit,
    onNewNote: () -> Unit,
    onRefresh: () -> Unit,
    actionsFor: (NoteRow) -> NoteRowActions,
) {
    val colors = SealTheme.colors
    val inTrash = state.selection == SidebarItem.Trash
    Scaffold(
        containerColor = colors.list,
        topBar = {
            TopAppBar(
                colors = TopAppBarDefaults.topAppBarColors(containerColor = colors.list, scrolledContainerColor = colors.list),
                navigationIcon = {
                    IconButton(onClick = onOpenSidebar) {
                        Icon(painterResource(R.drawable.ic_menu), stringResource(R.string.action_open_sidebar))
                    }
                },
                title = {
                    if (state.searching) {
                        SearchField(state.search, onSearch)
                    } else {
                        Text(state.selection.displayTitle(), style = SealTheme.type.screenTitle, maxLines = 1)
                    }
                },
                actions = {
                    if (state.searching) {
                        IconButton(onClick = onCloseSearch) {
                            Icon(painterResource(R.drawable.ic_close), stringResource(R.string.action_close_search))
                        }
                    } else {
                        IconButton(onClick = onOpenSearch) {
                            Icon(painterResource(R.drawable.ic_search), stringResource(R.string.action_search))
                        }
                        OverflowMenu(state.sort, onSort, onEmptyTrash = if (inTrash && !state.notes.isNullOrEmpty()) onEmptyTrash else null)
                    }
                },
            )
        },
        floatingActionButton = {
            if (!inTrash) {
                FloatingActionButton(onClick = onNewNote, containerColor = colors.accent, contentColor = colors.onAccent) {
                    Icon(painterResource(R.drawable.ic_edit_square), stringResource(R.string.action_new_note))
                }
            }
        },
        snackbarHost = { SnackbarHost(snackbars, Modifier.imePadding()) },
    ) { padding ->
        val notes = state.notes
        val content: @Composable () -> Unit = {
            when {
                notes == null -> Unit
                // Scrollable so a pull on an empty list still refreshes.
                notes.isEmpty() -> Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) { EmptyNotes(state) }
                else -> NoteList(notes, actionsFor)
            }
        }
        val modifier = Modifier.padding(padding).fillMaxSize()
        if (state.sync.account != null) {
            PullToRefreshBox(isRefreshing = state.sync.syncing, onRefresh = onRefresh, modifier = modifier) { content() }
        } else {
            Box(modifier) { content() }
        }
    }
}

@Composable
private fun noticeText(notice: SyncNotice): String = when (notice) {
    is SyncNotice.ConflictedCopies -> pluralStringResource(R.plurals.notice_conflicts, notice.count, notice.count)
    is SyncNotice.Refused -> pluralStringResource(R.plurals.notice_refused, notice.count, notice.count, notice.reason)
}

@Composable
private fun NoteList(notes: List<NoteRow>, actionsFor: (NoteRow) -> NoteRowActions) {
    val now by rememberNow()
    LazyColumn(contentPadding = PaddingValues(bottom = Space.xxl * 3)) {
        items(notes, key = { it.id }) { note ->
            NoteListItem(note, now, actionsFor(note), Modifier.animateItem())
            HorizontalDivider(Modifier.padding(start = Space.l), color = SealTheme.colors.divider)
        }
    }
}

@Composable
private fun EmptyNotes(state: NotesUiState) {
    when {
        state.searching && state.search.isNotBlank() -> EmptyState(
            R.drawable.ic_search, stringResource(R.string.empty_search_title),
            stringResource(R.string.empty_search_detail, state.search.trim()),
        )
        state.selection == SidebarItem.Trash -> EmptyState(R.drawable.ic_delete, stringResource(R.string.empty_trash_title), null)
        state.selection == SidebarItem.All -> EmptyState(
            R.drawable.ic_notes, stringResource(R.string.empty_all_title), stringResource(R.string.empty_all_detail),
        )
        else -> EmptyState(state.selection.icon(), stringResource(R.string.empty_filter_title), null)
    }
}

@Composable
private fun SearchField(text: String, onChange: (String) -> Unit) {
    val field = rememberTextFieldState(text)
    val focus = remember { FocusRequester() }
    LaunchedEffect(Unit) { focus.requestFocus() }
    LaunchedEffect(field) { snapshotFlow { field.text.toString() }.collect(onChange) }
    BasicTextField(
        state = field,
        lineLimits = TextFieldLineLimits.SingleLine,
        textStyle = SealTheme.type.body.copy(color = SealTheme.colors.text),
        cursorBrush = SolidColor(SealTheme.colors.accent),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        modifier = Modifier.focusRequester(focus),
        decorator = { inner ->
            if (field.text.isEmpty()) {
                Text(stringResource(R.string.search_hint), style = SealTheme.type.body, color = SealTheme.colors.tertiaryText)
            }
            inner()
        },
    )
}

@Composable
private fun OverflowMenu(sort: NoteSort, onSort: (NoteSort) -> Unit, onEmptyTrash: (() -> Unit)?) {
    var open by remember { mutableStateOf(false) }
    IconButton(onClick = { open = true }) {
        Icon(painterResource(R.drawable.ic_more_vert), stringResource(R.string.action_more))
    }
    DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
        Text(
            stringResource(R.string.action_sort), style = SealTheme.type.sectionLabel, color = SealTheme.colors.tertiaryText,
            modifier = Modifier.padding(horizontal = Space.l, vertical = Space.s),
        )
        for ((order, label) in listOf(
            NoteSort.UPDATED to R.string.sort_modified,
            NoteSort.CREATED to R.string.sort_created,
            NoteSort.TITLE to R.string.sort_title,
        )) {
            DropdownMenuItem(
                text = { Text(stringResource(label)) },
                leadingIcon = { RadioButton(selected = order == sort, onClick = null) },
                onClick = { onSort(order); open = false },
            )
        }
        if (onEmptyTrash != null) {
            HorizontalDivider(color = SealTheme.colors.divider)
            MenuItem(R.string.action_empty_trash, R.drawable.ic_delete_forever, destructive = true) {
                open = false
                onEmptyTrash()
            }
        }
    }
}

@Composable
private fun ConfirmDialog(confirm: Confirm, onConfirm: () -> Unit, onDismiss: () -> Unit) {
    val (title, detail, action) = when (confirm) {
        Confirm.EmptyTrash -> Triple(R.string.empty_trash_confirm_title, R.string.empty_trash_confirm_detail, R.string.action_empty_trash)
        is Confirm.DeleteForever -> Triple(
            R.string.delete_forever_confirm_title, R.string.delete_forever_confirm_detail, R.string.action_delete_forever,
        )
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = SealTheme.colors.editor,
        title = { Text(stringResource(title)) },
        text = { Text(stringResource(detail), color = SealTheme.colors.secondaryText) },
        confirmButton = {
            TextButton(onClick = onConfirm) { Text(stringResource(action), color = SealTheme.colors.destructive) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun SidebarItem.displayTitle(): String = when (this) {
    is SidebarItem.Tag -> name
    else -> stringResource(title())
}
