import Foundation

/// Parses one markdown line into `LineSyntax`. Shared by every editor so they agree on what is syntax.
public enum MarkdownSyntax {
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

    private static func range(_ r: NSRange) -> Range<Int> { r.location..<r.upperBound }

    /// `text` is one line, with or without its line ending. `reveal` is the line-local selection when it
    /// touches this line (edges count: a caret right after `**bold**` reveals its markers).
    public static func parse(
        _ text: String, fence: FenceLine, isTitle: Bool = false, reveal: Range<Int>? = nil,
        tableRow: LineSyntax.TableRowKind? = nil
    ) -> LineSyntax {
        let ns = text as NSString
        var lineLen = ns.length
        while lineLen > 0, [10, 13].contains(ns.character(at: lineLen - 1)) { lineLen -= 1 }
        guard lineLen > 0 else { return LineSyntax(block: .paragraph) }
        let line = ns.substring(to: lineLen)
        let lineRange = NSRange(location: 0, length: lineLen)
        let revealed = reveal != nil

        if fence != .none {
            let position: LineSyntax.CodePosition = fence == .open ? .first : (fence == .close ? .last : .middle)
            return LineSyntax(block: .code(position: position, isFence: fence != .code, revealed: revealed))
        }
        if let tableRow {
            return table(line, kind: tableRow, reveal: reveal)
        }
        if !isTitle, rule.firstMatch(in: line, range: lineRange) != nil {
            return LineSyntax(block: .rule(revealed: revealed))
        }
        if let m = quotePrefix.firstMatch(in: line, range: lineRange) {
            let depth = (line as NSString).substring(with: m.range(at: 1)).filter { $0 == ">" }.count
            return LineSyntax(
                block: .quote(depth: depth, prefix: range(m.range), revealed: revealed),
                inlines: inlines(line, from: m.range.upperBound, reveal: reveal))
        }
        if let m = listPrefix.firstMatch(in: line, range: lineRange) {
            let indent = m.range(at: 1), marker = m.range(at: 2), box = m.range(at: 3)
            let columns = (line as NSString).substring(with: indent).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }
            let hasBox = box.location != NSNotFound
            let kind: LineSyntax.ListMarker
            if hasBox {
                let state = (line as NSString).substring(with: NSRange(location: box.location + 1, length: 1))
                kind = .task(checked: state.lowercased() == "x")
            } else {
                kind = (line as NSString).substring(with: marker).hasSuffix(".") ? .ordered : .bullet
            }
            let item = LineSyntax.ListItem(
                marker: kind, level: min(8, columns / 2), indent: range(indent), markerRange: range(marker),
                afterMarker: marker.upperBound..<(hasBox ? box.location : m.range.upperBound),
                box: hasBox ? range(box) : nil, contentStart: m.range.upperBound)
            return LineSyntax(block: .listItem(item), inlines: inlines(line, from: m.range.upperBound, reveal: reveal))
        }
        if let m = heading.firstMatch(in: line, range: lineRange) {
            return LineSyntax(
                block: .heading(
                    level: m.range(at: 1).length, hashes: range(m.range(at: 1)), marker: range(m.range),
                    revealed: revealed),
                inlines: inlines(line, from: m.range.upperBound, reveal: reveal))
        }
        return LineSyntax(block: isTitle ? .title : .paragraph, inlines: inlines(line, from: 0, reveal: reveal))
    }

    // MARK: Tables

    private static func table(_ line: String, kind: LineSyntax.TableRowKind, reveal: Range<Int>?) -> LineSyntax {
        guard kind != .delimiter else {
            return LineSyntax(block: .tableRow(kind: .delimiter, pipes: [], revealed: reveal != nil))
        }
        let ns = line as NSString
        let scan = InlineScan(line)
        var at: [Int] = []
        for i in 0..<ns.length where ns.character(at: i) == 0x7C && !scan.isMasked(i) { at.append(i) }
        let leading = ns.substring(to: min(ns.length, at.first ?? 0)).allSatisfy { $0 == " " || $0 == "\t" }
        var pipes: [LineSyntax.TablePipe] = []
        var cellStart = 0
        for (index, p) in at.enumerated() {
            if index == 0 && leading {
                pipes.append(.leading(at: p))
                cellStart = p + 1
                continue
            }
            if ns.substring(from: p + 1).allSatisfy({ $0 == " " || $0 == "\t" }) {
                pipes.append(.closing(at: p))
                break
            }
            pipes.append(.separator(at: p, cellStart: cellStart))
            cellStart = p + 1
        }
        return LineSyntax(
            block: .tableRow(kind: kind, pipes: pipes, revealed: reveal != nil),
            inlines: inlines(line, from: 0, reveal: reveal))
    }

    // MARK: Inline

    private static func inlines(_ line: String, from start: Int, reveal: Range<Int>?) -> [LineSyntax.Inline] {
        func touches(_ r: NSRange) -> Bool {
            guard let s = reveal else { return false }
            return s.lowerBound <= r.upperBound && s.upperBound >= r.location
        }
        let ns = line as NSString
        var out: [LineSyntax.Inline] = []
        var scan = InlineScan(line)
        if start > 0 { scan.mask(NSRange(location: 0, length: start)) }

        for e in scan.escapes where e >= start {
            out.append(.escape(at: e, revealed: touches(NSRange(location: e, length: 2))))
        }
        for (span, run) in scan.codeSpans where span.location >= start {
            out.append(.code(range(span), markerLength: run, revealed: touches(span)))
        }

        // URL destinations get masked so emphasis never sees their underscores and stars.
        var masked = scan.maskedString()
        let searchRange = NSRange(location: start, length: ns.length - start)
        for m in image.matches(in: masked, range: searchRange) {
            out.append(
                .image(
                    range(m.range), alt: range(m.range(at: 1)), url: ns.substring(with: m.range(at: 2)),
                    revealed: touches(m.range)))
            scan.mask(m.range)
        }
        masked = scan.maskedString()
        for m in link.matches(in: masked, range: searchRange) {
            let label = m.range(at: 1)
            out.append(
                .link(
                    range(m.range), label: range(label), url: ns.substring(with: m.range(at: 2)),
                    revealed: touches(m.range)))
            scan.mask(NSRange(location: label.upperBound, length: m.range.upperBound - label.upperBound))
            scan.mask(NSRange(location: m.range.location, length: 1))
        }
        masked = scan.maskedString()
        for m in autolink.matches(in: masked, range: searchRange) {
            out.append(.autolink(range(m.range), url: ns.substring(with: m.range(at: 1)), revealed: touches(m.range)))
            scan.mask(m.range)
        }
        masked = scan.maskedString()
        for m in bareURL.matches(in: masked, range: searchRange) {
            out.append(.bareURL(range(m.range), url: ns.substring(with: m.range)))
            scan.mask(m.range)
        }
        masked = scan.maskedString()

        for m in strike.matches(in: masked, range: searchRange) {
            out.append(.strike(range(m.range), revealed: touches(m.range)))
        }
        for m in highlight.matches(in: masked, range: searchRange) {
            out.append(.highlight(range(m.range), revealed: touches(m.range)))
        }
        for span in Emphasis.spans(in: Array(masked.utf16), from: start) {
            out.append(
                .emphasis(
                    open: range(span.open), close: range(span.close), strong: span.strong, revealed: touches(span.whole)
                ))
        }

        // Tags scan the whole line in scalar offsets; convert to UTF-16 like everything else here.
        let scalars = Array(line.unicodeScalars)
        var offsets = [Int]()
        offsets.reserveCapacity(scalars.count + 1)
        var o = 0
        for s in scalars { offsets.append(o); o += s.utf16.count }
        offsets.append(o)
        for tag in TextRules.scanTags(inLine: scalars) {
            let lo = offsets[tag.range.lowerBound], hi = offsets[tag.range.upperBound]
            let r = NSRange(location: lo, length: hi - lo)
            out.append(
                .tag(lo..<hi, closingHash: hi - lo > 2 && ns.character(at: hi - 1) == 0x23, revealed: touches(r)))
        }
        return out
    }
}
