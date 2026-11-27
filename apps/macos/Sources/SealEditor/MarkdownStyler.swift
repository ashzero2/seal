import AppKit
import SealCore

/// Styles one paragraph (one source line) of markdown. Pure: takes the paragraph text and whether
/// it starts inside a fenced code block, returns an attributed string with identical characters.
/// Called lazily by NSTextContentStorage, so only paragraphs near the viewport are ever styled.
public enum MarkdownStyler {
    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }

    private static let heading = re(#"^(#{1,6})[ \t]+"#)
    private static let listPrefix = re(#"^([ \t]*)([-*+]|[0-9]+\.)[ \t]+(\[[ xX]\][ \t]+)?"#)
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

    public static func style(paragraph text: String, inFence: Bool) -> NSAttributedString {
        let ns = text as NSString
        var lineLen = ns.length
        while lineLen > 0, [10, 13].contains(ns.character(at: lineLen - 1)) { lineLen -= 1 }
        let lineRange = NSRange(location: 0, length: lineLen)
        let out = NSMutableAttributedString(string: text, attributes: Theme.baseAttributes())
        guard lineLen > 0 else { return out }
        let line = ns.substring(with: lineRange)

        // Fenced code: everything monospaced, no inline parsing.
        let marker = isFenceMarker(line)
        if inFence || marker {
            out.addAttributes([
                .font: Theme.font(mono: true),
                .backgroundColor: Theme.codeBackground,
                .foregroundColor: marker ? Theme.dim : NSColor.labelColor,
            ], range: lineRange)
            return out
        }

        // Block level.
        var baseSize = Theme.bodySize
        if let m = heading.firstMatch(in: line, range: lineRange) {
            let level = m.range(at: 1).length
            baseSize = Theme.headingSizes[level - 1]
            out.addAttributes([
                .font: Theme.font(size: baseSize, bold: true),
                .paragraphStyle: Theme.paragraphStyle(spacingBefore: level <= 2 ? 12 : 6),
            ], range: lineRange)
            out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range(at: 1))
        } else if let m = listPrefix.firstMatch(in: line, range: lineRange) {
            let prefix = ns.substring(with: m.range)
            let indent = (prefix as NSString).size(withAttributes: [.font: Theme.font()]).width
            out.addAttribute(.paragraphStyle, value: Theme.paragraphStyle(headIndent: indent), range: lineRange)
            out.addAttributes([.foregroundColor: Theme.accent, .font: Theme.font(bold: true)], range: m.range(at: 2))
            let box = m.range(at: 3)
            if box.location != NSNotFound {
                out.addAttribute(.foregroundColor, value: Theme.accent, range: box)
                let checked = ns.substring(with: box).lowercased().contains("x")
                if checked {
                    let rest = NSRange(location: m.range.upperBound, length: lineLen - m.range.upperBound)
                    out.addAttributes([
                        .strikethroughStyle: NSUnderlineStyle.single.rawValue,
                        .foregroundColor: Theme.dim,
                    ], range: rest)
                }
            }
        } else if let m = quotePrefix.firstMatch(in: line, range: lineRange) {
            let indent = (ns.substring(with: m.range) as NSString).size(withAttributes: [.font: Theme.font()]).width
            out.addAttribute(.paragraphStyle, value: Theme.paragraphStyle(headIndent: indent), range: lineRange)
            out.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: lineRange)
            out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range)
        }

        applyInline(to: out, line: line, lineRange: lineRange, baseSize: baseSize)
        return out
    }

    // MARK: Inline

    private static func applyInline(to out: NSMutableAttributedString, line: String, lineRange: NSRange, baseSize: CGFloat) {
        var protected: [NSRange] = []

        // Code spans first; their contents are exempt from every other rule.
        codeSpan.enumerateMatches(in: line, range: lineRange) { m, _, _ in
            guard let m else { return }
            let run = m.range(at: 1).length
            out.addAttributes([.font: Theme.font(size: baseSize, mono: true), .backgroundColor: Theme.codeBackground], range: m.range)
            out.addAttribute(.foregroundColor, value: Theme.dim, range: NSRange(location: m.range.location, length: run))
            out.addAttribute(.foregroundColor, value: Theme.dim, range: NSRange(location: m.range.upperBound - run, length: run))
            protected.append(m.range)
        }

        func each(_ regex: NSRegularExpression, _ body: (NSTextCheckingResult) -> Void) {
            regex.enumerateMatches(in: line, range: lineRange) { m, _, _ in
                guard let m, !protected.contains(where: { NSIntersectionRange($0, m.range).length > 0 }) else { return }
                body(m)
            }
        }
        func dimMarkers(_ m: NSTextCheckingResult) {
            let n = m.range(at: 1).length
            out.addAttribute(.foregroundColor, value: Theme.dim, range: NSRange(location: m.range.location, length: n))
            out.addAttribute(.foregroundColor, value: Theme.dim, range: NSRange(location: m.range.upperBound - n, length: n))
        }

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
            out.addAttribute(.foregroundColor, value: Theme.dim, range: m.range)
            out.addAttributes([
                .foregroundColor: NSColor.linkColor,
                .underlineStyle: NSUnderlineStyle.single.rawValue,
            ], range: m.range(at: 1))
        }

        // Tags, via the shared SealCore scanner (scalar offsets -> UTF-16 offsets).
        let scalars = Array(line.unicodeScalars)
        var offsets = [Int]()
        offsets.reserveCapacity(scalars.count + 1)
        var o = 0
        for s in scalars { offsets.append(o); o += s.utf16.count }
        offsets.append(o)
        for tag in TextRules.scanTags(inLine: scalars) {
            let lo = offsets[tag.range.lowerBound], hi = offsets[tag.range.upperBound]
            out.addAttributes([
                .foregroundColor: Theme.accent,
                .font: NSFont.systemFont(ofSize: baseSize, weight: .medium),
                .sealTag: true,
            ], range: NSRange(location: lo, length: hi - lo))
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
