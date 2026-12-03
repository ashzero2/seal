package app.shuin.android.ui.notes

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import app.shuin.android.R
import app.shuin.android.data.sync.SyncState
import app.shuin.android.ui.account.statusText
import app.shuin.android.ui.theme.Radius
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Size
import app.shuin.android.ui.theme.Space
import app.shuin.core.SidebarCounts

/** Smart lists, then the tag tree (tags are the navigation), then the Trash; sync is one quiet line below. */
@Composable
fun Sidebar(
    selection: SidebarItem,
    counts: SidebarCounts?,
    tags: List<TagRow>,
    onSelect: (SidebarItem) -> Unit,
    onToggleTag: (String) -> Unit,
    sync: SyncState,
    onOpenAccount: () -> Unit,
    onOpenSettings: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(modifier.windowInsetsPadding(WindowInsets.systemBars)) {
        Brand()
        SidebarItems(selection, counts, tags, onSelect, onToggleTag, Modifier.weight(1f).padding(horizontal = Space.s))
        HorizontalDivider(color = ShuinTheme.colors.divider)
        Row(verticalAlignment = Alignment.CenterVertically) {
            SyncLine(sync, onOpenAccount, Modifier.weight(1f))
            IconButton(onClick = onOpenSettings, modifier = Modifier.padding(end = Space.s)) {
                Icon(
                    painterResource(R.drawable.ic_settings), stringResource(R.string.action_settings),
                    tint = ShuinTheme.colors.secondaryText, modifier = Modifier.size(Size.icon),
                )
            }
        }
    }
}

@Composable
private fun Brand() {
    val colors = ShuinTheme.colors
    Row(
        Modifier.padding(start = Space.l + Space.s, end = Space.l, top = Space.l, bottom = Space.m),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        ShuinMark(Modifier.size(22.dp))
        Spacer(Modifier.width(Space.s + 2.dp))
        Text(
            stringResource(R.string.app_name), style = ShuinTheme.type.label.copy(fontWeight = FontWeight.Bold),
            color = colors.text, modifier = Modifier.semantics { heading() },
        )
    }
}

/** A shuin stamp reduced to its outline: a filled disc with an inner ring pressed into it. */
@Composable
internal fun ShuinMark(modifier: Modifier = Modifier) {
    val accent = ShuinTheme.colors.accent
    val paper = ShuinTheme.colors.sidebar
    Canvas(modifier) {
        val r = size.minDimension / 2
        drawCircle(accent, r)
        drawCircle(paper, r * 0.52f, style = Stroke(width = r * 0.14f))
    }
}

