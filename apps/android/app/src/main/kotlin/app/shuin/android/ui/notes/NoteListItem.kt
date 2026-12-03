package app.shuin.android.ui.notes

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxState
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.SwipeToDismissBoxDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shuin.android.R
import app.shuin.android.ui.common.RowDate
import app.shuin.android.ui.common.label
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Space
import app.shuin.core.NoteRow
import kotlinx.coroutines.launch
import java.time.ZoneId

/** What a row offers on swipe and long press; Trash rows offer restore instead of pin. */
data class NoteRowActions(
    val onOpen: () -> Unit,
    val onTogglePin: (() -> Unit)? = null,
    val onTrash: (() -> Unit)? = null,
    val onRestore: (() -> Unit)? = null,
    val onDeleteForever: (() -> Unit)? = null,
) {
    /** Swiping right keeps the note: pin it, or restore it from the Trash. */
    val startAction get() = onTogglePin ?: onRestore

    /** Swiping left removes it: to the Trash, or for good (behind a confirm). */
    val endAction get() = onTrash ?: onDeleteForever
}

@Composable
fun NoteListItem(note: NoteRow, now: Long, actions: NoteRowActions, modifier: Modifier = Modifier) {
    // Not saveable, and fresh per pin: a row swiped to the Trash and brought back by Undo, or moved to the
    // Pinned section mid-settle, would otherwise return still swiped off-screen.
    val threshold = SwipeToDismissBoxDefaults.positionalThreshold
    val swipe = remember(note.pinned) { SwipeToDismissBoxState(SwipeToDismissBoxValue.Settled, threshold) }
    val scope = rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    SwipeToDismissBox(
        state = swipe,
        modifier = modifier,
        enableDismissFromStartToEnd = actions.startAction != null,
        enableDismissFromEndToStart = actions.endAction != null,
        backgroundContent = { SwipeBackground(swipe, note, actions) },
        onDismiss = { direction ->
            haptics.performHapticFeedback(HapticFeedbackType.Confirm)
            if (direction == SwipeToDismissBoxValue.StartToEnd) actions.startAction?.invoke() else actions.endAction?.invoke()
            // Pinning keeps the row, and a declined delete-forever brings it back, so always settle home.
            scope.launch { swipe.reset() }
        },
    ) {
        RowContent(note, now, actions)
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun RowContent(note: NoteRow, now: Long, actions: NoteRowActions) {
    val colors = ShuinTheme.colors
    val type = ShuinTheme.type
    var menuOpen by remember { mutableStateOf(false) }
    val haptics = LocalHapticFeedback.current
    val title = note.title.ifEmpty { stringResource(R.string.untitled) }
    val date = RowDate.of(note.updatedAt, now, ZoneId.systemDefault()).label()
    val pinnedLabel = stringResource(R.string.pinned)
    val a11yActions = rowAccessibilityActions(note, actions)

    Box(Modifier.background(colors.list)) {
        Column(
            Modifier
                .fillMaxWidth()
                .combinedClickable(
                    onClick = actions.onOpen,
                    onLongClick = {
                        haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                        menuOpen = true
                    },
                )
                .semantics(mergeDescendants = true) {
                    if (note.pinned) contentDescription = "$title, $pinnedLabel"
                    customActions = a11yActions
                }
                .padding(start = Space.l + 2.dp, end = Space.l, top = Space.m - 1.dp, bottom = Space.m),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.s)) {
                Text(
                    title, style = type.noteTitle, color = colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (note.pinned) {
                    Icon(
                        painterResource(R.drawable.ic_push_pin_fill1), contentDescription = null,
                        tint = colors.tertiaryText, modifier = Modifier.size(13.dp),
                    )
                }
                Text(date, style = type.noteDate, color = colors.tertiaryText, maxLines = 1)
            }
            if (note.preview.isNotEmpty()) {
                Text(
                    note.preview, style = type.notePreview, color = colors.secondaryText, maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        RowMenu(note, menuOpen, actions) { menuOpen = false }
    }
}

@Composable
private fun SwipeBackground(state: SwipeToDismissBoxState, note: NoteRow, actions: NoteRowActions) {
    val colors = ShuinTheme.colors
    val keeping = state.dismissDirection == SwipeToDismissBoxValue.StartToEnd
    val removing = state.dismissDirection == SwipeToDismissBoxValue.EndToStart
    if (!keeping && !removing) return
    val (icon, label) = when {
        keeping && actions.onTogglePin != null ->
            R.drawable.ic_push_pin to if (note.pinned) R.string.action_unpin else R.string.action_pin
        keeping -> R.drawable.ic_restore_from_trash to R.string.action_restore
        actions.onTrash != null -> R.drawable.ic_delete to R.string.action_move_to_trash
        else -> R.drawable.ic_delete_forever to R.string.action_delete_forever
    }
    Box(
        Modifier.fillMaxSize().background(if (keeping) colors.secondaryText else colors.destructive).padding(horizontal = Space.xl),
        contentAlignment = if (keeping) Alignment.CenterStart else Alignment.CenterEnd,
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.s)) {
            Icon(painterResource(icon), contentDescription = null, tint = colors.list, modifier = Modifier.size(20.dp))
            Text(stringResource(label), style = ShuinTheme.type.sectionLabel, color = colors.list)
        }
    }
}

@Composable
private fun rowAccessibilityActions(note: NoteRow, actions: NoteRowActions): List<CustomAccessibilityAction> {
    val pin = stringResource(if (note.pinned) R.string.action_unpin else R.string.action_pin)
    val trash = stringResource(R.string.action_move_to_trash)
    val restore = stringResource(R.string.action_restore)
    val delete = stringResource(R.string.action_delete_forever)
    return buildList {
        actions.onTogglePin?.let { add(CustomAccessibilityAction(pin) { it(); true }) }
        actions.onRestore?.let { add(CustomAccessibilityAction(restore) { it(); true }) }
        actions.onTrash?.let { add(CustomAccessibilityAction(trash) { it(); true }) }
        actions.onDeleteForever?.let { add(CustomAccessibilityAction(delete) { it(); true }) }
    }
}

@Composable
private fun RowMenu(note: NoteRow, open: Boolean, actions: NoteRowActions, onDismiss: () -> Unit) {
    DropdownMenu(expanded = open, onDismissRequest = onDismiss) {
        actions.onTogglePin?.let { toggle ->
            MenuItem(if (note.pinned) R.string.action_unpin else R.string.action_pin, R.drawable.ic_push_pin) {
                onDismiss(); toggle()
            }
        }
        actions.onRestore?.let { MenuItem(R.string.action_restore, R.drawable.ic_restore_from_trash) { onDismiss(); it() } }
        actions.onTrash?.let { MenuItem(R.string.action_move_to_trash, R.drawable.ic_delete) { onDismiss(); it() } }
        actions.onDeleteForever?.let {
            MenuItem(R.string.action_delete_forever, R.drawable.ic_delete_forever, destructive = true) { onDismiss(); it() }
        }
    }
}

@Composable
internal fun MenuItem(label: Int, icon: Int, destructive: Boolean = false, onClick: () -> Unit) {
    val tint = if (destructive) ShuinTheme.colors.destructive else ShuinTheme.colors.text
    DropdownMenuItem(
        text = { Text(stringResource(label), color = tint) },
        leadingIcon = { Icon(painterResource(icon), contentDescription = null, tint = tint) },
        onClick = onClick,
    )
}
