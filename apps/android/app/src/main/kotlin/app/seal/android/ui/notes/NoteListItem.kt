package app.seal.android.ui.notes

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.seal.android.R
import app.seal.android.ui.common.RelativeDate
import app.seal.android.ui.common.label
import app.seal.android.ui.theme.SealTheme
import app.seal.android.ui.theme.Space
import app.seal.core.NoteRow
import java.time.ZoneId

/** What a row offers on long press; Trash rows offer restore instead of pin. */
data class NoteRowActions(
    val onOpen: () -> Unit,
    val onTogglePin: (() -> Unit)? = null,
    val onTrash: (() -> Unit)? = null,
    val onRestore: (() -> Unit)? = null,
    val onDeleteForever: (() -> Unit)? = null,
)

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun NoteListItem(note: NoteRow, now: Long, actions: NoteRowActions, modifier: Modifier = Modifier) {
    val colors = SealTheme.colors
    val type = SealTheme.type
    var menuOpen by remember { mutableStateOf(false) }
    val haptics = LocalHapticFeedback.current
    val title = note.title.ifEmpty { stringResource(R.string.untitled) }
    val date = RelativeDate.of(note.updatedAt, now, ZoneId.systemDefault()).label()
    val pinnedLabel = stringResource(R.string.pinned)

    Box(modifier) {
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
                }
                .padding(horizontal = Space.l, vertical = Space.m),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(title, style = type.noteTitle, color = colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (note.preview.isNotEmpty()) {
                Text(
                    note.preview, style = type.notePreview, color = colors.secondaryText, maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(Space.xs)) {
                if (note.pinned) {
                    Icon(
                        painterResource(R.drawable.ic_push_pin_fill1), contentDescription = null,
                        tint = colors.tertiaryText, modifier = Modifier.size(12.dp),
                    )
                }
                Text(date, style = type.noteDate, color = colors.tertiaryText, maxLines = 1)
            }
        }
        RowMenu(note, menuOpen, actions) { menuOpen = false }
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
    val tint = if (destructive) SealTheme.colors.destructive else SealTheme.colors.text
    DropdownMenuItem(
        text = { Text(stringResource(label), color = tint) },
        leadingIcon = { Icon(painterResource(icon), contentDescription = null, tint = tint) },
        onClick = onClick,
    )
}
