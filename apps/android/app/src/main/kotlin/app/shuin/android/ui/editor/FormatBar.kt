package app.shuin.android.ui.editor

import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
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
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.PopupProperties
import app.shuin.android.R
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Space
import app.shuin.core.FormatCommand

/** The Mac's format bar, laid out for a thumb: block styles first, then inline, then indent. */
@Composable
fun FormatBar(onFormat: (FormatCommand) -> Unit, onHideKeyboard: () -> Unit, modifier: Modifier = Modifier) {
    val colors = ShuinTheme.colors
    val haptics = LocalHapticFeedback.current
    val format: (FormatCommand) -> Unit = {
        haptics.performHapticFeedback(HapticFeedbackType.KeyboardTap)
        onFormat(it)
    }
    Box(modifier.fillMaxWidth().background(colors.list)) {
        HorizontalDivider(color = colors.divider)
        Row(Modifier.height(BarHeight), verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier.weight(1f).horizontalScroll(rememberScrollState()).padding(horizontal = Space.xs),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                HeadingMenu(format)
                Divider()
                BarButton(R.drawable.ic_check_box, R.string.format_checklist) { format(FormatCommand.TodoList) }
                ListMenu(format)
                Divider()
                BarButton(R.drawable.ic_format_bold, R.string.format_bold) { format(FormatCommand.Bold) }
                BarButton(R.drawable.ic_format_italic, R.string.format_italic) { format(FormatCommand.Italic) }
                BarButton(R.drawable.ic_ink_highlighter, R.string.format_highlight) { format(FormatCommand.Highlight) }
                BarButton(R.drawable.ic_format_strikethrough, R.string.format_strikethrough) {
                    format(FormatCommand.Strikethrough)
                }
                Divider()
                BarButton(R.drawable.ic_link, R.string.format_link) { format(FormatCommand.Link) }
                BarButton(R.drawable.ic_code, R.string.format_code) { format(FormatCommand.Code) }
                Divider()
                BarButton(R.drawable.ic_format_indent_decrease, R.string.format_outdent) { format(FormatCommand.Outdent) }
                BarButton(R.drawable.ic_format_indent_increase, R.string.format_indent) { format(FormatCommand.Indent) }
            }
            VerticalDivider(Modifier.height(24.dp), color = colors.divider)
            BarButton(R.drawable.ic_keyboard_hide, R.string.action_hide_keyboard, onHideKeyboard)
        }
    }
}

@Composable
private fun HeadingMenu(format: (FormatCommand) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val label = stringResource(R.string.format_heading)
    Box {
        IconButton(onClick = { open = true }, modifier = Modifier.semantics { contentDescription = label }) {
            Text("H", style = ShuinTheme.type.label.copy(fontWeight = FontWeight.Bold), color = ShuinTheme.colors.secondaryText)
        }
        BarMenu(open, onDismiss = { open = false }) {
            MenuChoice(R.string.format_title) { open = false; format(FormatCommand.Heading(1)) }
            MenuChoice(R.string.format_heading_2) { open = false; format(FormatCommand.Heading(2)) }
            MenuChoice(R.string.format_subheading) { open = false; format(FormatCommand.Heading(3)) }
            MenuChoice(R.string.format_body) { open = false; format(FormatCommand.Heading(0)) }
        }
    }
}

@Composable
private fun ListMenu(format: (FormatCommand) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box {
        BarButton(R.drawable.ic_format_list_bulleted, R.string.format_lists) { open = true }
        BarMenu(open, onDismiss = { open = false }) {
            MenuChoice(R.string.format_bulleted, R.drawable.ic_format_list_bulleted) {
                open = false; format(FormatCommand.BulletList)
            }
            MenuChoice(R.string.format_numbered, R.drawable.ic_format_list_numbered) {
                open = false; format(FormatCommand.NumberedList)
            }
            MenuChoice(R.string.format_checklist, R.drawable.ic_check_box) { open = false; format(FormatCommand.TodoList) }
            MenuChoice(R.string.format_quote, R.drawable.ic_format_quote) { open = false; format(FormatCommand.Quote) }
        }
    }
}

// Not focusable: a focusable popup takes focus from the editor and the keyboard closes under it.
@Composable
private fun BarMenu(open: Boolean, onDismiss: () -> Unit, content: @Composable () -> Unit) {
    DropdownMenu(
        expanded = open,
        onDismissRequest = onDismiss,
        properties = PopupProperties(focusable = false),
        containerColor = ShuinTheme.colors.editor,
    ) { content() }
}

@Composable
private fun MenuChoice(label: Int, icon: Int? = null, onClick: () -> Unit) {
    DropdownMenuItem(
        text = { Text(stringResource(label), style = ShuinTheme.type.body, color = ShuinTheme.colors.text) },
        leadingIcon = icon?.let { { Icon(painterResource(it), contentDescription = null, tint = ShuinTheme.colors.secondaryText) } },
        onClick = onClick,
    )
}

@Composable
private fun BarButton(icon: Int, label: Int, onClick: () -> Unit) {
    IconButton(onClick = onClick) {
        Icon(
            painterResource(icon), contentDescription = stringResource(label), tint = ShuinTheme.colors.secondaryText,
            modifier = Modifier.size(22.dp),
        )
    }
}

@Composable
private fun Divider() {
    VerticalDivider(Modifier.padding(horizontal = Space.xs).height(20.dp), color = ShuinTheme.colors.divider)
}

private val BarHeight = 48.dp
