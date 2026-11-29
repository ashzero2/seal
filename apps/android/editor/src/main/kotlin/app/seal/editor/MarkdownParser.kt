package app.seal.editor

import java.util.regex.Matcher
import java.util.regex.Pattern
import kotlin.math.max
import kotlin.math.min

// Mirrors SealEditor/MarkdownStyler.swift rule for rule, minus tables and images-as-attachments.
object MarkdownParser {
    private val heading = Pattern.compile("^(#{1,6})[ \\t]+")
    private val listPrefix = Pattern.compile("^([ \\t]*)([-*+]|[0-9]+\\.)[ \\t]+(\\[[ xX]\\](?:[ \\t]+|$))?")
    private val quotePrefix = Pattern.compile("^[ \\t]*((?:>[ \\t]?)+)")
    private val rule = Pattern.compile("^[ \\t]{0,3}([-*_])(?:[ \\t]*\\1){2,}[ \\t]*$")
    private val strike = Pattern.compile("(~~)(?=\\S)(.+?)(?<=\\S)\\1")
    private val highlight = Pattern.compile("(==)(?=\\S)(.+?)(?<=\\S)\\1")
    private val link = Pattern.compile("(?<!!)\\[([^\\]]+)\\]\\(((?:[^()\\s]|\\([^()\\s]*\\))+)\\)")
    private val image = Pattern.compile("!\\[([^\\]]*)\\]\\(((?:[^()\\s]|\\([^()\\s]*\\))+)\\)")
    private val autolink = Pattern.compile("<((?:https?|mailto):[^>\\s]+)>")
    private val bareURL =
        Pattern.compile("(?<![\\w/(<\\[@])https?://[^\\s<>()\\[\\]]+[^\\s<>()\\[\\].,;:!?'\"*_~=]")

    fun parse(line: String, fence: FenceRole, isTitle: Boolean, reveal: Reveal?, endsQuote: Boolean): LineStyle {
        val len = line.length
        val runs = ArrayList<Run>()
        fun add(k: RunKind, a: Int, b: Int) { if (b > a) runs.add(Run(k, a, b)) }
        val hideOrDim = if (reveal != null) RunKind.DIM else RunKind.HIDE

        if (fence != FenceRole.NONE) {
            val position = when (fence) {
                FenceRole.OPEN -> CodePosition.FIRST
                FenceRole.CLOSE -> CodePosition.LAST
                else -> CodePosition.MIDDLE
            }
            val marker = fence == FenceRole.OPEN || fence == FenceRole.CLOSE
            if (marker) add(hideOrDim, 0, len)
            return LineStyle(Block.Code(position, marker && reveal == null), runs, 0)
        }
        val plain: Block = if (isTitle) Block.Title else Block.Body
        if (len == 0) return LineStyle(plain, runs, 0)

        if (!isTitle && rule.matcher(line).find()) {
            add(hideOrDim, 0, len)
            return LineStyle(Block.Rule, runs, 0)
        }
        quotePrefix.matcher(line).let { m ->
            if (m.find()) {
                val depth = m.group(1)!!.count { it == '>' }
                add(hideOrDim, 0, m.end())
                add(RunKind.SECONDARY, m.end(), len)
                inline(line, m.end(), reveal, runs)
                return LineStyle(Block.Quote(depth, endsQuote), runs, 0)
            }
        }
        listPrefix.matcher(line).let { m ->
            if (m.find()) {
                val columns = m.group(1)!!.sumOf { if (it == '\t') 4 else 1 }
                val level = min(8, columns / 2)
                val boxStart = m.start(3)
                var checked = false
                val kind: ListKind
                if (boxStart >= 0) {
                    kind = ListKind.TASK
                    checked = line[boxStart + 1] == 'x' || line[boxStart + 1] == 'X'
                    add(RunKind.HIDE, 0, m.end())
                    if (checked) add(RunKind.SECONDARY, m.end(), len)
                } else if (m.group(2)!!.endsWith('.')) {
                    kind = ListKind.ORDERED
                    add(RunKind.HIDE, 0, m.start(2))
                    add(RunKind.ORDERED_MARKER, m.start(2), m.end())
                } else {
                    kind = ListKind.BULLET
                    add(RunKind.HIDE, 0, m.end())
                }
                inline(line, m.end(), reveal, runs)
                return LineStyle(Block.ListItem(kind, level, checked, boxStart), runs, m.end())
            }
        }
        heading.matcher(line).let { m ->
            if (m.find()) {
                if (reveal != null) add(RunKind.DIM, 0, m.end(1)) else add(RunKind.HIDE, 0, m.end())
                inline(line, m.end(), reveal, runs)
                return LineStyle(if (isTitle) Block.Title else Block.Heading(m.end(1)), runs, 0)
            }
        }
        inline(line, 0, reveal, runs)
        return LineStyle(plain, runs, 0)
    }

