package app.shuin.editor

import android.text.GetChars
import android.text.Spanned
import android.text.TextUtils

// What the layout sees: the Editable's characters and spans plus the style spans from a mirror.
// Style spans can't live in the Editable: every keystroke shifts all spans after the caret, and
// DynamicLayout re-measures a paragraph for each shifted layout span (~0.9 s per key on 5k words).
internal class StyledText(private val base: Spanned, private val styles: Spanned) : Spanned, GetChars {
    override val length get() = base.length
    override fun get(index: Int) = base[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = base.subSequence(startIndex, endIndex)
    override fun toString() = base.toString()
    override fun getChars(start: Int, end: Int, dest: CharArray, destoff: Int) = TextUtils.getChars(base, start, end, dest, destoff)

    override fun <T : Any?> getSpans(start: Int, end: Int, type: Class<T>): Array<T> {
        val a = base.getSpans(start, end, type)
        val b = styles.getSpans(start, end, type)
        if (b.isEmpty()) return a
        if (a.isEmpty()) return b
        @Suppress("UNCHECKED_CAST")
        val out = java.lang.reflect.Array.newInstance(type, a.size + b.size) as Array<T>
        System.arraycopy(a, 0, out, 0, a.size)
        System.arraycopy(b, 0, out, a.size, b.size)
        return out
    }

    override fun getSpanStart(tag: Any?): Int = styles.getSpanStart(tag).let { if (it >= 0) it else base.getSpanStart(tag) }
    override fun getSpanEnd(tag: Any?): Int = styles.getSpanEnd(tag).let { if (it >= 0) it else base.getSpanEnd(tag) }
    override fun getSpanFlags(tag: Any?): Int =
        if (styles.getSpanStart(tag) >= 0) styles.getSpanFlags(tag) else base.getSpanFlags(tag)

    override fun nextSpanTransition(start: Int, limit: Int, type: Class<*>?): Int =
        minOf(base.nextSpanTransition(start, limit, type), styles.nextSpanTransition(start, limit, type))
}
