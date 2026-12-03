package app.shuin.editor

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.util.TypedValue

// Sizes follow ShuinEditor/Theme.swift, in sp/dp instead of points; headings scale with the body size.
// [dark] is passed in because the app's theme setting can differ from the system's.
class EditorTheme(
    context: Context,
    val dark: Boolean = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
        Configuration.UI_MODE_NIGHT_YES,
    bodySp: Float = 18f,
    lineSpacingDp: Float = 4f,
) {
    private val dm = context.resources.displayMetrics

    fun dp(v: Float) = v * dm.density
    private fun sp(v: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, v, dm)
    private val scale = bodySp / 18f

    val body = sp(bodySp)
    val title = sp(31f * scale)
    val headings = floatArrayOf(26f, 22f, 19f, 17f, 17f, 17f).map { sp(it * scale) }
    val lineSpacing = dp(lineSpacingDp)
    val paragraphGap = dp(5f).toInt()
    fun headingSpaceBefore(level: Int) = dp(if (level <= 2) 22f else 14f).toInt()

    val listIndent = dp(24f)
    val listOffset = dp(30f)
    val quoteIndent = dp(20f)
    val checkboxSize = dp(17f)
    val bulletSize = dp(5f)
    val capsulePad = dp(7f)
    val codeIndent = dp(16f).toInt()
    // A space beside a tag fits both capsule overhangs plus a small gap.
    val tagGapScale = (2 * capsulePad + dp(4f)) / android.graphics.Paint().apply { textSize = body }.measureText(" ")

    // The app's paper palette (ADR-006): shuin red marks tags, the caret and selection; markers stay neutral.
    val background = if (dark) 0xFF1A1917.toInt() else 0xFFFAF8F4.toInt()
    val text = if (dark) 0xFFECE8E1.toInt() else 0xFF1D1B18.toInt()
    val secondary = if (dark) 0xFFA39D93.toInt() else 0xFF6F6A62.toInt()
    val dim = if (dark) 0xFF6D685F.toInt() else 0xFFA39E94.toInt()
    val accent = if (dark) 0xFFE0705A.toInt() else 0xFFB4412C.toInt()
    val marker = secondary
    val tag = accent
    val tagHash = alpha(accent, 0.6f)
    val link = if (dark) 0xFFD9A58F.toInt() else 0xFF8E3A26.toInt()
    val selection = alpha(accent, 0.24f)
    val capsuleFill = alpha(accent, if (dark) 0.18f else 0.10f)
    val codeBlockFill = alpha(text, 0.06f)
    val inlineCodeFill = alpha(text, 0.09f)
    // Amber rather than yellow: yellow over a dark page turns olive.
    val highlightFill = if (dark) 0x4DFFBD2E else 0x80FFD633.toInt()

    private fun alpha(c: Int, a: Float) = Color.argb((a * 255).toInt(), Color.red(c), Color.green(c), Color.blue(c))
}
