package app.seal.editor

// CommonMark emphasis for `*` and `_` on one line; a direct port of SealEditor's Emphasis.
internal object Emphasis {
    class Span(val openStart: Int, val openEnd: Int, val closeStart: Int, val closeEnd: Int, val strong: Boolean)

    private class Delimiter(
        val char: Char, var start: Int, var count: Int, val original: Int,
        val canOpen: Boolean, val canClose: Boolean,
    ) {
        val end get() = start + count
    }

    private val punctuationTypes = setOf(
        Character.CONNECTOR_PUNCTUATION, Character.DASH_PUNCTUATION, Character.START_PUNCTUATION,
        Character.END_PUNCTUATION, Character.INITIAL_QUOTE_PUNCTUATION, Character.FINAL_QUOTE_PUNCTUATION,
        Character.OTHER_PUNCTUATION, Character.MATH_SYMBOL, Character.CURRENCY_SYMBOL,
        Character.MODIFIER_SYMBOL, Character.OTHER_SYMBOL,
    ).map { it.toInt() }.toSet()

    private fun isSpace(c: Char) = c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == ' '

    private fun isPunct(c: Char) = InlineScan.isAsciiPunct(c) || Character.getType(c) in punctuationTypes

    fun spans(u: String, from: Int): List<Span> {
        val stack = ArrayList<Delimiter>()
        var i = from
        while (i < u.length) {
            val c = u[i]
            if (c != '*' && c != '_') { i++; continue }
            var e = i
            while (e < u.length && u[e] == c) e++
            val before = if (i > 0) u[i - 1] else ' '
            val after = if (e < u.length) u[e] else ' '
            val left = !isSpace(after) && (!isPunct(after) || isSpace(before) || isPunct(before))
            val right = !isSpace(before) && (!isPunct(before) || isSpace(after) || isPunct(after))
            val canOpen: Boolean
            val canClose: Boolean
            if (c == '*') {
                canOpen = left; canClose = right
            } else {
                canOpen = left && (!right || isPunct(before))
                canClose = right && (!left || isPunct(after))
            }
            if (canOpen || canClose) stack.add(Delimiter(c, i, e - i, e - i, canOpen, canClose))
            i = e
        }

        val spans = ArrayList<Span>()
        var ci = 0
        while (ci < stack.size) {
            val closer = stack[ci]
            if (!closer.canClose || closer.count <= 0) { ci++; continue }
            var oi = ci - 1
            var found = -1
            while (oi >= 0) {
                val o = stack[oi]
                if (o.char == closer.char && o.canOpen && o.count > 0) {
                    val oddMatch = (o.canClose || closer.canOpen) && (o.original + closer.original) % 3 == 0 &&
                        !(o.original % 3 == 0 && closer.original % 3 == 0)
                    if (!oddMatch) { found = oi; break }
                }
                oi--
            }
            if (found < 0) { ci++; continue }
            val opener = stack[found]
            val use = if (opener.count >= 2 && closer.count >= 2) 2 else 1
            // Openers are used from the right (inner) side, closers from the left.
            spans.add(Span(opener.end - use, opener.end, closer.start, closer.start + use, use == 2))
            opener.count -= use
            closer.start += use
            closer.count -= use
            if (ci - found > 1) {
                for (k in ci - 1 downTo found + 1) stack.removeAt(k)
                ci = found + 1
            }
            if (stack[found].count == 0) {
                stack.removeAt(found)
                ci--
            }
            if (stack[ci].count == 0) ci++
        }
        return spans
    }
}
