package app.shuin.android.ui.settings

import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.SliderState
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import app.shuin.android.R
import app.shuin.android.data.settings.LineSpacing
import app.shuin.android.data.settings.NoteFont
import app.shuin.android.data.settings.Settings
import app.shuin.android.data.settings.ThemeMode
import app.shuin.android.data.settings.TrashRetention
import app.shuin.android.ui.account.statusText
import app.shuin.android.ui.theme.ShuinTheme
import app.shuin.android.ui.theme.Size
import app.shuin.android.ui.theme.Space
import java.time.LocalDate
import kotlin.math.roundToInt

private enum class Choice { THEME, FONT, SPACING, TRASH }

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SettingsRoute(viewModel: SettingsViewModel, onClose: () -> Unit, onOpenAccount: () -> Unit) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val colors = ShuinTheme.colors
    val context = LocalContext.current
    var choice by remember { mutableStateOf<Choice?>(null) }
    val exportTo = rememberLauncherForActivityResult(ActivityResultContracts.CreateDocument("application/zip")) { uri ->
        if (uri != null) viewModel.export { context.contentResolver.openOutputStream(uri) }
    }
    val exportName = stringResource(R.string.export_file_name, LocalDate.now().toString())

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
                title = { Text(stringResource(R.string.settings_title), style = ShuinTheme.type.screenTitle) },
            )
        },
    ) { padding ->
        Column(
            Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState()).navigationBarsPadding(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Column(Modifier.widthIn(max = 560.dp).fillMaxWidth().padding(bottom = Space.xl)) {
                val s = state.settings
                Section(R.string.settings_appearance)
                ValueRow(R.string.settings_theme, stringResource(s.theme.label())) { choice = Choice.THEME }

                Section(R.string.settings_editor)
                ValueRow(R.string.settings_font, stringResource(s.font.label())) { choice = Choice.FONT }
                TextSizeRow(s.textSizeSp, viewModel::setTextSize)
                ValueRow(R.string.settings_line_spacing, stringResource(s.lineSpacing.label())) { choice = Choice.SPACING }
                SwitchRow(R.string.settings_spelling, null, s.checksSpelling, viewModel::setChecksSpelling)
                if (s != s.copy(font = Settings().font, textSizeSp = Settings().textSizeSp,
                        lineSpacing = Settings().lineSpacing, checksSpelling = Settings().checksSpelling)
                ) {
                    ActionRow(R.string.settings_restore_defaults, onClick = viewModel::restoreEditorDefaults)
                }

                Section(R.string.account_title)
                val account = state.sync.account
                ValueRow(
                    R.string.settings_account,
                    account?.let { stringResource(R.string.settings_account_value, it.username, it.server) }
                        ?: stringResource(R.string.settings_not_signed_in),
                    onClick = onOpenAccount,
                )
                if (account != null) {
                    SwitchRow(
                        R.string.settings_pause_sync, stringResource(R.string.settings_pause_sync_detail),
                        s.syncPaused, viewModel::setSyncPaused,
                    )
                    ActionRow(
                        R.string.action_sync_now, detail = state.sync.statusText(),
                        enabled = !s.syncPaused && !state.sync.syncing, onClick = viewModel::syncNow,
                    )
                }

                Section(R.string.settings_data)
                ValueRow(
                    R.string.settings_empty_trash, stringResource(s.trashRetention.label()),
                    detail = stringResource(R.string.settings_empty_trash_detail),
                ) { choice = Choice.TRASH }
                ActionRow(
                    R.string.settings_export, detail = state.export?.let { exportText(it) }
                        ?: stringResource(R.string.settings_export_detail),
                    enabled = state.export != ExportStatus.Running,
                ) { exportTo.launch(exportName) }

                Section(R.string.settings_about)
                ValueRow(R.string.settings_version, appVersion(), onClick = null)
            }
        }
    }

    when (choice) {
        Choice.THEME -> ChoiceDialog(R.string.settings_theme, ThemeMode.entries, state.settings.theme, { it.label() }) {
            viewModel.setTheme(it); choice = null
        }
        Choice.FONT -> ChoiceDialog(R.string.settings_font, NoteFont.entries, state.settings.font, { it.label() }) {
            viewModel.setFont(it); choice = null
        }
        Choice.SPACING -> ChoiceDialog(R.string.settings_line_spacing, LineSpacing.entries, state.settings.lineSpacing, { it.label() }) {
            viewModel.setLineSpacing(it); choice = null
        }
        Choice.TRASH -> ChoiceDialog(R.string.settings_empty_trash, TrashRetention.entries, state.settings.trashRetention, { it.label() }) {
            viewModel.setTrashRetention(it); choice = null
        }
        null -> {}
    }
}

@Composable
private fun Section(title: Int) {
    Text(
        stringResource(title).uppercase(),
        style = ShuinTheme.type.sectionLabel, color = ShuinTheme.colors.secondaryText,
        modifier = Modifier.padding(start = Space.l + Space.s, end = Space.l, top = Space.xl, bottom = Space.xs)
            .semantics { heading() },
    )
}

