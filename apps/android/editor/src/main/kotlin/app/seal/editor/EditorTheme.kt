package app.seal.editor

import android.content.Context
import android.content.res.Configuration
import android.graphics.Color
import android.util.TypedValue

// Sizes follow SealEditor/Theme.swift, in sp/dp instead of points.
class EditorTheme(context: Context) {
    private val dm = context.resources.displayMetrics
    val dark = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
        Configuration.UI_MODE_NIGHT_YES

    fun dp(v: Float) = v * dm.density
    private fun sp(v: Float) = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, v, dm)

    val body = sp(17f)
    val title = sp(31f)
    val headings = floatArrayOf(26f, 22f, 19f, 17f, 17f, 17f).map { sp(it) }
    val lineSpacing = dp(4f)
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

    val background = if (dark) 0xFF1E1E1E.toInt() else Color.WHITE
    val text = if (dark) 0xFFE6E6E6.toInt() else 0xFF1D1D1F.toInt()
    val secondary = alpha(text, 0.55f)
    val dim = alpha(text, 0.28f)
    val accent = if (dark) 0xFF0A84FF.toInt() else 0xFF007AFF.toInt()
    val link = accent
    val selection = alpha(accent, 0.30f)
    val capsuleFill = alpha(text, if (dark) 0.17f else 0.10f)
    val codeBlockFill = alpha(text, 0.06f)
    val inlineCodeFill = alpha(text, 0.09f)
    // Amber rather than yellow: yellow over a dark page turns olive.
    val highlightFill = if (dark) 0x4DFFBD2E else 0x80FFD633.toInt()

    private fun alpha(c: Int, a: Float) = Color.argb((a * 255).toInt(), Color.red(c), Color.green(c), Color.blue(c))
}
