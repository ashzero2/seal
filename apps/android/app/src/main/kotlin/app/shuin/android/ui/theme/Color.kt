package app.shuin.android.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/** Warm paper neutrals; [accent] (shuin red) is only for tags, the caret and the new-note button (ADR-006). */
@Immutable
data class ShuinColors(
    val sidebar: Color,
    val list: Color,
    val editor: Color,
    val divider: Color,
    val text: Color,
    val secondaryText: Color,
    val tertiaryText: Color,
    val accent: Color,
    val onAccent: Color,
    /** Neutral on purpose: accent is reserved for meaning, never for "where am I". */
    val selection: Color,
    val controlFill: Color,
    val destructive: Color,
    val positive: Color,
    val isDark: Boolean,
)

internal val LightShuinColors = ShuinColors(
    sidebar = Color(0xFFF2EFE9),
    list = Color(0xFFFAF8F4),
    editor = Color(0xFFFAF8F4),
    divider = Color(0xFFE7E2D9),
    text = Color(0xFF1D1B18),
    secondaryText = Color(0xFF6F6A62),
    tertiaryText = Color(0xFFA39E94),
    accent = Color(0xFFB4412C),
    onAccent = Color(0xFFFFFFFF),
    selection = Color(0xFFEBE5DA),
    controlFill = Color(0xFFF0ECE4),
    destructive = Color(0xFFB4412C),
    positive = Color(0xFF5E8F59),
    isDark = false,
)

internal val DarkShuinColors = ShuinColors(
    sidebar = Color(0xFF141311),
    list = Color(0xFF1A1917),
    editor = Color(0xFF1A1917),
    divider = Color(0xFF2B2925),
    text = Color(0xFFECE8E1),
    secondaryText = Color(0xFFA39D93),
    tertiaryText = Color(0xFF6D685F),
    accent = Color(0xFFE0705A),
    onAccent = Color(0xFF1A1917),
    selection = Color(0xFF2C2925),
    controlFill = Color(0xFF24221F),
    destructive = Color(0xFFE0705A),
    positive = Color(0xFF7DB177),
    isDark = true,
)

internal val LocalShuinColors = staticCompositionLocalOf { LightShuinColors }
