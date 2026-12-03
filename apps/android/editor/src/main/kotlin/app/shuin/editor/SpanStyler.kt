package app.shuin.editor

internal class Placed(val span: Any, val start: Int, val end: Int)

// Turns a LineStyle into spans at document offsets. Pure: the editor decides what to add or remove.
internal class SpanStyler(private val t: EditorTheme) {

    fun place(style: LineStyle, lineStart: Int, lineLength: Int, paragraphEnd: Int, out: MutableList<Placed>) {
        fun line(span: Any) { if (lineLength > 0) out.add(Placed(span, lineStart, lineStart + lineLength)) }
        fun para(span: Any) { if (paragraphEnd > lineStart) out.add(Placed(span, lineStart, paragraphEnd)) }

        var base = t.body
        when (val b = style.block) {
            Block.Body -> para(SpacingSpan(0, t.paragraphGap))
            Block.Title -> {
                base = t.title
                line(SizeSpan(t.title))
                line(EmphasisSpan(bold = true, italic = false))
                para(SpacingSpan(0, t.dp(14f).toInt()))
            }
            is Block.Heading -> {
                base = t.headings[b.level - 1]
                line(SizeSpan(base))
                line(EmphasisSpan(bold = true, italic = false))
                para(SpacingSpan(t.headingSpaceBefore(b.level), t.dp(8f).toInt()))
            }
            is Block.ListItem -> {
                val x = b.level * t.listIndent
                when (b.kind) {
                    ListKind.BULLET -> para(
                        ListGlyphSpan(
                            (x + t.listOffset).toInt(), x + t.listOffset * 0.3f - t.bulletSize / 2, b.level % 3,
                            t.bulletSize, t.marker, t.marker, t.background,
                        )
                    )
                    ListKind.TASK -> para(
                        ListGlyphSpan(
                            (x + t.listOffset).toInt(), x + 1f, if (b.checked) 4 else 3,
                            t.checkboxSize, t.dim, t.marker, t.background,
                        )
                    )
                    ListKind.ORDERED -> para(IndentSpan(x.toInt(), (x + t.listOffset).toInt()))
                }
                para(SpacingSpan(0, t.paragraphGap))
            }
            is Block.Quote -> {
                para(QuoteBarSpan(b.depth, t.quoteIndent, t.dp(3f), t.dim))
                para(SpacingSpan(0, if (b.endsQuote) t.paragraphGap else 0))
            }
            Block.Rule -> {
                para(RuleLineSpan(t.dim, t.dp(1f)))
                para(SpacingSpan(t.paragraphGap, t.paragraphGap))
            }
            is Block.Code -> {
                para(CodeBlockSpan(b.position, t.codeBlockFill, t.dp(8f)))
                para(IndentSpan(t.codeIndent, t.codeIndent))
                line(MonoSpan(t.body * 0.88f))
                // Off the caret a fence line collapses into the block's top or bottom padding.
                if (b.collapsed) para(FixedHeightSpan(t.dp(10f).toInt()))
            }
        }

        // Two replacement spans on one character would leave Android drawing only one of them.
        val replaced = BooleanArray(lineLength)
        fun replacement(span: Any, a: Int, b: Int) {
            for (i in a until b) if (replaced[i]) return
            for (i in a until b) replaced[i] = true
            out.add(Placed(span, lineStart + a, lineStart + b))
        }
        fun char(span: Any, a: Int, b: Int) = out.add(Placed(span, lineStart + a, lineStart + b))

        for (r in style.runs) when (r.kind) {
            RunKind.HIDE -> char(HiddenSpan(), r.start, r.end)
            RunKind.DIM -> char(FgSpan(t.dim), r.start, r.end)
            RunKind.SECONDARY -> char(FgSpan(t.secondary), r.start, r.end)
            RunKind.BOLD -> char(EmphasisSpan(bold = true, italic = false), r.start, r.end)
            RunKind.ITALIC -> char(EmphasisSpan(bold = false, italic = true), r.start, r.end)
            RunKind.STRIKE -> char(StrikeSpan(), r.start, r.end)
            RunKind.CODE -> {
                char(MonoSpan(base * 0.88f), r.start, r.end)
                char(DecorSpan(DecorSpan.CODE), r.start, r.end)
            }
            RunKind.MARK -> char(DecorSpan(DecorSpan.MARK), r.start, r.end)
            RunKind.LINK -> char(LinkSpan(t.link), r.start, r.end)
            RunKind.TAG -> {
                char(FgSpan(t.tag), r.start, r.end)
                if (base > t.body) char(SizeSpan(t.body), r.start, r.end)
                char(DecorSpan(DecorSpan.TAG), r.start, r.end)
                if (android.os.Build.VERSION.SDK_INT >= 35) char(NoBreakSpan(), r.start, r.end)
            }
            RunKind.TAG_HASH -> char(FgSpan(t.tagHash), r.start, r.end)
            RunKind.TAG_CLOSE -> char(HiddenSpan(), r.start, r.end)
            RunKind.TAG_GAP -> char(GapSpan(t.tagGapScale), r.start, r.end)
            RunKind.ORDERED_MARKER -> replacement(OrderedMarkerSpan(t.listOffset, t.marker), r.start, r.end)
        }
        if (style.prefixEnd > 0) out.add(Placed(PrefixSpan(), lineStart, lineStart + style.prefixEnd))
    }
}
