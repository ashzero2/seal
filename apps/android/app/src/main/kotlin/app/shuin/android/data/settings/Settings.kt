package app.shuin.android.data.settings

import android.content.Context
import androidx.core.content.edit
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

enum class ThemeMode { SYSTEM, LIGHT, DARK }

enum class NoteFont { SOURCE_SANS, SERIF, MONO }

enum class LineSpacing(val dp: Float) { TIGHT(2f), NORMAL(4f), RELAXED(8f) }

enum class TrashRetention(val days: Int?) { NEVER(null), THIRTY_DAYS(30) }

/** The same settings as the Mac app, minus line width (a phone is the column). */
data class Settings(
    val theme: ThemeMode = ThemeMode.SYSTEM,
    val font: NoteFont = NoteFont.SOURCE_SANS,
    val textSizeSp: Int = DEFAULT_TEXT_SIZE,
    val lineSpacing: LineSpacing = LineSpacing.NORMAL,
    val checksSpelling: Boolean = true,
    val syncPaused: Boolean = false,
    val trashRetention: TrashRetention = TrashRetention.NEVER,
) {
    companion object {
        const val DEFAULT_TEXT_SIZE = 18
        val TEXT_SIZES = 14..24
    }
}

interface SettingsStore {
    val settings: StateFlow<Settings>

    fun update(change: (Settings) -> Settings)
}

/** Backed by SharedPreferences; reads happen once, at construction. */
class PreferencesSettingsStore(context: Context) : SettingsStore {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)
    private val mutable = MutableStateFlow(load())
    override val settings: StateFlow<Settings> = mutable.asStateFlow()

    override fun update(change: (Settings) -> Settings) {
        mutable.update(change)
        save(mutable.value)
    }

    private fun load(): Settings {
        val d = Settings()
        return Settings(
            theme = enumOr(prefs.getString(THEME, null), d.theme),
            font = enumOr(prefs.getString(FONT, null), d.font),
            textSizeSp = prefs.getInt(TEXT_SIZE, d.textSizeSp).coerceIn(Settings.TEXT_SIZES),
            lineSpacing = enumOr(prefs.getString(LINE_SPACING, null), d.lineSpacing),
            checksSpelling = prefs.getBoolean(SPELLING, d.checksSpelling),
            syncPaused = prefs.getBoolean(SYNC_PAUSED, d.syncPaused),
            trashRetention = enumOr(prefs.getString(TRASH, null), d.trashRetention),
        )
    }

    private fun save(s: Settings) = prefs.edit {
        putString(THEME, s.theme.name)
        putString(FONT, s.font.name)
        putInt(TEXT_SIZE, s.textSizeSp)
        putString(LINE_SPACING, s.lineSpacing.name)
        putBoolean(SPELLING, s.checksSpelling)
        putBoolean(SYNC_PAUSED, s.syncPaused)
        putString(TRASH, s.trashRetention.name)
    }

    private inline fun <reified E : Enum<E>> enumOr(name: String?, fallback: E): E =
        enumValues<E>().firstOrNull { it.name == name } ?: fallback

    private companion object {
        const val THEME = "theme"
        const val FONT = "font"
        const val TEXT_SIZE = "textSize"
        const val LINE_SPACING = "lineSpacing"
        const val SPELLING = "checksSpelling"
        const val SYNC_PAUSED = "syncPaused"
        const val TRASH = "trashRetention"
    }
}
