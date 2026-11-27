import AppKit
import SealCore

/// Styles one paragraph (one source line) of markdown. Pure: takes the paragraph text, whether it
/// starts inside a fenced code block, and whether it is the note's title line; returns an
/// attributed string with identical characters. Called lazily by NSTextContentStorage, so only
/// paragraphs near the viewport are ever styled.
///
/// The text itself is never altered. Where the design replaces markdown syntax with something
/// nicer (a bullet dot instead of `-`, a rounded box instead of `[ ]`), the syntax characters are
/// made invisible and zero-width and the layout fragment draws the replacement.
public enum MarkdownStyler {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    private static let heading = re(#"^(#{1,6})[ \t]+"#)
    private static let listPrefix = re(#"^([ \t]*)([-*+]|[0-9]+\.)[ \t]+(\[[ xX]\][ \t]*)?"#)
    private static let quotePrefix = re(#"^[ \t]*>[ \t]?"#)
    private static let codeSpan = re(#"(?<!`)(`+)(?!`)(.+?)(?<!`)\1(?!`)"#)
    private static let bold = re(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#)
    private static let italic = re(#"(?<![\w*_])([*_])(?![\s*_])(.+?)(?<![\s*_])\1(?![\w*_])"#)
    private static let strike = re(#"(~~)(?=\S)(.+?)(?<=\S)\1"#)
    private static let highlight = re(#"(==)(?=\S)(.+?)(?<=\S)\1"#)
    private static let link = re(#"\[([^\]]+)\]\(([^)\s]+)\)"#)

    static func isFenceMarker(_ line: String) -> Bool {
        let t = line.drop(while: { $0 == " " || $0 == "\t" })
        return t.hasPrefix("```") || t.hasPrefix("~~~")
    }

    /// Invisible and zero-width: the characters stay in the text but take no space.
    /// The negative kern goes on *each* character, cancelling that glyph's own advance (measured in
    /// the font already applied there, so heading markers vanish too): the text system clamps a
    /// glyph's advance at zero, so one big kern on the last character of a run would only cancel
    /// that one glyph and leave the rest of the run's width behind.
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

    /// Whether the selection (paragraph-local) touches `r`, its edges included: a caret right after
    /// `**bold**` still counts, so the markers you just typed stay visible.
    static func touches(_ reveal: NSRange?, _ r: NSRange) -> Bool {
        guard let s = reveal else { return false }
        return s.location <= r.upperBound && s.upperBound >= r.location
    }

    /// Styles one paragraph.
    /// - Parameter reveal: the selection, relative to the paragraph, when the editor has focus and
    ///   the selection touches this paragraph; nil otherwise. Markdown markers (`**`, `==`, heading
    ///   `#`, link syntax...) are hidden except in the span (or, for headings, the line) it touches.
    public static func style(paragraph text: String, inFence: Bool, isTitle: Bool = false, reveal: NSRange? = nil) -> NSAttributedString {
        let ns = text as NSString
        var lineLen = ns.length
        while lineLen > 0, [10, 13].contains(ns.character(at: lineLen - 1)) { lineLen -= 1 }
        let lineRange = NSRange(location: 0, length: lineLen)
        let out = NSMutableAttributedString(string: text, attributes: Theme.baseAttributes())
        guard lineLen > 0 else { return out }
        let line = ns.substring(with: lineRange)

        // Fenced code: monospaced, no inline parsing; the block background is drawn by the layout
        // fragment from `.sealCodeBlock`.
        let marker = isFenceMarker(line)
        if inFence || marker {
            let position: CodeBlockPosition = marker ? (inFence ? .last : .first) : .middle
            out.addAttributes([
                .font: Theme.font(mono: true),
                .foregroundColor: marker ? Theme.dim : NSColor.labelColor,
                .sealCodeBlock: position.rawValue,
                .paragraphStyle: Theme.paragraphStyle(
                    first: 16, head: 16, before: position == .first ? 12 : 0, after: position == .last ? 12 : 0, lineSpacing: 4),
            ], range: lineRange)
            return out
        }

        func width(_ r: NSRange, size: CGFloat = Theme.bodySize) -> CGFloat {
            (ns.substring(with: r) as NSString).size(withAttributes: [.font: Theme.font(size: size)]).width
        }
        func hide(_ r: NSRange) { MarkdownStyler.hide(r, in: out) }
        /// Pads the last character of `r` so that, together with everything before it from `from`,
        /// the run is exactly `Theme.listOffset` wide.
        func padToListOffset(_ r: NSRange, runStart from: Int) {
            guard r.length > 0 else { return }
            let used = width(NSRange(location: from, length: r.upperBound - from))
            out.addAttribute(.kern, value: max(0, Theme.listOffset - used), range: NSRange(location: r.upperBound - 1, length: 1))
        }

        var baseSize = Theme.bodySize

        if let m = quotePrefix.firstMatch(in: line, range: lineRange) {
            hide(m.range)
            // No space after the paragraph, so consecutive quoted lines share one continuous bar.
            let quoteStyle = Theme.paragraphStyle(first: 18, head: 18, after: 0)
            out.addAttributes([
                .foregroundColor: NSColor.secondaryLabelColor,
                .sealQuote: true,
                .paragraphStyle: quoteStyle,
            ], range: NSRange(location: m.range.upperBound, length: lineLen - m.range.upperBound))
            out.addAttributes([.sealQuote: true, .paragraphStyle: quoteStyle], range: m.range)
        } else if let m = listPrefix.firstMatch(in: line, range: lineRange) {
            let indent = m.range(at: 1), marker = m.range(at: 2), box = m.range(at: 3)
            let columns = ns.substring(with: indent).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let level = min(2, columns / 2)
            let x = CGFloat(level) * Theme.listIndent
            out.addAttribute(.paragraphStyle, value: Theme.paragraphStyle(first: x, head: x + Theme.listOffset), range: lineRange)
            hide(indent)  // indentation is drawn by the paragraph style, not by the spaces

            let markerText = ns.substring(with: marker)
            let ordered = markerText.last == "."
            let afterMarkerEnd = box.location != NSNotFound ? box.location : m.range.upperBound
            let afterMarker = NSRange(location: marker.upperBound, length: afterMarkerEnd - marker.upperBound)

            if box.location != NSNotFound {
                // Task item: hide "- ", draw a box over "[ ]", and align the text.
                hide(NSRange(location: marker.location, length: marker.length + afterMarker.length))
                let boxChars = NSRange(location: box.location, length: 3)
                let checked = ns.substring(with: boxChars).lowercased().contains("x")
                out.addAttributes([.foregroundColor: NSColor.clear, .sealCheckbox: checked], range: boxChars)
                padToListOffset(NSRange(location: box.location, length: box.length), runStart: box.location)
                if checked {
                    let rest = NSRange(location: m.range.upperBound, length: lineLen - m.range.upperBound)
                    out.addAttributes([
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .foregroundColor: NSColor.secondaryLabelColor,
                    ], range: rest)
                }
            } else if !ordered {
                out.addAttributes([.foregroundColor: NSColor.clear, .sealBullet: level], range: marker)
                padToListOffset(afterMarker, runStart: marker.location)
            } else {
                out.addAttributes([.foregroundColor: Theme.accent, .font: Theme.font(bold: true)], range: marker)
                padToListOffset(afterMarker, runStart: marker.location)  // text lines up with bulleted items
            }
        } else if let m = heading.firstMatch(in: line, range: lineRange) {
            let level = m.range(at: 1).length
            baseSize = isTitle ? Theme.titleSize : Theme.headingSizes[level - 1]
            out.addAttributes([
                .font: Theme.font(size: baseSize, bold: true),
                .paragraphStyle: Theme.paragraphStyle(before: isTitle ? 0 : (level <= 2 ? 14 : 8), after: isTitle ? 12 : 4, lineSpacing: 3),
            ], range: lineRange)
            if reveal != nil {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range(at: 1))
            } else {
                hide(m.range)  // "## " and the space after it
            }
        } else if isTitle {
            // The first line of every note is its title, with or without a "#".
            baseSize = Theme.titleSize
            out.addAttributes([
                .font: Theme.font(size: baseSize, bold: true),
                .paragraphStyle: Theme.paragraphStyle(after: 12, lineSpacing: 3),
            ], range: lineRange)
        }

        applyInline(to: out, line: line, lineRange: lineRange, baseSize: baseSize, reveal: reveal)
        return out
    }

    // MARK: Inline

    private static func applyInline(to out: NSMutableAttributedString, line: String, lineRange: NSRange, baseSize: CGFloat, reveal: NSRange?) {
        var protected: [NSRange] = []

        /// The `n`-character markers at both ends of `m`: dimmed while the selection touches the
        /// span, hidden otherwise.
        func markers(_ span: NSRange, _ n: Int) {
            let open = NSRange(location: span.location, length: n)
            let close = NSRange(location: span.upperBound - n, length: n)
            if touches(reveal, span) {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: open)
                out.addAttribute(.foregroundColor, value: Theme.dim, range: close)
            } else {
                hide(open, in: out)
                hide(close, in: out)
            }
        }

        // Code spans first; their contents are exempt from every other rule.
        codeSpan.enumerateMatches(in: line, range: lineRange) { m, _, _ in
            guard let m else { return }
            out.addAttributes([.font: Theme.font(size: baseSize, mono: true), .backgroundColor: Theme.capsuleFill], range: m.range)
            markers(m.range, m.range(at: 1).length)
            protected.append(m.range)
        }

        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            regex.enumerateMatches(in: line, range: lineRange) { m, _, _ in
                guard let m, !protected.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) else { return }
                body(m)
            }
        }
        func dimMarkers(_ m: NSTextCheckingResult) { markers(m.range, m.range(at: 1).length) }

        each(bold) { m in addTrait(out, .boldFontMask, in: m.range(at: 2)); dimMarkers(m) }
        each(italic) { m in addTrait(out, .italicFontMask, in: m.range(at: 2)); dimMarkers(m) }
        each(strike) { m in
            out.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: m.range(at: 2))
            dimMarkers(m)
        }
        each(highlight) { m in
            out.addAttribute(.backgroundColor, value: Theme.highlightBackground, range: m.range(at: 2))
            dimMarkers(m)
        }
        each(link) { m in
            let label = m.range(at: 1)
            if touches(reveal, m.range) {
                out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range)
            } else {
                // Only the label shows: hide "[" and "](url)".
                hide(NSRange(location: m.range.location, length: 1), in: out)
                hide(NSRange(location: label.upperBound, length: m.range.upperBound - label.upperBound), in: out)
            }
            out.addAttributes([
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ], range: label)
        }

        // Tags, via the shared SealCore scanner (scalar offsets -> UTF-16 offsets).
        let scalars = Array(line.unicodeScalars)
        var offsets = [Int]()
        offsets.reserveCapacity(scalars.count + 1)
        var o = 0
        for s in scalars { offsets.append(o); o += s.utf16.count }
        offsets.append(o)
        let pad = DecorationLayoutFragment.capsulePadX
        for tag in TextRules.scanTags(inLine: scalars) {
            let lo = offsets[tag.range.lowerBound], hi = offsets[tag.range.upperBound]
            out.addAttributes([
                .foregroundColor: NSColor.labelColor,
                .font: NSFont.systemFont(ofSize: min(baseSize, Theme.bodySize), weight: .medium),
                .sealTag: true,
            ], range: NSRange(location: lo, length: hi - lo))
            // The capsule is drawn `pad` outside the text on both sides. Reserve that room (extra
            // space after the tag, and before it) so neighbouring capsules never touch or overlap.
            let last = NSRange(location: hi - 1, length: 1)
            let ns = out.string as NSString
            if hi - lo > 2, ns.character(at: hi - 1) == 0x23, !touches(reveal, NSRange(location: lo, length: hi - lo)) {
                // A multi-word tag's closing "#" ("#getting started#"): syntax, not part of the
                // name. Hidden like any other marker; its kern still carries the capsule padding.
                hide(last, in: out, extraKern: pad)
            } else {
                out.addAttribute(.kern, value: pad, range: last)
            }
            if lo > 0 {
                out.addAttribute(.kern, value: pad, range: NSRange(location: lo - 1, length: 1))
            } else if let style = out.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle,
                      style.firstLineHeadIndent == 0, style.headIndent == 0 {
                // A tag that starts the line: inset it so the capsule's edge, not its text, lines
                // up with the text column.
                let m = style.mutableCopy() as! NSMutableParagraphStyle
                m.firstLineHeadIndent = pad
                out.addAttribute(.paragraphStyle, value: m, range: NSRange(location: 0, length: out.length))
            }
        }
    }

    /// Adds a font trait to every font run in `range` (keeps heading size, mono, etc.).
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
