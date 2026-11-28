import AppKit
import SealCore

public struct TableRowContext: Hashable, Sendable {
    public enum Kind: Int, Hashable, Sendable { case header, delimiter, body }
    public var kind: Kind
    public var columns: Int
    public var columnWidth: CGFloat
    public init(kind: Kind, columns: Int, columnWidth: CGFloat) {
        self.kind = kind; self.columns = columns; self.columnWidth = columnWidth
    }
}

/// Styles one markdown line without altering its text: replaced syntax (bullets, checkboxes,
/// rules) is made invisible and zero-width, and the layout fragment draws the replacement.
public enum MarkdownStyler {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    private static let heading = re(#"^(#{1,6})[ \t]+"#)
    // A box needs whitespace or end of line after it (spec/RULES.md §4): "- [ ]task" is not a task.
    private static let listPrefix = re(#"^([ \t]*)([-*+]|[0-9]+\.)[ \t]+(\[[ xX]\](?:[ \t]+|$))?"#)
    private static let quotePrefix = re(#"^[ \t]*((?:>[ \t]?)+)"#)
    private static let rule = re(#"^[ \t]{0,3}([-*_])(?:[ \t]*\1){2,}[ \t]*$"#)
    private static let strike = re(#"(~~)(?=\S)(.+?)(?<=\S)\1"#)
    private static let highlight = re(#"(==)(?=\S)(.+?)(?<=\S)\1"#)
    // One level of balanced parentheses in the destination, e.g. wiki/Swift_(language).
    private static let link = re(#"(?<!!)\[([^\]]+)\]\(((?:[^()\s]|\([^()\s]*\))+)\)"#)
    private static let image = re(#"!\[([^\]]*)\]\(((?:[^()\s]|\([^()\s]*\))+)\)"#)
    private static let autolink = re(#"<((?:https?|mailto):[^>\s]+)>"#)
    private static let bareURL = re(#"(?<![\w/(<\[@])https?://[^\s<>()\[\]]+[^\s<>()\[\].,;:!?'"*_~=]"#)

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

    // Edges count: a caret right after `**bold**` keeps the markers visible.
    static func touches(_ reveal: NSRange?, _ r: NSRange) -> Bool {
        guard let s = reveal else { return false }
        return s.location <= r.upperBound && s.upperBound >= r.location
    }

    /// `reveal` is the paragraph-local selection when the editor has focus and it touches this line.
    public static func style(
        paragraph text: String, fence: FenceLine, isTitle: Bool = false,
        reveal: NSRange? = nil, table: TableRowContext? = nil,
        endsQuote: Bool = true
    ) -> NSAttributedString {
        let ns = text as NSString
        var lineLen = ns.length
        while lineLen > 0, [10, 13].contains(ns.character(at: lineLen - 1)) { lineLen -= 1 }
        let lineRange = NSRange(location: 0, length: lineLen)
        let out = NSMutableAttributedString(string: text, attributes: Theme.baseAttributes())
        guard lineLen > 0 else { return out }
        let line = ns.substring(with: lineRange)

        if fence != .none {
            styleCode(out, lineRange: lineRange, fence: fence, reveal: reveal)
            return out
        }
        if let table {
            styleTableRow(out, line: line, lineRange: lineRange, table: table, reveal: reveal)
            return out
        }

        func width(_ r: NSRange, size: CGFloat = Theme.bodySize) -> CGFloat {
            (ns.substring(with: r) as NSString).size(withAttributes: [.font: Theme.font(size: size)]).width
        }
        func hide(_ r: NSRange) { MarkdownStyler.hide(r, in: out) }
        // The pad goes on the marker, not the trailing space: TextKit drops the kern of a line's
        // last glyph, which put the caret of an empty item onto its bullet or checkbox.
        func padListPrefix(from: Int, to end: Int, kernAt: Int) {
            guard end > from else { return }
            let used = width(NSRange(location: from, length: end - from))
            let existing = out.attribute(.kern, at: kernAt, effectiveRange: nil) as? CGFloat ?? 0
            out.addAttribute(
                .kern, value: existing + max(0, Theme.listOffset - used), range: NSRange(location: kernAt, length: 1))
        }

        var baseSize = Theme.bodySize

        if !isTitle, rule.firstMatch(in: line, range: lineRange) != nil {
            out.addAttribute(.sealRule, value: true, range: lineRange)
            if reveal != nil {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: lineRange)
            } else {
                hide(lineRange)
            }
            return out
        } else if let m = quotePrefix.firstMatch(in: line, range: lineRange) {
            let depth = ns.substring(with: m.range(at: 1)).filter { $0 == ">" }.count
            if reveal != nil {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range)
            } else {
                hide(m.range)
            }
            // No paragraph spacing so stacked quote lines share one bar; the gap moves into lineSpacing.
            let indent = CGFloat(depth) * Theme.quoteIndent
            let quoteStyle = Theme.paragraphStyle(
                first: indent, head: indent, after: endsQuote ? Theme.paragraphGap : 0,
                lineSpacing: Theme.blockLineSpacing)
            out.addAttributes([.sealQuote: depth, .paragraphStyle: quoteStyle], range: lineRange)
            out.addAttribute(
                .foregroundColor, value: NSColor.secondaryLabelColor,
                range: NSRange(location: m.range.upperBound, length: lineLen - m.range.upperBound))
            applyInline(
                to: out, line: line, from: m.range.upperBound, lineRange: lineRange, baseSize: baseSize, reveal: reveal)
            return out
        } else if let m = listPrefix.firstMatch(in: line, range: lineRange) {
            let indent = m.range(at: 1), marker = m.range(at: 2), box = m.range(at: 3)
            let columns = ns.substring(with: indent).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let level = min(Theme.maxListLevel, columns / 2)
            let x = CGFloat(level) * Theme.listIndent
            out.addAttribute(
                .paragraphStyle, value: Theme.paragraphStyle(first: x, head: x + Theme.listOffset), range: lineRange)
            hide(indent)  // indentation is drawn by the paragraph style, not by the spaces

            let markerText = ns.substring(with: marker)
            let ordered = markerText.last == "."
            let afterMarkerEnd = box.location != NSNotFound ? box.location : m.range.upperBound
            let afterMarker = NSRange(location: marker.upperBound, length: afterMarkerEnd - marker.upperBound)

            if box.location != NSNotFound {
                hide(NSRange(location: marker.location, length: marker.length + afterMarker.length))
                let boxChars = NSRange(location: box.location, length: 3)
                let checked = ns.substring(with: boxChars).lowercased().contains("x")
                out.addAttributes([.foregroundColor: NSColor.clear, .sealCheckbox: checked], range: boxChars)
                padListPrefix(from: box.location, to: box.upperBound, kernAt: box.location + 2)  // on "]"
                if checked {
                    let rest = NSRange(location: m.range.upperBound, length: lineLen - m.range.upperBound)
                    out.addAttributes(
                        [
                            .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                            .foregroundColor: NSColor.secondaryLabelColor,
                        ], range: rest)
                }
            } else if !ordered {
                out.addAttributes([.foregroundColor: NSColor.clear, .sealBullet: level % 3], range: marker)
                padListPrefix(from: marker.location, to: afterMarker.upperBound, kernAt: marker.upperBound - 1)
            } else {
                out.addAttributes([.foregroundColor: Theme.accent, .font: Theme.font(bold: true)], range: marker)
                let used =
                    (ns.substring(with: marker) as NSString).size(withAttributes: [.font: Theme.font(bold: true)]).width
                    + width(afterMarker)
                out.addAttribute(
                    .kern, value: max(0, Theme.listOffset - used),
                    range: NSRange(location: marker.upperBound - 1, length: 1))
            }
            applyInline(
                to: out, line: line, from: m.range.upperBound, lineRange: lineRange, baseSize: baseSize, reveal: reveal)
            return out
        } else if let m = heading.firstMatch(in: line, range: lineRange) {
            let level = m.range(at: 1).length
            baseSize = isTitle ? Theme.titleSize : Theme.headingSizes[level - 1]
            out.addAttributes(
                [
                    .font: Theme.font(size: baseSize, bold: true),
                    .paragraphStyle: Theme.paragraphStyle(
                        before: isTitle ? 0 : Theme.headingSpaceBefore(level: level), after: isTitle ? 14 : 8,
                        lineSpacing: 3),
                ], range: lineRange)
            if reveal != nil {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range(at: 1))
            } else {
                hide(m.range)  // "## " and the space after it
            }
            applyInline(
                to: out, line: line, from: m.range.upperBound, lineRange: lineRange, baseSize: baseSize, reveal: reveal)
            return out
        } else if isTitle {
            baseSize = Theme.titleSize
            out.addAttributes(
                [
                    .font: Theme.font(size: baseSize, bold: true),
                    .paragraphStyle: Theme.paragraphStyle(after: 14, lineSpacing: 3),
                ], range: lineRange)
        }

        applyInline(to: out, line: line, from: 0, lineRange: lineRange, baseSize: baseSize, reveal: reveal)
        return out
    }

    // MARK: Code blocks

    private static func styleCode(
        _ out: NSMutableAttributedString, lineRange: NSRange, fence: FenceLine, reveal: NSRange?
    ) {
        let position: CodeBlockPosition = fence == .open ? .first : (fence == .close ? .last : .middle)
        let isMarker = fence == .open || fence == .close
        let style = Theme.paragraphStyle(
            first: 16, head: 16, before: position == .first ? 10 : 0, after: position == .last ? 10 : 0, lineSpacing: 4)
        out.addAttributes(
            [
                .font: Theme.font(mono: true),
                .foregroundColor: isMarker ? Theme.dim : NSColor.labelColor,
                .sealCodeBlock: position.rawValue,
                .paragraphStyle: style,
            ], range: lineRange)
        if isMarker && reveal == nil {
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
        _ out: NSMutableAttributedString, line: String, lineRange: NSRange,
        table: TableRowContext, reveal: NSRange?
    ) {
        let ns = line as NSString
        out.addAttribute(.sealTableRow, value: table, range: lineRange)
        out.addAttribute(
            .paragraphStyle,
            value: Theme.paragraphStyle(
                first: Theme.tableCellPad, head: Theme.tableCellPad,
                after: 0, lineSpacing: Theme.tableRowSpacing),
            range: lineRange)
        if table.kind == .delimiter {
            if reveal != nil {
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
        let scan = InlineScan(line)
        var pipes: [Int] = []
        for i in 0..<ns.length where ns.character(at: i) == 0x7C && !scan.isMasked(i) { pipes.append(i) }
        let leading = ns.substring(to: min(ns.length, pipes.first ?? 0)).allSatisfy { $0 == " " || $0 == "\t" }
        var cellStart = 0
        var column = 0
        for (index, p) in pipes.enumerated() {
            if index == 0 && leading {
                hide(NSRange(location: 0, length: p + 1), in: out)  // indentation and the opening pipe
                cellStart = p + 1
                continue
            }
            let isClosing = ns.substring(from: p + 1).allSatisfy { $0 == " " || $0 == "\t" }
            if isClosing {
                // Padding here would push the row past the column and wrap it.
                hide(NSRange(location: p, length: ns.length - p), in: out)
                break
            }
            let cell = NSRange(location: cellStart, length: p - cellStart)
            let used = out.attributedSubstring(from: cell).size().width
            let pad = max(Theme.tableCellPad * 2, table.columnWidth - used)
            hide(NSRange(location: p, length: 1), in: out, extraKern: pad)
            cellStart = p + 1
            column += 1
        }
        applyInline(to: out, line: line, from: 0, lineRange: lineRange, baseSize: Theme.bodySize, reveal: reveal)
    }

    // MARK: Inline

    /// Escapes and code spans in one pass; both are off-limits to the other inline rules.
    struct InlineScan {
        let u: [unichar]
        var escapes: [Int] = []
        var codeSpans: [(range: NSRange, run: Int)] = []
        private var masked: [Bool]

        init(_ line: String) {
            u = Array(line.utf16)
            masked = Array(repeating: false, count: u.count)
            var i = 0
            while i < u.count {
                let c = u[i]
                if c == 0x5C, i + 1 < u.count, Self.isASCIIPunct(u[i + 1]) {
                    escapes.append(i)
                    masked[i] = true; masked[i + 1] = true
                    i += 2
                    continue
                }
                if c == 0x60 {
                    var end = i
                    while end < u.count, u[end] == 0x60 { end += 1 }
                    let run = end - i
                    var k = end, close: Int?
                    while k < u.count {
                        if u[k] == 0x60 {
                            var e = k
                            while e < u.count, u[e] == 0x60 { e += 1 }
                            if e - k == run { close = k; break }
                            k = e
                        } else {
                            k += 1
                        }
                    }
                    if let close, close > end {
                        let span = NSRange(location: i, length: close + run - i)
                        codeSpans.append((span, run))
                        for j in span.location..<span.upperBound { masked[j] = true }
                        i = span.upperBound
                    } else {
                        i = end
                    }
                    continue
                }
                i += 1
            }
        }

        static func isASCIIPunct(_ c: unichar) -> Bool {
            (0x21...0x2F).contains(c) || (0x3A...0x40).contains(c) || (0x5B...0x60).contains(c)
                || (0x7B...0x7E).contains(c)
        }

        func isMasked(_ i: Int) -> Bool { i >= 0 && i < masked.count && masked[i] }

        mutating func mask(_ r: NSRange) {
            for j in max(0, r.location)..<min(masked.count, r.upperBound) { masked[j] = true }
        }

        func maskedString() -> String {
            var v = u
            for j in v.indices where masked[j] { v[j] = 0xE000 }
            return String(utf16CodeUnits: v, count: v.count)
        }
    }

    private static func applyInline(
        to out: NSMutableAttributedString, line: String, from start: Int, lineRange: NSRange,
        baseSize: CGFloat, reveal: NSRange?
    ) {
        var scan = InlineScan(line)
        if start > 0 { scan.mask(NSRange(location: 0, length: start)) }

        func markers(_ span: NSRange, open: NSRange, close: NSRange) {
            if touches(reveal, span) {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: open)
                out.addAttribute(.foregroundColor, value: Theme.dim, range: close)
            } else {
                hide(open, in: out)
                hide(close, in: out)
            }
        }
        func markers(_ span: NSRange, _ n: Int) {
            markers(
                span, open: NSRange(location: span.location, length: n),
                close: NSRange(location: span.upperBound - n, length: n))
        }
        func padRun(_ r: NSRange, by pad: CGFloat) {
            func addKern(at i: Int) {
                let existing = out.attribute(.kern, at: i, effectiveRange: nil) as? CGFloat ?? 0
                out.addAttribute(.kern, value: existing + pad, range: NSRange(location: i, length: 1))
            }
            if r.location > 0 { addKern(at: r.location - 1) }
            addKern(at: r.upperBound - 1)
        }

        for e in scan.escapes where e >= start {
            let pair = NSRange(location: e, length: 2)
            if touches(reveal, pair) {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: NSRange(location: e, length: 1))
            } else {
                hide(NSRange(location: e, length: 1), in: out)
            }
        }

        for (span, run) in scan.codeSpans where span.location >= start {
            out.addAttributes([.font: Theme.font(size: baseSize, mono: true), .sealInlineCode: true], range: span)
            out.removeAttribute(.strikethroughStyle, range: span)
            markers(span, run)
            padRun(span, by: 4)  // room for the rounded background on both sides
        }

        // URL destinations get masked so emphasis never sees their underscores and stars.
        var masked = scan.maskedString()
        let searchRange = NSRange(location: start, length: lineRange.upperBound - start)
        func linkify(_ r: NSRange, _ url: String) {
            guard let target = URL(string: url) else { return }
            out.addAttributes(
                [
                    .link: target, .foregroundColor: NSColor.linkColor,
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                ], range: r)
        }
        for m in image.matches(in: masked, range: searchRange) {
            let alt = m.range(at: 1)
            let url = (line as NSString).substring(with: m.range(at: 2))
            if touches(reveal, m.range) {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range)
                out.addAttribute(.foregroundColor, value: NSColor.labelColor, range: alt)
            } else {
                hide(NSRange(location: m.range.location, length: 2), in: out)  // "!["
                hide(NSRange(location: alt.upperBound, length: m.range.upperBound - alt.upperBound), in: out)
            }
            // Real image rendering needs attachments (v0.2); for now the alt text in a capsule.
            let shown = alt.length > 0 ? alt : NSRange(location: m.range.location, length: 2)
            out.addAttribute(.sealImage, value: true, range: shown)
            if let target = URL(string: url) { out.addAttribute(.link, value: target, range: shown) }
            padRun(m.range, by: 4)
            scan.mask(m.range)
        }
        masked = scan.maskedString()
        for m in link.matches(in: masked, range: searchRange) {
            let label = m.range(at: 1)
            let url = (line as NSString).substring(with: m.range(at: 2))
            if touches(reveal, m.range) {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range)
            } else {
                hide(NSRange(location: m.range.location, length: 1), in: out)
                hide(NSRange(location: label.upperBound, length: m.range.upperBound - label.upperBound), in: out)
            }
            linkify(label, url)
            scan.mask(NSRange(location: label.upperBound, length: m.range.upperBound - label.upperBound))
            scan.mask(NSRange(location: m.range.location, length: 1))
        }
        masked = scan.maskedString()
        for m in autolink.matches(in: masked, range: searchRange) {
            let inner = m.range(at: 1)
            let open = NSRange(location: m.range.location, length: 1)
            let close = NSRange(location: m.range.upperBound - 1, length: 1)
            markers(m.range, open: open, close: close)
            linkify(inner, (line as NSString).substring(with: inner))
            scan.mask(m.range)
        }
        masked = scan.maskedString()
        for m in bareURL.matches(in: masked, range: searchRange) {
            linkify(m.range, (line as NSString).substring(with: m.range))
            scan.mask(m.range)
        }
        masked = scan.maskedString()

        for m in strike.matches(in: masked, range: searchRange) {
            out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: m.range(at: 2))
            markers(m.range, 2)
        }
        for m in highlight.matches(in: masked, range: searchRange) {
            out.addAttribute(.sealMark, value: true, range: m.range(at: 2))
            markers(m.range, 2)
        }

        for span in Emphasis.spans(in: Array(masked.utf16), from: start) {
            addTrait(out, span.strong ? .boldFontMask : .italicFontMask, in: span.content)
            markers(span.whole, open: span.open, close: span.close)
        }

        styleTags(out, line: line, baseSize: baseSize, reveal: reveal)
    }

    private static func styleTags(_ out: NSMutableAttributedString, line: String, baseSize: CGFloat, reveal: NSRange?) {
        let scalars = Array(line.unicodeScalars)
        var offsets = [Int]()
        offsets.reserveCapacity(scalars.count + 1)
        var o = 0
        for s in scalars { offsets.append(o); o += s.utf16.count }
        offsets.append(o)
        let pad = DecorationLayoutFragment.capsulePadX
        for tag in TextRules.scanTags(inLine: scalars) {
            let lo = offsets[tag.range.lowerBound], hi = offsets[tag.range.upperBound]
            out.addAttributes(
                [
                    .foregroundColor: NSColor.labelColor,
                    .font: NSFont.systemFont(ofSize: min(baseSize, Theme.bodySize), weight: .medium),
                    .sealTag: true,
                ], range: NSRange(location: lo, length: hi - lo))
            let last = NSRange(location: hi - 1, length: 1)
            let ns = out.string as NSString
            if hi - lo > 2, ns.character(at: hi - 1) == 0x23, !touches(reveal, NSRange(location: lo, length: hi - lo)) {
                // Closing "#" of a multi-word tag is syntax; its kern still carries the capsule pad.
                hide(last, in: out, extraKern: pad)
            } else {
                out.addAttribute(.kern, value: pad, range: last)
            }
            if lo > 0 {
                let existing = out.attribute(.kern, at: lo - 1, effectiveRange: nil) as? CGFloat ?? 0
                out.addAttribute(.kern, value: max(existing, 0) + pad, range: NSRange(location: lo - 1, length: 1))
            } else if let style = out.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
                style.firstLineHeadIndent == 0, style.headIndent == 0
            {
                // Inset a line-leading tag so the capsule edge, not its text, aligns with the column.
                let m = style.mutableCopy() as! NSMutableParagraphStyle
                m.firstLineHeadIndent = pad
                out.addAttribute(.paragraphStyle, value: m, range: NSRange(location: 0, length: out.length))
            }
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

// MARK: - Emphasis

/// CommonMark emphasis for `*` and `_` (flanking rules, the "multiple of 3" rule) on one line.
enum Emphasis {
    struct Span {
        var open: NSRange  // the opening markers this span uses
        var close: NSRange  // the closing markers
        var strong: Bool
        var whole: NSRange { NSRange(location: open.location, length: close.upperBound - open.location) }
        var content: NSRange { NSRange(location: open.upperBound, length: close.location - open.upperBound) }
    }

    private struct Delimiter {
        let char: unichar
        var start: Int  // first unused marker (closers are used from the left)
        var count: Int  // markers left
        let original: Int
        let canOpen: Bool
        let canClose: Bool
        var end: Int { start + count }
    }

    private static func isSpace(_ c: unichar) -> Bool {
        c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0
    }

    private static func isPunct(_ c: unichar) -> Bool {
        if MarkdownStyler.InlineScan.isASCIIPunct(c) { return true }
        guard let s = Unicode.Scalar(c) else { return false }
        return CharacterSet.punctuationCharacters.contains(s) || CharacterSet.symbols.contains(s)
    }

    static func spans(in u: [unichar], from start: Int = 0) -> [Span] {
        var stack: [Delimiter] = []
        var i = start
        while i < u.count {
            let c = u[i]
            guard c == 0x2A || c == 0x5F else { i += 1; continue }
            var e = i
            while e < u.count, u[e] == c { e += 1 }
            let before: unichar = i > 0 ? u[i - 1] : 0x20
            let after: unichar = e < u.count ? u[e] : 0x20
            let left = !isSpace(after) && (!isPunct(after) || isSpace(before) || isPunct(before))
            let right = !isSpace(before) && (!isPunct(before) || isSpace(after) || isPunct(after))
            let canOpen: Bool, canClose: Bool
            if c == 0x2A {
                canOpen = left; canClose = right
            } else {
                canOpen = left && (!right || isPunct(before))
                canClose = right && (!left || isPunct(after))
            }
            if canOpen || canClose {
                stack.append(
                    Delimiter(char: c, start: i, count: e - i, original: e - i, canOpen: canOpen, canClose: canClose))
            }
            i = e
        }

        var spans: [Span] = []
        var ci = 0
        while ci < stack.count {
            let closer = stack[ci]
            guard closer.canClose, closer.count > 0 else { ci += 1; continue }
            var oi = ci - 1
            var found = -1
            while oi >= 0 {
                let o = stack[oi]
                if o.char == closer.char, o.canOpen, o.count > 0 {
                    let oddMatch =
                        (o.canClose || closer.canOpen) && (o.original + closer.original) % 3 == 0
                        && !(o.original % 3 == 0 && closer.original % 3 == 0)
                    if !oddMatch { found = oi; break }
                }
                oi -= 1
            }
            guard found >= 0 else { ci += 1; continue }
            var opener = stack[found]
            var c = stack[ci]
            let use = (opener.count >= 2 && c.count >= 2) ? 2 : 1
            // Openers are used from the right (inner) side, closers from the left.
            let openRange = NSRange(location: opener.end - use, length: use)
            let closeRange = NSRange(location: c.start, length: use)
            spans.append(Span(open: openRange, close: closeRange, strong: use == 2))
            opener.count -= use
            c.start += use
            c.count -= use
            stack[found] = opener
            stack[ci] = c
            if ci - found > 1 {
                stack.removeSubrange((found + 1)..<ci)
                ci = found + 1
            }
            if stack[found].count == 0 {
                stack.remove(at: found)
                ci -= 1
            }
            if stack[ci].count == 0 { ci += 1 }
        }
        return spans
    }
}
