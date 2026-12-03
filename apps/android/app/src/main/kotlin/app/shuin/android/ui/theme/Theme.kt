package app.shuin.android.ui.theme

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.ReadOnlyComposable

object ShuinTheme {
    val colors: ShuinColors
        @Composable @ReadOnlyComposable get() = LocalShuinColors.current
    val type: ShuinType
        @Composable @ReadOnlyComposable get() = LocalShuinType.current
}

@Composable
fun ShuinTheme(dark: Boolean = isSystemInDarkTheme(), content: @Composable () -> Unit) {
    val colors = if (dark) DarkShuinColors else LightShuinColors
    CompositionLocalProvider(LocalShuinColors provides colors, LocalShuinType provides DefaultShuinType) {
        MaterialTheme(
            colorScheme = materialColors(colors),
            typography = materialTypography(DefaultShuinType),
            content = content,
        )
    }
}

// Material components draw from these, so menus, dialogs and snackbars wear Shuin's palette too.
private fun materialColors(c: ShuinColors): ColorScheme {
    val base = if (c.isDark) darkColorScheme() else lightColorScheme()
    return base.copy(
        primary = c.accent,
        onPrimary = c.onAccent,
        primaryContainer = c.accent,
        onPrimaryContainer = c.onAccent,
        secondary = c.secondaryText,
        onSecondary = c.editor,
        secondaryContainer = c.selection,
        onSecondaryContainer = c.text,
        background = c.list,
        onBackground = c.text,
        surface = c.list,
        onSurface = c.text,
        onSurfaceVariant = c.secondaryText,
        surfaceContainerLowest = c.editor,
        surfaceContainerLow = c.list,
        surfaceContainer = c.sidebar,
        surfaceContainerHigh = c.editor,
        surfaceContainerHighest = c.sidebar,
        inverseSurface = c.text,
        inverseOnSurface = c.editor,
        inversePrimary = c.accent,
        outline = c.divider,
        outlineVariant = c.divider,
        error = c.destructive,
        surfaceTint = c.list,
    )
}
