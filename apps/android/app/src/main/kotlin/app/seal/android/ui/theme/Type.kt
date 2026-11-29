package app.seal.android.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/** The Mac type scale, a size up for touch and reading distance. */
@Immutable
data class SealType(
    val screenTitle: TextStyle,
    val sectionLabel: TextStyle,
    val sidebarRow: TextStyle,
    val count: TextStyle,
    val noteTitle: TextStyle,
    val notePreview: TextStyle,
    val noteDate: TextStyle,
    val body: TextStyle,
    val emptyTitle: TextStyle,
    val emptyDetail: TextStyle,
)

internal val DefaultSealType = SealType(
    screenTitle = TextStyle(fontSize = 22.sp, lineHeight = 28.sp, fontWeight = FontWeight.Bold),
    sectionLabel = TextStyle(fontSize = 13.sp, lineHeight = 18.sp, fontWeight = FontWeight.SemiBold),
    sidebarRow = TextStyle(fontSize = 16.sp, lineHeight = 22.sp),
    count = TextStyle(fontSize = 13.sp, lineHeight = 18.sp),
    noteTitle = TextStyle(fontSize = 16.sp, lineHeight = 22.sp, fontWeight = FontWeight.SemiBold),
    notePreview = TextStyle(fontSize = 14.sp, lineHeight = 20.sp),
    noteDate = TextStyle(fontSize = 12.sp, lineHeight = 16.sp),
    body = TextStyle(fontSize = 16.sp, lineHeight = 22.sp),
    emptyTitle = TextStyle(fontSize = 15.sp, lineHeight = 20.sp, fontWeight = FontWeight.SemiBold),
    emptyDetail = TextStyle(fontSize = 13.sp, lineHeight = 18.sp),
)

internal val LocalSealType = staticCompositionLocalOf { DefaultSealType }

internal fun materialTypography(type: SealType) = Typography(
    titleLarge = type.screenTitle,
    bodyLarge = type.body,
    bodyMedium = type.notePreview,
    labelLarge = type.sectionLabel,
)
