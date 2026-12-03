package app.shuin.android.ui.notes

import android.text.format.DateFormat
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.input.rememberTextFieldState
import androidx.compose.foundation.text.input.TextFieldLineLimits
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DrawerValue
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.FloatingActionButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalDrawerSheet
import androidx.compose.material3.ModalNavigationDrawer
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.RadioButton
import androidx.compose.material3.rememberDrawerState
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.shuin.android.data.sync.SyncNotice
import app.shuin.android.R
import app.shuin.android.ui.common.rememberNow
import app.shuin.android.ui.theme.Radius
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Size
import app.shuin.android.ui.theme.Space
import app.shuin.core.NoteRow
import app.shuin.core.NoteSort
import java.time.format.DateTimeFormatter
import java.time.ZoneId
import kotlinx.coroutines.launch

@Composable
fun NotesRoute(
    viewModel: NotesViewModel,
    onOpenNote: (id: String, isNew: Boolean) -> Unit,
    onOpenAccount: () -> Unit,
    onOpenSettings: () -> Unit,
) {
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
                drawerContainerColor = ShuinTheme.colors.sidebar,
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
                    onOpenSettings = {
                        scope.launch { drawer.close() }
                        onOpenSettings()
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
    val colors = ShuinTheme.colors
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
                title = { Text(state.selection.displayTitle(), style = ShuinTheme.type.screenTitle, maxLines = 1) },
                actions = {
                    OverflowMenu(state.sort, onSort, onEmptyTrash = if (inTrash && !state.notes.isNullOrEmpty()) onEmptyTrash else null)
                },
            )
        },
        floatingActionButton = {
            if (!inTrash) {
                FloatingActionButton(
                    onClick = onNewNote, containerColor = colors.accent, contentColor = colors.onAccent,
                    shape = RoundedCornerShape(Radius.fab),
                    elevation = FloatingActionButtonDefaults.elevation(defaultElevation = 2.dp, pressedElevation = 4.dp),
                ) {
                    Icon(painterResource(R.drawable.ic_add), stringResource(R.string.action_new_note))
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
                notes.isEmpty() -> BoxWithConstraints(Modifier.fillMaxSize()) {
                    val viewport = maxHeight
                    Box(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                        Box(Modifier.fillMaxWidth().heightIn(min = viewport), contentAlignment = Alignment.Center) { EmptyNotes(state) }
                    }
                }
                else -> NoteList(state, notes, actionsFor)
            }
        }
        Column(Modifier.padding(padding).fillMaxSize()) {
            SearchBar(state, onOpenSearch, onSearch, onCloseSearch)
            val modifier = Modifier.weight(1f).fillMaxWidth()
            if (state.sync.account != null) {
                PullToRefreshBox(isRefreshing = state.sync.syncing, onRefresh = onRefresh, modifier = modifier) { content() }
            } else {
                Box(modifier) { content() }
            }
        }
    }
}

/** Always in view, as in Apple Notes and Bear: search is how a tag-first library is navigated. */
@Composable
private fun SearchBar(state: NotesUiState, onOpen: () -> Unit, onSearch: (String) -> Unit, onClose: () -> Unit) {
    val colors = ShuinTheme.colors
    val hint = stringResource(R.string.search_hint)
    Row(
        Modifier
            .padding(horizontal = Space.l, vertical = Space.xs)
            .fillMaxWidth()
            .height(Size.searchField)
            .clip(RoundedCornerShape(Radius.field))
            .background(colors.controlFill)
            .then(if (state.searching) Modifier else Modifier.clickable(onClickLabel = hint, onClick = onOpen))
            .padding(start = Space.m),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(painterResource(R.drawable.ic_search), contentDescription = null, tint = colors.tertiaryText, modifier = Modifier.size(20.dp))
        Spacer(Modifier.width(Space.s))
        Box(Modifier.weight(1f)) {
            if (state.searching) {
                key(state.searchRevision) { SearchField(state.search, onSearch) }
            } else {
                Text(hint, style = ShuinTheme.type.body, color = colors.tertiaryText, maxLines = 1)
            }
        }
        if (state.searching) {
            IconButton(onClick = onClose) {
                Icon(painterResource(R.drawable.ic_close), stringResource(R.string.action_close_search), tint = colors.secondaryText)
            }
        }
    }
}

@Composable
private fun noticeText(notice: SyncNotice): String = when (notice) {
    is SyncNotice.ConflictedCopies -> pluralStringResource(R.plurals.notice_conflicts, notice.count, notice.count)
    is SyncNotice.Refused -> pluralStringResource(R.plurals.notice_refused, notice.count, notice.count, notice.reason)
    is SyncNotice.Incomplete -> stringResource(R.string.notice_incomplete)
}

