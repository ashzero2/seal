import AppKit
import ShuinCore

public struct TableRowContext: Hashable, Sendable {
    public typealias Kind = LineSyntax.TableRowKind
    public var kind: Kind
    public var columns: Int
    public var columnWidth: CGFloat
    public init(kind: Kind, columns: Int, columnWidth: CGFloat) {
        self.kind = kind; self.columns = columns; self.columnWidth = columnWidth
    }
}

/// Draws one line from `MarkdownSyntax` without changing its text: replaced syntax turns zero-width and
/// the fragment draws over it. What counts as syntax is decided in ShuinCore, shared with Android.
public enum MarkdownStyler {
    // Kern goes on each character: the text system clamps a glyph's advance at zero, so one big
    // negative kern on the last character would leave the rest of the run's width behind.
    static func hide(_ r: NSRange, in out: NSMutableAttributedString, extraKern: CGFloat = 0) {
        guard r.length > 0 else { return }
        let ns = out.string as NSString
        out.addAttribute(.foregroundColor, value: NSColor.clear, range: r)
        for i in r.location..<r.upperBound {
            let one = NSRange(location: i, length: 1)
            let font = out.attribute(.font, at: i, effectiveRange: nil) as? NSFont ?? Theme.font()
            let w = (ns.substring(with: one) as NSString).size(withAttributes: [.font: font]).width
            out.addAttribute(.kern, value: -w + (i == r.upperBound - 1 ? extraKern : 0), range: one)
        }
    }

    private static func ns(_ r: Range<Int>) -> NSRange { NSRange(location: r.lowerBound, length: r.count) }

    /// `reveal` is the paragraph-local selection when the editor has focus and it touches this line.
    public static func style(
        paragraph text: String, fence: FenceLine, isTitle: Bool = false,
        reveal: NSRange? = nil, table: TableRowContext? = nil,
        endsQuote: Bool = true, followsBlank: Bool = false
    ) -> NSAttributedString {
        let ns = text as NSString
        var lineLen = ns.length
        while lineLen > 0, [10, 13].contains(ns.character(at: lineLen - 1)) { lineLen -= 1 }
        let lineRange = NSRange(location: 0, length: lineLen)
        let out = NSMutableAttributedString(string: text, attributes: Theme.baseAttributes())
        guard lineLen > 0 else { return out }
        let line = ns.substring(with: lineRange)
        let syntax = MarkdownSyntax.parse(
            text, fence: fence, isTitle: isTitle, reveal: reveal.map { $0.location..<$0.upperBound },
            tableRow: table?.kind)

        func width(_ r: NSRange, size: CGFloat = Theme.bodySize) -> CGFloat {
            (ns.substring(with: r) as NSString).size(withAttributes: [.font: Theme.font(size: size)]).width
        }
        func hide(_ r: NSRange) { MarkdownStyler.hide(r, in: out) }
        func hideOrDim(_ r: NSRange, revealed: Bool) {
            if revealed {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: r)
            } else {
                hide(r)
            }
        }
        // The pad goes on the marker, not the trailing space: TextKit drops the kern of a line's
        // last glyph, which put the caret of an empty item onto its bullet or checkbox. It may be
        // negative: in a wide font the prefix outgrows listOffset, and wrapped lines start at listOffset.
        func padListPrefix(from: Int, to end: Int, kernAt: Int) {
            guard end > from else { return }
            let used = width(NSRange(location: from, length: end - from))
            let existing = out.attribute(.kern, at: kernAt, effectiveRange: nil) as? CGFloat ?? 0
            out.addAttribute(
                .kern, value: existing + Theme.listOffset - used, range: NSRange(location: kernAt, length: 1))
        }

        var baseSize = Theme.bodySize

