package app.shuin.editor

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Typeface
import android.text.Layout
import android.text.Spanned
import android.text.TextPaint
import android.text.style.CharacterStyle
import android.text.style.LeadingMarginSpan
import android.text.style.LineBackgroundSpan
import android.text.style.LineHeightSpan
import android.text.style.MetricAffectingSpan
import android.text.style.ReplacementSpan
import android.text.style.UpdateAppearance
import android.text.style.UpdateLayout
import kotlin.math.max
import kotlin.math.roundToInt

// Our own non-Parcelable spans: copy/paste can't carry them out, and restyling removes only these.
// Data classes so a restyle can diff wanted against present spans and touch only the difference.
internal interface ShuinSpan

internal data class PrefixSpan(val id: Int = 0) : ShuinSpan

internal data class DecorSpan(val kind: Int) : ShuinSpan, UpdateAppearance {
    companion object {
        const val TAG = 0
        const val CODE = 1
        const val MARK = 2
    }
}

// Keeps a tag on one line; nested paths would otherwise break after a "/". Android 15+, and the
// platform span is final, so this marker stands for it and the editor swaps in the real one.
internal data class NoBreakSpan(val id: Int = 0)

internal data class FgSpan(val color: Int) : CharacterStyle(), UpdateAppearance, ShuinSpan {
    override fun updateDrawState(tp: TextPaint) { tp.color = color }
}

internal data class LinkSpan(val color: Int) : CharacterStyle(), UpdateAppearance, ShuinSpan {
    override fun updateDrawState(tp: TextPaint) {
        tp.color = color
        tp.isUnderlineText = true
    }
}

internal data class StrikeSpan(val id: Int = 0) : CharacterStyle(), UpdateAppearance, ShuinSpan {
    override fun updateDrawState(tp: TextPaint) { tp.isStrikeThruText = true }
}

internal data class SizeSpan(val px: Float) : MetricAffectingSpan(), ShuinSpan {
    override fun updateMeasureState(tp: TextPaint) { tp.textSize = px }
    override fun updateDrawState(tp: TextPaint) { tp.textSize = px }
}

internal data class EmphasisSpan(val bold: Boolean, val italic: Boolean) : MetricAffectingSpan(), ShuinSpan {
    private fun apply(tp: TextPaint) {
        val base = tp.typeface ?: Typeface.DEFAULT
        tp.typeface = Typeface.create(base, if (bold) 700 else base.validWeight(), italic || base.isItalic)
    }
    override fun updateMeasureState(tp: TextPaint) = apply(tp)
    override fun updateDrawState(tp: TextPaint) = apply(tp)
}

// Typeface.create rejects weights outside 1..1000, and some typefaces report 0.
private fun Typeface.validWeight(): Int = weight.takeIf { it in 1..1000 } ?: 400

internal data class MonoSpan(val px: Float) : MetricAffectingSpan(), ShuinSpan {
    private fun apply(tp: TextPaint) {
        tp.typeface = Typeface.create(Typeface.MONOSPACE, tp.typeface?.validWeight() ?: 400, false)
        tp.textSize = px
    }
    override fun updateMeasureState(tp: TextPaint) = apply(tp)
    override fun updateDrawState(tp: TextPaint) = apply(tp)
}

// Squashed to zero width rather than replaced: the line breaker treats every ReplacementSpan as an
// inline object it may break around, which split tags and words. The Mac does the same with kerning.
internal data class HiddenSpan(val id: Int = 0) : MetricAffectingSpan(), ShuinSpan {
    override fun updateMeasureState(tp: TextPaint) { tp.textScaleX = 0f }
    override fun updateDrawState(tp: TextPaint) {
        tp.textScaleX = 0f
        tp.color = 0
    }
}