@Composable
private fun NoteList(state: NotesUiState, notes: List<NoteRow>, actionsFor: (NoteRow) -> NoteRowActions) {
    val now by rememberNow()
    val sections = remember(notes, state.sort, state.selection, now) {
        sectionNotes(notes, state.sort, state.selection == SidebarItem.Trash, now, ZoneId.systemDefault())
    }
    val listState = rememberLazyListState()
    // The list keeps its first visible row in place, so a note pinned or synced in above it would land off-screen.
    // Read before the new sections are measured: afterwards the old top row has already moved down.
    val atTop by remember { derivedStateOf { listState.firstVisibleItemIndex == 0 && listState.firstVisibleItemScrollOffset == 0 } }
    val wasAtTop = atTop
    LaunchedEffect(sections) { if (wasAtTop) listState.scrollToItem(0) }
    LazyColumn(state = listState, contentPadding = PaddingValues(bottom = Space.xxl * 3)) {
        for (section in sections) {
            section.group?.let { group ->
                item(key = "section:$group", contentType = "section") {
                    Text(
                        group.label(), style = ShuinTheme.type.sectionLabel, color = ShuinTheme.colors.tertiaryText,
                        modifier = Modifier.animateItem().semantics { heading() }
                            .padding(start = Space.l + 2.dp, end = Space.l, top = Space.l, bottom = Space.xs),
                    )
                }
            }
            itemsIndexed(section.notes, key = { _, note -> note.id }, contentType = { _, _ -> "note" }) { index, note ->
                Column(Modifier.animateItem()) {
                    if (index > 0) HorizontalDivider(Modifier.padding(start = Space.l + 2.dp), color = ShuinTheme.colors.divider)
                    NoteListItem(note, now, actionsFor(note))
                }
            }
        }
    }
}

@Composable
private fun NoteGroup.label(): String = when (this) {
    NoteGroup.Pinned -> stringResource(R.string.pinned)
    NoteGroup.Notes -> stringResource(R.string.sidebar_all)
    NoteGroup.Today -> stringResource(R.string.group_today)
    NoteGroup.Yesterday -> stringResource(R.string.date_yesterday)
    NoteGroup.PreviousWeek -> stringResource(R.string.group_previous_week)
    NoteGroup.PreviousMonth -> stringResource(R.string.group_previous_month)
    is NoteGroup.Month -> {
        val locale = LocalConfiguration.current.locales[0]
        val pattern = DateFormat.getBestDateTimePattern(locale, if (showYear) "LLLLy" else "LLLL")
        month.format(DateTimeFormatter.ofPattern(pattern, locale))
    }
}

@Composable
private fun EmptyNotes(state: NotesUiState) {
    val selection = state.selection
    when {
        state.searching && state.search.isNotBlank() -> EmptyState(
            stringResource(R.string.empty_search_title), stringResource(R.string.empty_search_detail, state.search.trim()),
        )
        selection is SidebarItem.Tag -> EmptyState(
            stringResource(R.string.empty_tag_title, selection.path),
            stringResource(R.string.empty_tag_detail, NotesViewModel.tagLiteral(selection.path)),
        )
        else -> {
            val (title, detail) = when (selection) {
                SidebarItem.All -> R.string.empty_all_title to R.string.empty_all_detail
                SidebarItem.Untagged -> R.string.empty_untagged_title to R.string.empty_untagged_detail
                SidebarItem.Todo -> R.string.empty_todo_title to R.string.empty_todo_detail
                SidebarItem.Today -> R.string.empty_today_title to R.string.empty_today_detail
                SidebarItem.Pinned -> R.string.empty_pinned_title to R.string.empty_pinned_detail
                else -> R.string.empty_trash_title to R.string.empty_trash_detail
            }
            EmptyState(stringResource(title), stringResource(detail))
        }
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
        textStyle = ShuinTheme.type.body.copy(color = ShuinTheme.colors.text),
        cursorBrush = SolidColor(ShuinTheme.colors.accent),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
        modifier = Modifier.focusRequester(focus),
        decorator = { inner ->
            if (field.text.isEmpty()) {
                Text(stringResource(R.string.search_hint), style = ShuinTheme.type.body, color = ShuinTheme.colors.tertiaryText)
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
            stringResource(R.string.action_sort), style = ShuinTheme.type.sectionLabel, color = ShuinTheme.colors.tertiaryText,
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
            HorizontalDivider(color = ShuinTheme.colors.divider)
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
        containerColor = ShuinTheme.colors.editor,
        title = { Text(stringResource(title)) },
        text = { Text(stringResource(detail), color = ShuinTheme.colors.secondaryText) },
        confirmButton = {
            TextButton(onClick = onConfirm) { Text(stringResource(action), color = ShuinTheme.colors.destructive) }
        },
        dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun SidebarItem.displayTitle(): String = when (this) {
    is SidebarItem.Tag -> name
    else -> stringResource(title())
}
