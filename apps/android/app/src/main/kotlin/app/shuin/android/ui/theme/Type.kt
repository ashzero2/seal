package app.shuin.android.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp
import app.shuin.android.R

val SourceSans = FontFamily(
    Font(R.font.source_sans_regular, FontWeight.Normal),
    Font(R.font.source_sans_italic, FontWeight.Normal, FontStyle.Italic),
    Font(R.font.source_sans_semibold, FontWeight.SemiBold),
    Font(R.font.source_sans_semibold_italic, FontWeight.SemiBold, FontStyle.Italic),
    Font(R.font.source_sans_bold, FontWeight.Bold),
    Font(R.font.source_sans_bold_italic, FontWeight.Bold, FontStyle.Italic),
)

/** One family, hierarchy by weight and tone; Source Sans sets about 1sp smaller than Roboto, hence the sizes. */
@Immutable
data class ShuinType(
    val screenTitle: TextStyle,
    val sectionLabel: TextStyle,
    val sidebarRow: TextStyle,
    val count: TextStyle,
    val noteTitle: TextStyle,
    val notePreview: TextStyle,
    val noteDate: TextStyle,
    val body: TextStyle,
    val label: TextStyle,
    val emptyTitle: TextStyle,
    val emptyDetail: TextStyle,
)

private fun style(size: Int, line: Int, weight: FontWeight = FontWeight.Normal, tracking: Double = 0.0) =
    TextStyle(fontFamily = SourceSans, fontSize = size.sp, lineHeight = line.sp, fontWeight = weight, letterSpacing = tracking.em)

internal val DefaultShuinType = ShuinType(
    screenTitle = style(26, 32, FontWeight.Bold, -0.01),
    sectionLabel = style(13, 18, FontWeight.SemiBold, 0.02),
    sidebarRow = style(17, 22),
    count = style(14, 18),
    noteTitle = style(17, 22, FontWeight.SemiBold),
    notePreview = style(15, 20),
    noteDate = style(13, 18),
    body = style(17, 24),
    label = style(16, 20, FontWeight.SemiBold),
    emptyTitle = style(18, 24, FontWeight.SemiBold),
    emptyDetail = style(15, 21),
)

internal val LocalShuinType = staticCompositionLocalOf { DefaultShuinType }

internal fun materialTypography(type: ShuinType): Typography {
    val base = Typography()
    fun TextStyle.sans() = copy(fontFamily = SourceSans)
    return Typography(
        displayLarge = base.displayLarge.sans(), displayMedium = base.displayMedium.sans(), displaySmall = base.displaySmall.sans(),
        headlineLarge = base.headlineLarge.sans(), headlineMedium = base.headlineMedium.sans(),
        headlineSmall = type.emptyTitle.copy(fontSize = 22.sp, lineHeight = 28.sp),
        titleLarge = type.screenTitle, titleMedium = type.label, titleSmall = type.sectionLabel,
        bodyLarge = type.body, bodyMedium = type.notePreview, bodySmall = type.noteDate,
        labelLarge = type.label.copy(fontSize = 15.sp), labelMedium = type.sectionLabel, labelSmall = base.labelSmall.sans(),
    )
}
