package app.shuin.editor

// Turns the shared core's LineSyntax (see LineSyntaxCode.swift for the layout) into this editor's
// styling ranges: what to hide, dim or style. The Android twin of the Mac's MarkdownStyler.
internal object LineSyntaxDecoder {
    fun decode(code: IntArray, line: String, isTitle: Boolean, endsQuote: Boolean): LineStyle {
        var i = 0
        fun next() = code[i++]
        fun flag() = code[i++] == 1
        val runs = ArrayList<Run>()
        fun add(k: RunKind, a: Int, b: Int) { if (b > a) runs.add(Run(k, a, b)) }
        fun hideOrDim(a: Int, b: Int, revealed: Boolean) = add(if (revealed) RunKind.DIM else RunKind.HIDE, a, b)
        fun markers(s: Int, e: Int, n: Int, revealed: Boolean) {
            hideOrDim(s, s + n, revealed)
            hideOrDim(e - n, e, revealed)
        }
        val len = line.length
        var prefixEnd = 0

        val block: Block = when (next()) {
            1 -> Block.Title
            2 -> {
                val level = next()
                val hashes0 = next(); val hashes1 = next(); val marker0 = next(); val marker1 = next()
                if (flag()) add(RunKind.DIM, hashes0, hashes1) else add(RunKind.HIDE, marker0, marker1)
                if (isTitle) Block.Title else Block.Heading(level)
            }
            3 -> {
                val depth = next(); val prefix0 = next(); val prefix1 = next()
                hideOrDim(prefix0, prefix1, flag())
                add(RunKind.SECONDARY, prefix1, len)
                Block.Quote(depth, endsQuote)
            }
            4 -> {
                val kind = next(); val level = next()
                next(); next()  // indent: hidden with the rest of the prefix
                val marker0 = next(); next()
                next(); next()  // whitespace after the marker
                val box0 = next(); next()
                val content = next()
                prefixEnd = content
                when (kind) {
                    1 -> {
                        add(RunKind.HIDE, 0, marker0)
                        add(RunKind.ORDERED_MARKER, marker0, content)
                    }
                    else -> add(RunKind.HIDE, 0, content)
                }
                if (kind == 3) add(RunKind.SECONDARY, content, len)
                val listKind = when (kind) { 0 -> ListKind.BULLET; 1 -> ListKind.ORDERED; else -> ListKind.TASK }
                Block.ListItem(listKind, level, kind == 3, box0)
            }
            5 -> {
                hideOrDim(0, len, flag())
                Block.Rule
            }
            6 -> {
                val position = when (next()) { 1 -> CodePosition.FIRST; 3 -> CodePosition.LAST; else -> CodePosition.MIDDLE }
                val isFence = flag(); val revealed = flag()
                if (isFence) hideOrDim(0, len, revealed)
                Block.Code(position, isFence && !revealed)
            }
            7 -> {
                next(); next()
                repeat(next()) { next(); next(); next() }  // tables render as paragraphs here for now
                Block.Body
            }
            else -> Block.Body
        }

        repeat(next()) {
            when (val kind = next()) {
                0 -> { val at = next(); hideOrDim(at, at + 1, flag()) }
                1 -> {
                    val s = next(); val e = next(); val n = next()
                    add(RunKind.CODE, s, e)
                    markers(s, e, n, flag())
                }
                2, 3 -> {
                    val s = next(); val e = next(); val l0 = next(); val l1 = next()
                    val opener = if (kind == 2) 2 else 1  // "![" or "["
                    if (flag()) {
                        add(RunKind.DIM, s, e)
                    } else {
                        add(RunKind.HIDE, s, s + opener)
                        add(RunKind.HIDE, l1, e)
                    }
                    add(RunKind.LINK, l0, l1)
                }
                4 -> {
                    val s = next(); val e = next()
                    markers(s, e, 1, flag())
                    add(RunKind.LINK, s + 1, e - 1)
                }
                5 -> { val s = next(); val e = next(); add(RunKind.LINK, s, e) }
                6, 7 -> {
                    val style = if (kind == 6) RunKind.STRIKE else RunKind.MARK
                    val s = next(); val e = next()
                    add(style, s + 2, e - 2)
                    markers(s, e, 2, flag())
                }
                8 -> {
                    val o0 = next(); val o1 = next(); val c0 = next(); val c1 = next()
                    val strong = flag(); val revealed = flag()
                    add(if (strong) RunKind.BOLD else RunKind.ITALIC, o1, c0)
                    hideOrDim(o0, o1, revealed)
                    hideOrDim(c0, c1, revealed)
                }
                9 -> {
                    val s = next(); val e = next(); val closingHash = flag(); val revealed = flag()
                    if (!revealed) {  // plain text while the caret is in it
                        add(RunKind.TAG, s, e)
                        add(RunKind.TAG_HASH, s, s + 1)
                        if (closingHash) add(RunKind.TAG_CLOSE, e - 1, e)
                        if (s > 0 && line[s - 1] == ' ') add(RunKind.TAG_GAP, s - 1, s)
                        if (e < len && line[e] == ' ') add(RunKind.TAG_GAP, e, e + 1)
                    }
                }
            }
        }
        return LineStyle(block, runs, prefixEnd)
    }
}