        switch syntax.block {
        case .code(let position, let isFence, let revealed):
            styleCode(out, lineRange: lineRange, position: position, isFence: isFence, revealed: revealed)
            return out
        case .tableRow(let kind, let pipes, let revealed):
            guard let table else { return out }
            styleTableRow(out, lineRange: lineRange, table: table, pipes: pipes, revealed: revealed)
            if kind == .delimiter { return out }
        case .rule(let revealed):
            out.addAttribute(.shuinRule, value: true, range: lineRange)
            hideOrDim(lineRange, revealed: revealed)
            return out
        case .quote(let depth, let prefix, let revealed):
            hideOrDim(Self.ns(prefix), revealed: revealed)
            // No paragraph spacing so stacked quote lines share one bar; the gap moves into lineSpacing.
            let indent = CGFloat(depth) * Theme.quoteIndent
            let quoteStyle = Theme.paragraphStyle(
                first: indent, head: indent, after: endsQuote ? Theme.paragraphGap : 0,
                lineSpacing: Theme.blockLineSpacing)
            out.addAttributes([.shuinQuote: depth, .paragraphStyle: quoteStyle], range: lineRange)
            out.addAttribute(
                .foregroundColor, value: Theme.secondary,
                range: NSRange(location: prefix.upperBound, length: lineLen - prefix.upperBound))
        case .listItem(let item):
            let x = CGFloat(item.level) * Theme.listIndent
            out.addAttribute(
                .paragraphStyle, value: Theme.paragraphStyle(first: x, head: x + Theme.listOffset), range: lineRange)
            hide(Self.ns(item.indent))  // indentation is drawn by the paragraph style, not by the spaces
            let marker = Self.ns(item.markerRange)
            let afterMarker = Self.ns(item.afterMarker)
            switch item.marker {
            case .task(let checked):
                guard let box = item.box else { break }
                hide(NSRange(location: marker.location, length: marker.length + afterMarker.length))
                let boxChars = NSRange(location: box.lowerBound, length: 3)
                out.addAttributes([.foregroundColor: NSColor.clear, .shuinCheckbox: checked], range: boxChars)
                padListPrefix(from: box.lowerBound, to: box.upperBound, kernAt: box.lowerBound + 2)  // on "]"
                if checked {
                    let rest = NSRange(location: item.contentStart, length: lineLen - item.contentStart)
                    out.addAttribute(.foregroundColor, value: Theme.secondary, range: rest)
                }
            case .bullet:
                out.addAttributes([.foregroundColor: NSColor.clear, .shuinBullet: item.level % 3], range: marker)
                padListPrefix(from: marker.location, to: afterMarker.upperBound, kernAt: marker.upperBound - 1)
            case .ordered:
                out.addAttributes(
                    [.foregroundColor: Theme.palette.marker, .font: Theme.font(bold: true)], range: marker)
                let used =
                    (ns.substring(with: marker) as NSString).size(withAttributes: [.font: Theme.font(bold: true)]).width
                    + width(afterMarker)
                // Shrinks by at most the space after the number, so the digits never touch the text.
                out.addAttribute(
                    .kern, value: max(-width(afterMarker), Theme.listOffset - used),
                    range: NSRange(location: marker.upperBound - 1, length: 1))
            }
        case .heading(let level, let hashes, let marker, let revealed):
            baseSize = isTitle ? Theme.titleSize : Theme.headingSizes[level - 1]
            out.addAttributes(
                [
                    .font: Theme.font(size: baseSize, bold: true),
                    .paragraphStyle: Theme.paragraphStyle(
                        before: isTitle || followsBlank ? 0 : Theme.headingSpaceBefore(level: level),
                        after: isTitle ? 14 : 8,
                        lineSpacing: 3),
                ], range: lineRange)
            if revealed {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: Self.ns(hashes))
            } else {
                hide(Self.ns(marker))
            }
        case .title:
            baseSize = Theme.titleSize
            out.addAttributes(
                [
                    .font: Theme.font(size: baseSize, bold: true),
                    .paragraphStyle: Theme.paragraphStyle(after: 14, lineSpacing: 3),
                ], range: lineRange)
        case .paragraph:
            break
        }

        applyInline(syntax.inlines, to: out, line: line, baseSize: baseSize)
        return out
    }

    // MARK: Code blocks

    private static func styleCode(
        _ out: NSMutableAttributedString, lineRange: NSRange, position: LineSyntax.CodePosition, isFence: Bool,
        revealed: Bool
    ) {
        let style = Theme.paragraphStyle(
            first: 16, head: 16, before: position == .first ? 10 : 0, after: position == .last ? 10 : 0, lineSpacing: 4)
        out.addAttributes(
            [
                .font: Theme.font(mono: true),
                .foregroundColor: isFence ? Theme.dim : Theme.text,
                .shuinCodeBlock: position.rawValue,
                .paragraphStyle: style,
            ], range: lineRange)
        if isFence && !revealed {
            // Off the caret a fence line collapses into the block's top or bottom padding.
            let m = style.mutableCopy() as! NSMutableParagraphStyle
            m.minimumLineHeight = 10
            m.maximumLineHeight = 10
            m.lineSpacing = 0
            out.addAttributes(
                [.foregroundColor: NSColor.clear, .font: Theme.font(size: 8, mono: true), .paragraphStyle: m],
                range: NSRange(location: 0, length: out.length))
        }
    }

    // MARK: Tables

    private static func styleTableRow(
        _ out: NSMutableAttributedString, lineRange: NSRange, table: TableRowContext, pipes: [LineSyntax.TablePipe],
        revealed: Bool
    ) {
        out.addAttribute(.shuinTableRow, value: table, range: lineRange)
        out.addAttribute(
            .paragraphStyle,
            value: Theme.paragraphStyle(
                first: Theme.tableCellPad, head: Theme.tableCellPad,
                after: 0, lineSpacing: Theme.tableRowSpacing),
            range: lineRange)
        if table.kind == .delimiter {
            if revealed {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: lineRange)
            } else {
                let p = NSMutableParagraphStyle()
                p.minimumLineHeight = 2
                p.maximumLineHeight = 2
                out.addAttributes(
                    [.foregroundColor: NSColor.clear, .font: Theme.font(size: 1), .paragraphStyle: p], range: lineRange)
            }
            return
        }
        if table.kind == .header {
            out.addAttribute(.font, value: Theme.font(bold: true), range: lineRange)
        }
        for pipe in pipes {
            switch pipe {
            case .leading(let p):
                hide(NSRange(location: 0, length: p + 1), in: out)
            case .closing(let p):
                // Padding here would push the row past the column and wrap it.
                hide(NSRange(location: p, length: lineRange.length - p), in: out)
            case .separator(let p, let cellStart):
                let used = out.attributedSubstring(from: NSRange(location: cellStart, length: p - cellStart)).size()
                    .width
                let pad = max(Theme.tableCellPad * 2, table.columnWidth - used)
                hide(NSRange(location: p, length: 1), in: out, extraKern: pad)
            }
        }
    }

    // MARK: Inline

    private static func applyInline(
        _ inlines: [LineSyntax.Inline], to out: NSMutableAttributedString, line: String, baseSize: CGFloat
    ) {
        let ns = line as NSString
        func dim(_ r: NSRange) { out.addAttribute(.foregroundColor, value: Theme.dim, range: r) }
        func markers(_ revealed: Bool, _ open: NSRange, _ close: NSRange) {
            if revealed {
                dim(open)
                dim(close)
            } else {
                hide(open, in: out)
                hide(close, in: out)
            }
        }
        func markers(_ revealed: Bool, around span: NSRange, _ n: Int) {
            markers(
                revealed, NSRange(location: span.location, length: n),
                NSRange(location: span.upperBound - n, length: n))
        }
        func padRun(_ r: NSRange, by pad: CGFloat) {
            func addKern(at i: Int) {
                let existing = out.attribute(.kern, at: i, effectiveRange: nil) as? CGFloat ?? 0
                out.addAttribute(.kern, value: existing + pad, range: NSRange(location: i, length: 1))
            }
            if r.location > 0 { addKern(at: r.location - 1) }
            addKern(at: r.upperBound - 1)
        }
        func linkify(_ r: NSRange, _ url: String) {
            guard let target = URL(string: url) else { return }
            out.addAttributes(
                [
                    .link: target, .foregroundColor: Theme.palette.link,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ], range: r)
        }
        func inner(_ r: NSRange, _ n: Int) -> NSRange { NSRange(location: r.location + n, length: r.length - 2 * n) }

        for inline in inlines {
            switch inline {
            case .escape(let e, let revealed):
                if revealed {
                    dim(NSRange(location: e, length: 1))
                } else {
                    hide(NSRange(location: e, length: 1), in: out)
                }
            case .code(let r, let run, let revealed):
                let span = Self.ns(r)
                out.addAttributes([.font: Theme.font(size: baseSize, mono: true), .shuinInlineCode: true], range: span)
                out.removeAttribute(.strikethroughStyle, range: span)
                markers(revealed, around: span, run)
                padRun(span, by: 4)  // room for the rounded background on both sides
            case .image(let r, let altRange, let url, let revealed):
                let whole = Self.ns(r), alt = Self.ns(altRange)
                if revealed {
                    dim(whole)
                    out.addAttribute(.foregroundColor, value: Theme.text, range: alt)
                } else {
                    hide(NSRange(location: whole.location, length: 2), in: out)  // "!["
                    hide(NSRange(location: alt.upperBound, length: whole.upperBound - alt.upperBound), in: out)
                }
                // Images render as alt-text capsules until attachments land (v0.2).
                let shown = alt.length > 0 ? alt : NSRange(location: whole.location, length: 2)
                out.addAttribute(.shuinImage, value: true, range: shown)
                if let target = URL(string: url) { out.addAttribute(.link, value: target, range: shown) }
                padRun(whole, by: 4)
            case .link(let r, let labelRange, let url, let revealed):
                let whole = Self.ns(r), label = Self.ns(labelRange)
                if revealed {
                    dim(whole)
                } else {
                    hide(NSRange(location: whole.location, length: 1), in: out)
                    hide(NSRange(location: label.upperBound, length: whole.upperBound - label.upperBound), in: out)
                }
                linkify(label, url)
            case .autolink(let r, let url, let revealed):
                let whole = Self.ns(r)
                markers(revealed, around: whole, 1)
                linkify(inner(whole, 1), url)
            case .bareURL(let r, let url):
                linkify(Self.ns(r), url)
            case .strike(let r, let revealed):
                let whole = Self.ns(r)
                out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: inner(whole, 2))
                markers(revealed, around: whole, 2)
            case .highlight(let r, let revealed):
                let whole = Self.ns(r)
                out.addAttribute(.shuinMark, value: true, range: inner(whole, 2))
                markers(revealed, around: whole, 2)
            case .emphasis(let open, let close, let strong, let revealed):
                let content = NSRange(location: open.upperBound, length: close.lowerBound - open.upperBound)
                addTrait(out, strong ? .boldFontMask : .italicFontMask, in: content)
                markers(revealed, Self.ns(open), Self.ns(close))
            case .tag(let r, let closingHash, let revealed):
                styleTag(
                    out, ns: ns, range: Self.ns(r), closingHash: closingHash, editing: revealed, baseSize: baseSize)
            }
        }
    }

    private static func styleTag(
        _ out: NSMutableAttributedString, ns: NSString, range: NSRange, closingHash: Bool, editing: Bool,
        baseSize: CGFloat
    ) {
        let pad = DecorationLayoutFragment.capsulePadX
        let lo = range.location, hi = range.upperBound
        out.addAttributes(
            [
                .foregroundColor: Theme.palette.tagText,
                .font: Theme.font(size: min(baseSize, Theme.bodySize)),
                .shuinTag: !editing,
            ], range: range)
        if !editing {
            hide(NSRange(location: lo, length: 1), in: out, extraKern: DecorationLayoutFragment.tagIconWidth)
        }
        let last = NSRange(location: hi - 1, length: 1)
        if closingHash, !editing {
            // Closing "#" of a multi-word tag is syntax; its kern still carries the capsule pad.
            hide(last, in: out, extraKern: pad)
        } else {
            out.addAttribute(.kern, value: pad, range: last)
        }
        if lo > 0 {
            let existing = out.attribute(.kern, at: lo - 1, effectiveRange: nil) as? CGFloat ?? 0
            out.addAttribute(.kern, value: max(existing, 0) + pad + 4, range: NSRange(location: lo - 1, length: 1))
        }
        if let style = out.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
            style.headIndent == 0
        {
            // Leave room for the capsule when a tag begins a visual line.
            let m = style.mutableCopy() as! NSMutableParagraphStyle
            if lo == 0 && m.firstLineHeadIndent == 0 { m.firstLineHeadIndent = pad }
            m.headIndent = pad
            out.addAttribute(.paragraphStyle, value: m, range: NSRange(location: 0, length: out.length))
        }
    }

    private static func addTrait(_ out: NSMutableAttributedString, _ trait: NSFontTraitMask, in range: NSRange) {
        var runs: [(NSRange, NSFont)] = []
        out.enumerateAttribute(.font, in: range) { v, r, _ in
            if let f = v as? NSFont { runs.append((r, f)) }
        }
        for (r, f) in runs {
            out.addAttribute(.font, value: NSFontManager.shared.convert(f, toHaveTrait: trait), range: r)
        }
    }
}