// Widens the space beside a tag so its capsule, drawn past the text, doesn't touch the next word.
// Scale, not letter spacing: the line breaker and the renderer disagree on spacing applied to whitespace.
internal data class GapSpan(val scaleX: Float) : MetricAffectingSpan(), ShuinSpan {
    override fun updateMeasureState(tp: TextPaint) { tp.textScaleX = scaleX }
    override fun updateDrawState(tp: TextPaint) { tp.textScaleX = scaleX }
}

internal data class OrderedMarkerSpan(val width: Float, val color: Int) : ReplacementSpan(), ShuinSpan {
    override fun getSize(paint: Paint, text: CharSequence?, start: Int, end: Int, fm: Paint.FontMetricsInt?): Int {
        val label = text!!.subSequence(start, end).toString().trimEnd()
        return max(width, paint.measureText(label) + paint.textSize * 0.4f).roundToInt()
    }

    override fun draw(c: Canvas, t: CharSequence?, s: Int, e: Int, x: Float, top: Int, y: Int, b: Int, p: Paint) {
        val oldColor = p.color
        val oldFace = p.typeface
        p.color = color
        p.typeface = Typeface.create(oldFace ?: Typeface.DEFAULT, 700, false)
        c.drawText(t!!.subSequence(s, e).toString().trimEnd(), x, y.toFloat(), p)
        p.color = oldColor
        p.typeface = oldFace
    }
}

internal data class IndentSpan(val first: Int, val rest: Int) : LeadingMarginSpan, UpdateLayout, ShuinSpan {
    override fun getLeadingMargin(first: Boolean) = if (first) this.first else rest
    override fun drawLeadingMargin(
        c: Canvas, p: Paint, x: Int, dir: Int, top: Int, baseline: Int, bottom: Int,
        text: CharSequence, start: Int, end: Int, first: Boolean, layout: Layout?,
    ) {}
}

// Bullet shapes cycle with depth like the Mac (dot, ring, diamond); kinds 3/4 are open/checked boxes.
internal data class ListGlyphSpan(
    val margin: Int, val glyphLeft: Float, val kind: Int, val size: Float, val color: Int, val accent: Int, val tick: Int,
) : LeadingMarginSpan, UpdateLayout, ShuinSpan {
    override fun getLeadingMargin(first: Boolean) = margin

    override fun drawLeadingMargin(
        c: Canvas, p: Paint, x: Int, dir: Int, top: Int, baseline: Int, bottom: Int,
        text: CharSequence, start: Int, end: Int, first: Boolean, layout: Layout?,
    ) {
        if (!first) return
        val oldColor = p.color
        val oldStyle = p.style
        val oldStroke = p.strokeWidth
        val cy = baseline - p.textSize * 0.33f
        val left = x + glyphLeft
        when (kind) {
            0, 1 -> {
                p.color = color
                p.style = if (kind == 0) Paint.Style.FILL else Paint.Style.STROKE
                p.strokeWidth = size * 0.28f
                c.drawCircle(left + size, cy, size / 2, p)
            }
            2 -> {
                p.color = color
                p.style = Paint.Style.FILL
                val r = size * 0.6f
                val path = Path()
                path.moveTo(left + size, cy - r); path.lineTo(left + size + r, cy)
                path.lineTo(left + size, cy + r); path.lineTo(left + size - r, cy); path.close()
                c.drawPath(path, p)
            }
            else -> {
                val box = RectF(left, cy - size / 2, left + size, cy + size / 2)
                val radius = size * 0.25f
                if (kind == 4) {
                    p.color = accent
                    p.style = Paint.Style.FILL
                    c.drawRoundRect(box, radius, radius, p)
                    p.color = tick
                    p.style = Paint.Style.STROKE
                    p.strokeWidth = size * 0.12f
                    p.strokeCap = Paint.Cap.ROUND
                    val path = Path()
                    path.moveTo(box.left + size * 0.25f, cy)
                    path.lineTo(box.left + size * 0.43f, cy + size * 0.18f)
                    path.lineTo(box.left + size * 0.76f, cy - size * 0.2f)
                    c.drawPath(path, p)
                    p.strokeCap = Paint.Cap.BUTT
                } else {
                    p.color = color
                    p.style = Paint.Style.STROKE
                    p.strokeWidth = size * 0.09f
                    c.drawRoundRect(box, radius, radius, p)
                }
            }
        }
        p.color = oldColor
        p.style = oldStyle
        p.strokeWidth = oldStroke
    }
}