    private fun inline(line: String, start: Int, reveal: Reveal?, runs: ArrayList<Run>) {
        fun add(k: RunKind, a: Int, b: Int) { if (b > a) runs.add(Run(k, a, b)) }
        fun touches(a: Int, b: Int) = reveal?.touches(a, b) == true
        fun markers(spanA: Int, spanB: Int, oa: Int, ob: Int, ca: Int, cb: Int) {
            val kind = if (touches(spanA, spanB)) RunKind.DIM else RunKind.HIDE
            add(kind, oa, ob)
            add(kind, ca, cb)
        }
        fun each(p: Pattern, s: String, body: (Matcher) -> Unit) {
            val m = p.matcher(s)
            m.useTransparentBounds(true)
            m.region(start, s.length)
            while (m.find()) body(m)
        }

        val scan = InlineScan(line)
        if (start > 0) scan.mask(0, start)

        for (e in scan.escapes) if (e >= start) add(if (touches(e, e + 2)) RunKind.DIM else RunKind.HIDE, e, e + 1)
        for (c in scan.codeSpans) if (c[0] >= start) {
            add(RunKind.CODE, c[0], c[1])
            markers(c[0], c[1], c[0], c[0] + c[2], c[1] - c[2], c[1])
        }

        // URL destinations are masked so emphasis never sees their underscores and stars.
        each(image, scan.maskedString()) { m ->
            if (touches(m.start(), m.end())) {
                add(RunKind.DIM, m.start(), m.end())
            } else {
                add(RunKind.HIDE, m.start(), m.start() + 2)
                add(RunKind.HIDE, m.end(1), m.end())
            }
            add(RunKind.LINK, m.start(1), m.end(1))
            scan.mask(m.start(), m.end())
        }
        each(link, scan.maskedString()) { m ->
            if (touches(m.start(), m.end())) {
                add(RunKind.DIM, m.start(), m.end())
            } else {
                add(RunKind.HIDE, m.start(), m.start() + 1)
                add(RunKind.HIDE, m.end(1), m.end())
            }
            add(RunKind.LINK, m.start(1), m.end(1))
            scan.mask(m.end(1), m.end())
            scan.mask(m.start(), m.start() + 1)
        }
        each(autolink, scan.maskedString()) { m ->
            markers(m.start(), m.end(), m.start(), m.start() + 1, m.end() - 1, m.end())
            add(RunKind.LINK, m.start(1), m.end(1))
            scan.mask(m.start(), m.end())
        }
        each(bareURL, scan.maskedString()) { m ->
            add(RunKind.LINK, m.start(), m.end())
            scan.mask(m.start(), m.end())
        }
        val masked = scan.maskedString()
        each(strike, masked) { m ->
            add(RunKind.STRIKE, m.start(2), m.end(2))
            markers(m.start(), m.end(), m.start(), m.start() + 2, m.end() - 2, m.end())
        }
        each(highlight, masked) { m ->
            add(RunKind.MARK, m.start(2), m.end(2))
            markers(m.start(), m.end(), m.start(), m.start() + 2, m.end() - 2, m.end())
        }
        for (sp in Emphasis.spans(masked, start)) {
            add(if (sp.strong) RunKind.BOLD else RunKind.ITALIC, sp.openEnd, sp.closeStart)
            markers(sp.openStart, sp.closeEnd, sp.openStart, sp.openEnd, sp.closeStart, sp.closeEnd)
        }
        for (t in Tags.scan(line)) {
            if (touches(t.start, t.end)) continue  // plain text while the caret is in it
            add(RunKind.TAG, t.start, t.end)
            add(RunKind.TAG_HASH, t.start, t.start + 1)
            if (t.end - t.start > 2 && line[t.end - 1] == '#') add(RunKind.TAG_CLOSE, t.end - 1, t.end)
            if (t.start > 0 && line[t.start - 1] == ' ') add(RunKind.TAG_GAP, t.start - 1, t.start)
            if (t.end < line.length && line[t.end] == ' ') add(RunKind.TAG_GAP, t.end, t.end + 1)
        }
    }
}

// Escapes and code spans in one pass; both are off-limits to the other inline rules.
internal class InlineScan(private val s: String) {
    val escapes = ArrayList<Int>()
    val codeSpans = ArrayList<IntArray>()  // [start, end, backtick run]
    private val masked = BooleanArray(s.length)

    init {
        var i = 0
        while (i < s.length) {
            val c = s[i]
            if (c == '\\' && i + 1 < s.length && isAsciiPunct(s[i + 1])) {
                escapes.add(i)
                masked[i] = true; masked[i + 1] = true
                i += 2
                continue
            }
            if (c == '`') {
                var end = i
                while (end < s.length && s[end] == '`') end++
                val run = end - i
                var k = end
                var close = -1
                while (k < s.length) {
                    if (s[k] == '`') {
                        var e = k
                        while (e < s.length && s[e] == '`') e++
                        if (e - k == run) { close = k; break }
                        k = e
                    } else {
                        k++
                    }
                }
                if (close > end) {
                    val spanEnd = close + run
                    codeSpans.add(intArrayOf(i, spanEnd, run))
                    for (j in i until spanEnd) masked[j] = true
                    i = spanEnd
                } else {
                    i = end
                }
                continue
            }
            i++
        }
    }

    fun mask(a: Int, b: Int) {
        for (j in max(0, a) until min(masked.size, b)) masked[j] = true
    }

    fun maskedString(): String {
        val c = s.toCharArray()
        for (j in c.indices) if (masked[j]) c[j] = ''
        return String(c)
    }

    companion object {
        fun isAsciiPunct(c: Char) = c in '!'..'/' || c in ':'..'@' || c in '['..'`' || c in '{'..'~'
    }
}