@Composable
private fun RowText(title: Int, detail: String?, modifier: Modifier = Modifier, enabled: Boolean = true) {
    val colors = ShuinTheme.colors
    Column(modifier, verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(stringResource(title), style = ShuinTheme.type.sidebarRow, color = if (enabled) colors.text else colors.tertiaryText)
        if (detail != null) Text(detail, style = ShuinTheme.type.notePreview, color = colors.secondaryText)
    }
}

private val rowPadding = Modifier.padding(horizontal = Space.l + Space.s, vertical = Space.m)

@Composable
private fun ValueRow(title: Int, value: String, detail: String? = null, onClick: (() -> Unit)?) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = Size.touch + Space.s)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .then(rowPadding),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowText(title, detail, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(Space.m))
        Text(value, style = ShuinTheme.type.notePreview, color = ShuinTheme.colors.secondaryText)
    }
}

@Composable
private fun ActionRow(title: Int, detail: String? = null, enabled: Boolean = true, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().heightIn(min = Size.touch + Space.s)
            .clickable(enabled = enabled, onClick = onClick).then(rowPadding),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowText(title, detail, enabled = enabled)
    }
}

@Composable
private fun SwitchRow(title: Int, detail: String?, checked: Boolean, onChange: (Boolean) -> Unit) {
    val colors = ShuinTheme.colors
    Row(
        Modifier.fillMaxWidth().heightIn(min = Size.touch + Space.s)
            .toggleable(checked, role = Role.Switch, onValueChange = onChange).then(rowPadding),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        RowText(title, detail, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(Space.m))
        Switch(
            checked = checked, onCheckedChange = null,
            colors = SwitchDefaults.colors(checkedTrackColor = colors.accent, checkedThumbColor = colors.onAccent),
        )
    }
}

@Composable
@OptIn(ExperimentalMaterial3Api::class)
private fun TextSizeRow(sp: Int, onChange: (Int) -> Unit) {
    val colors = ShuinTheme.colors
    Column(Modifier.fillMaxWidth().then(rowPadding)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            RowText(R.string.settings_text_size, null, modifier = Modifier.weight(1f))
            Text(stringResource(R.string.settings_text_size_value, sp), style = ShuinTheme.type.notePreview, color = colors.secondaryText)
        }
        val slider = remember {
            SliderState(
                sp.toFloat(),
                Settings.TEXT_SIZES.last - Settings.TEXT_SIZES.first - 1,
                Settings.TEXT_SIZES.first.toFloat()..Settings.TEXT_SIZES.last.toFloat(),
            )
        }
        // Restore Defaults changes the size from outside the slider.
        LaunchedEffect(sp) { if (slider.value.roundToInt() != sp) slider.value = sp.toFloat() }
        Slider(
            state = slider,
            onValueChange = {
                slider.value = it
                onChange(it.roundToInt())
            },
            colors = SliderDefaults.colors(
                thumbColor = colors.accent, activeTrackColor = colors.accent, inactiveTrackColor = colors.controlFill,
                activeTickColor = colors.onAccent, inactiveTickColor = colors.tertiaryText,
            ),
        )
    }
}

@Composable
private fun <T> ChoiceDialog(title: Int, options: List<T>, selected: T, label: (T) -> Int, onPick: (T) -> Unit) {
    val colors = ShuinTheme.colors
    AlertDialog(
        onDismissRequest = { onPick(selected) },
        containerColor = colors.editor,
        title = { Text(stringResource(title)) },
        text = {
            Column {
                options.forEach { option ->
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = Size.touch)
                            .selectable(option == selected, role = Role.RadioButton) { onPick(option) },
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        RadioButton(
                            selected = option == selected, onClick = null,
                            colors = RadioButtonDefaults.colors(selectedColor = colors.accent),
                        )
                        Spacer(Modifier.width(Space.m))
                        Text(stringResource(label(option)), style = ShuinTheme.type.sidebarRow, color = colors.text)
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = { onPick(selected) }) { Text(stringResource(R.string.cancel)) } },
    )
}

@Composable
private fun exportText(status: ExportStatus): String = when (status) {
    ExportStatus.Running -> stringResource(R.string.settings_export_running)
    is ExportStatus.Done -> pluralStringResource(R.plurals.settings_export_done, status.count, status.count)
    ExportStatus.Failed -> stringResource(R.string.settings_export_failed)
}

@Composable
private fun appVersion(): String {
    val context = LocalContext.current
    return remember { context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty() }
}

private fun ThemeMode.label() = when (this) {
    ThemeMode.SYSTEM -> R.string.settings_theme_system
    ThemeMode.LIGHT -> R.string.settings_theme_light
    ThemeMode.DARK -> R.string.settings_theme_dark
}

private fun NoteFont.label() = when (this) {
    NoteFont.SOURCE_SANS -> R.string.settings_font_sans
    NoteFont.SERIF -> R.string.settings_font_serif
    NoteFont.MONO -> R.string.settings_font_mono
}

private fun LineSpacing.label() = when (this) {
    LineSpacing.TIGHT -> R.string.settings_spacing_tight
    LineSpacing.NORMAL -> R.string.settings_spacing_normal
    LineSpacing.RELAXED -> R.string.settings_spacing_relaxed
}

private fun TrashRetention.label() = when (this) {
    TrashRetention.NEVER -> R.string.settings_trash_never
    TrashRetention.THIRTY_DAYS -> R.string.settings_trash_30
}