internal data class QuoteBarSpan(val depth: Int, val indent: Float, val bar: Float, val color: Int) :
    LeadingMarginSpan, UpdateLayout, ShuinSpan {
    override fun getLeadingMargin(first: Boolean) = (depth * indent).roundToInt()

    override fun drawLeadingMargin(
        c: Canvas, p: Paint, x: Int, dir: Int, top: Int, baseline: Int, bottom: Int,
        text: CharSequence, start: Int, end: Int, first: Boolean, layout: Layout?,
    ) {
        val old = p.color
        val oldStyle = p.style
        p.color = color
        p.style = Paint.Style.FILL
        for (d in 0 until depth) {
            val left = x + d * indent + bar
            c.drawRect(left, top.toFloat(), left + bar, bottom.toFloat(), p)
        }
        p.color = old
        p.style = oldStyle
    }
}

internal data class SpacingSpan(val before: Int, val after: Int) : LineHeightSpan, UpdateLayout, ShuinSpan {
    override fun chooseHeight(text: CharSequence, start: Int, end: Int, v: Int, lh: Int, fm: Paint.FontMetricsInt) {
        val s = text as Spanned
        if (before > 0 && start == s.getSpanStart(this)) {
            fm.ascent -= before
            fm.top -= before
        }
        if (after > 0 && end == s.getSpanEnd(this)) {
            fm.descent += after
            fm.bottom += after
        }
    }
}

internal data class FixedHeightSpan(val height: Int) : LineHeightSpan, UpdateLayout, ShuinSpan {
    override fun chooseHeight(text: CharSequence, start: Int, end: Int, v: Int, lh: Int, fm: Paint.FontMetricsInt) {
        fm.ascent = -height / 2
        fm.top = fm.ascent
        fm.descent = height - height / 2
        fm.bottom = fm.descent
    }
}

internal data class CodeBlockSpan(val position: CodePosition, val color: Int, val radius: Float) :
    LineBackgroundSpan, ShuinSpan {
    override fun drawBackground(
        c: Canvas, p: Paint, left: Int, right: Int, top: Int, baseline: Int, bottom: Int,
        text: CharSequence, start: Int, end: Int, lineNumber: Int,
    ) {
        val old = p.color
        p.color = color
        val r = radius
        val radii = when (position) {
            CodePosition.FIRST -> floatArrayOf(r, r, r, r, 0f, 0f, 0f, 0f)
            CodePosition.LAST -> floatArrayOf(0f, 0f, 0f, 0f, r, r, r, r)
            CodePosition.MIDDLE -> FloatArray(8)
        }
        val path = Path()
        path.addRoundRect(RectF(left.toFloat(), top.toFloat(), right.toFloat(), bottom.toFloat()), radii, Path.Direction.CW)
        c.drawPath(path, p)
        p.color = old
    }
}

internal data class RuleLineSpan(val color: Int, val thickness: Float) : LineBackgroundSpan, ShuinSpan {
    override fun drawBackground(
        c: Canvas, p: Paint, left: Int, right: Int, top: Int, baseline: Int, bottom: Int,
        text: CharSequence, start: Int, end: Int, lineNumber: Int,
    ) {
        val old = p.color
        p.color = color
        val mid = (top + bottom) / 2f
        c.drawRect(left.toFloat(), mid - thickness / 2, right.toFloat(), mid + thickness / 2, p)
        p.color = old
    }
}
