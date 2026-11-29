package app.seal.android.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color

/** The Mac app's palette: each surface a step deeper from editor to list to sidebar. */
@Immutable
data class SealColors(
    val sidebar: Color,
    val list: Color,
    val editor: Color,
    val divider: Color,
    val text: Color,
    val secondaryText: Color,
    val tertiaryText: Color,
    val accent: Color,
    val onAccent: Color,
    /** Neutral on purpose: accent is reserved for things you can act on, never for "where am I". */
    val selection: Color,
    val controlFill: Color,
    val destructive: Color,
    val isDark: Boolean,
)

internal val LightSealColors = SealColors(
    sidebar = Color(0xFFEEEEEF),
    list = Color(0xFFF7F7F7),
    editor = Color(0xFFFFFFFF),
    divider = Color(0xFFDEDEE0),
    text = Color(0xFF1D1D1F),
    secondaryText = Color(0x8C1D1D1F),
    tertiaryText = Color(0x471D1D1F),
    accent = Color(0xFF007AFF),
    onAccent = Color(0xFFFFFFFF),
    selection = Color(0x171D1D1F),
    controlFill = Color(0x0F1D1D1F),
    destructive = Color(0xFFD70015),
    isDark = false,
)

internal val DarkSealColors = SealColors(
    sidebar = Color(0xFF2A2A2C),
    list = Color(0xFF242425),
    editor = Color(0xFF1E1E1E),
    divider = Color(0xFF141415),
    text = Color(0xFFE6E6E6),
    secondaryText = Color(0x8CE6E6E6),
    tertiaryText = Color(0x47E6E6E6),
    accent = Color(0xFF0A84FF),
    onAccent = Color(0xFFFFFFFF),
    selection = Color(0x1FE6E6E6),
    controlFill = Color(0x14E6E6E6),
    destructive = Color(0xFFFF6961),
    isDark = true,
)

internal val LocalSealColors = staticCompositionLocalOf { LightSealColors }