@Composable
private fun SyncLine(sync: SyncState, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val colors = ShuinTheme.colors
    val label = stringResource(R.string.action_sync_settings)
    val dot = when {
        sync.account == null -> colors.tertiaryText
        sync.problem != null -> colors.destructive
        else -> colors.positive
    }
    val name = sync.account?.username ?: stringResource(R.string.account_title)
    Row(
        modifier
            .heightIn(min = Size.sidebarRow + Space.s)
            .clickable(onClickLabel = label, onClick = onClick)
            .padding(start = Space.l + Space.s, end = Space.s, top = Space.m, bottom = Space.m),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.size(8.dp).clip(CircleShape).background(dot))
        Spacer(Modifier.width(Space.m))
        Text(
            stringResource(R.string.sync_status_line, name, sync.statusText()),
            style = ShuinTheme.type.count, color = colors.secondaryText, maxLines = 2, overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun SidebarItems(
    selection: SidebarItem,
    counts: SidebarCounts?,
    tags: List<TagRow>,
    onSelect: (SidebarItem) -> Unit,
    onToggleTag: (String) -> Unit,
    modifier: Modifier,
) {
    val lists = SidebarItem.smart.filter { it != SidebarItem.Trash }
    LazyColumn(modifier, contentPadding = PaddingValues(bottom = Space.m)) {
        items(lists, key = { it.toString() }) { item -> SmartRow(item, counts, selection, onSelect) }
        if (tags.isNotEmpty()) {
            item(key = "tags-header") {
                Text(
                    stringResource(R.string.sidebar_tags),
                    style = ShuinTheme.type.sectionLabel,
                    color = ShuinTheme.colors.tertiaryText,
                    modifier = Modifier.semantics { heading() }.padding(start = Space.m + Space.xs, top = Space.xl, bottom = Space.xs),
                )
            }
        }
        items(tags, key = { "tag:${it.path}" }) { row ->
            val item = SidebarItem.Tag(row.path, row.name)
            SidebarRow(
                title = row.name,
                leading = { TagGlyph() },
                count = row.count,
                selected = item == selection,
                depth = row.depth,
                expandable = row.hasChildren,
                expanded = row.expanded,
                onToggle = { onToggleTag(row.path) },
                onClick = { onSelect(item) },
            )
        }
        item(key = "trash") {
            Spacer(Modifier.height(Space.l))
            SmartRow(SidebarItem.Trash, counts, selection, onSelect)
        }
    }
}

@Composable
private fun SmartRow(item: SidebarItem, counts: SidebarCounts?, selection: SidebarItem, onSelect: (SidebarItem) -> Unit) {
    val icon = item.icon()
    SidebarRow(
        title = stringResource(item.title()),
        leading = {
            Icon(painterResource(icon), contentDescription = null, tint = ShuinTheme.colors.secondaryText, modifier = Modifier.size(Size.icon))
        },
        count = counts?.let { item.count(it) },
        selected = item == selection,
        onClick = { onSelect(item) },
    )
}

/** The only icon a tag needs is the character that makes it one. */
@Composable
private fun TagGlyph() {
    Text(
        "#", style = ShuinTheme.type.sidebarRow.copy(fontWeight = FontWeight.Bold), color = ShuinTheme.colors.accent,
        textAlign = TextAlign.Center, modifier = Modifier.width(Size.icon),
    )
}

@Composable
private fun SidebarRow(
    title: String,
    leading: @Composable () -> Unit,
    count: Int?,
    selected: Boolean,
    onClick: () -> Unit,
    depth: Int = 0,
    expandable: Boolean = false,
    expanded: Boolean = false,
    onToggle: () -> Unit = {},
) {
    val colors = ShuinTheme.colors
    Row(
        Modifier
            .fillMaxWidth()
            .height(Size.sidebarRow)
            .clip(RoundedCornerShape(Radius.row))
            .background(if (selected) colors.selection else colors.sidebar)
            .clickable(role = Role.Tab, onClick = onClick)
            .semantics { this.selected = selected }
            .padding(start = Space.m + Size.sidebarIndent * depth, end = Space.xs),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Start,
    ) {
        leading()
        Spacer(Modifier.width(Space.m))
        Text(
            title,
            style = if (selected) ShuinTheme.type.sidebarRow.copy(fontWeight = FontWeight.SemiBold) else ShuinTheme.type.sidebarRow,
            color = colors.text, maxLines = 1, overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (count != null && count > 0) {
            Text(count.toString(), style = ShuinTheme.type.count, color = colors.tertiaryText, modifier = Modifier.padding(horizontal = Space.s))
        }
        if (expandable) {
            val label = stringResource(if (expanded) R.string.sidebar_collapse else R.string.sidebar_expand, title)
            Box(
                Modifier.size(Size.touch).clip(RoundedCornerShape(Radius.row)).clickable(onClickLabel = label, onClick = onToggle),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    painterResource(R.drawable.ic_chevron_right), contentDescription = label, tint = colors.tertiaryText,
                    modifier = Modifier.size(20.dp).rotate(if (expanded) 90f else 0f),
                )
            }
        } else {
            Spacer(Modifier.width(Space.s))
        }
    }
}

internal fun SidebarItem.title(): Int = when (this) {
    SidebarItem.All -> R.string.sidebar_all
    SidebarItem.Untagged -> R.string.sidebar_untagged
    SidebarItem.Todo -> R.string.sidebar_todo
    SidebarItem.Today -> R.string.sidebar_today
    SidebarItem.Pinned -> R.string.sidebar_pinned
    SidebarItem.Trash -> R.string.sidebar_trash
    is SidebarItem.Tag -> R.string.sidebar_tags
}

internal fun SidebarItem.icon(): Int = when (this) {
    SidebarItem.All -> R.drawable.ic_notes
    SidebarItem.Untagged -> R.drawable.ic_label_off
    SidebarItem.Todo -> R.drawable.ic_check_box
    SidebarItem.Today -> R.drawable.ic_today
    SidebarItem.Pinned -> R.drawable.ic_push_pin
    SidebarItem.Trash -> R.drawable.ic_delete
    is SidebarItem.Tag -> R.drawable.ic_sell
}

private fun SidebarItem.count(c: SidebarCounts): Int? = when (this) {
    SidebarItem.All -> c.all
    SidebarItem.Untagged -> c.untagged
    SidebarItem.Todo -> c.todo
    SidebarItem.Today -> c.today
    SidebarItem.Pinned -> c.pinned
    SidebarItem.Trash -> c.trash
    is SidebarItem.Tag -> null
}
