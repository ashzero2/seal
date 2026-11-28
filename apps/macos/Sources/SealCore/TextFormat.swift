import Foundation

/// Formatting commands for the editor (bold, lists, headings...). Implements `spec/RULES.md`
/// section 6. Pure text transformations: the editor applies the returned edit through its normal
/// text-change path, so undo, the store and sync all see an ordinary edit.
public enum FormatCommand: Equatable, Sendable {
    case bold, italic, strikethrough, highlight, code
    case link
    /// 1...6 sets that level (replacing any existing one); 0 removes the heading.
    case heading(Int)
    case bulletList, numberedList, todoList
    case quote
    case indent, outdent
}

/// Replace `range` with `replacement`; afterwards select `selection` (in the new text).
/// All offsets are UTF-16 code units (NSString / JavaScript string indices).
public struct TextEdit: Equatable, Sendable {
    public var range: NSRange
    public var replacement: String
    public var selection: NSRange
}

public enum TextFormat {
    public static func edit(for command: FormatCommand, in text: String, selection: NSRange) -> TextEdit? {
        let ns = text as NSString
        let sel = NSRange(
            location: min(selection.location, ns.length),
            length: min(selection.length, ns.length - min(selection.location, ns.length)))
        switch command {
        case .bold: return wrap(ns, sel, marker: "**", runChar: "*", level: 2)
        case .italic: return wrap(ns, sel, marker: "*", runChar: "*", level: 1)
        case .strikethrough: return wrap(ns, sel, marker: "~~")
        case .highlight: return wrap(ns, sel, marker: "==")
        case .code: return wrap(ns, sel, marker: "`")
        case .link: return link(ns, sel)
        case .heading(let level): return heading(ns, sel, level: max(0, min(6, level)))
        case .bulletList: return list(ns, sel, kind: .bullet)
        case .numberedList: return list(ns, sel, kind: .numbered)
        case .todoList: return list(ns, sel, kind: .todo)
        case .quote: return quote(ns, sel)
        case .indent: return reindent(ns, sel, outdent: false)
        case .outdent: return reindent(ns, sel, outdent: true)
        }
    }

    // MARK: Inline wrap (bold, italic, strike, highlight, code)

    private static func isWordChar(_ u: unichar) -> Bool {
        guard let scalar = Unicode.Scalar(u) else { return true }  // surrogates belong to words (emoji, CJK)
        return CharacterSet.alphanumerics.contains(scalar) || u == 0x5F  // letters, digits, underscore
    }

    /// The word around (or touching) an empty selection, or nil if the caret is between non-word characters.
    private static func wordRange(_ ns: NSString, at caret: Int) -> NSRange? {
        var lo = caret, hi = caret
        while lo > 0, isWordChar(ns.character(at: lo - 1)) { lo -= 1 }
        while hi < ns.length, isWordChar(ns.character(at: hi)) { hi += 1 }
        return hi > lo ? NSRange(location: lo, length: hi - lo) : nil
    }

    private static func run(_ ns: NSString, of char: unichar, before index: Int) -> Int {
        var n = 0
        while index - n - 1 >= 0, ns.character(at: index - n - 1) == char { n += 1 }
        return n
    }

    private static func run(_ ns: NSString, of char: unichar, from index: Int) -> Int {
        var n = 0
        while index + n < ns.length, ns.character(at: index + n) == char { n += 1 }
        return n
    }

    /// Toggles `marker` around the selection (or the word at the caret).
    ///
    /// `runChar`/`level` handle `*`: bold is two stars, italic one, and both nest (`***x***`). A
    /// selection is "already bold" if it has at least two stars on each side, "already italic" if
    /// it has an odd number (so `**x**` is bold but not italic, and italicising it adds a star).
    private static func wrap(_ ns: NSString, _ sel: NSRange, marker: String, runChar: Character? = nil, level: Int = 0)
        -> TextEdit?
    {
        if sel.length > 0, ns.substring(with: sel).contains(where: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {
            return wrapLines(ns, sel, marker: marker, runChar: runChar, level: level)
        }
        let m = marker.utf16.count
        // Markers hugging whitespace ("** word **") don't render, so wrap the trimmed text.
        let sel = trimmed(ns, sel)
        let caret = sel.length == 0
        var target = sel
        if caret {
            if let word = wordRange(ns, at: sel.location) {
                target = word
            } else {
                // No word under the caret: insert an empty pair and leave the caret between.
                return TextEdit(
                    range: sel, replacement: marker + marker, selection: NSRange(location: sel.location + m, length: 0))
            }
        }

        // Already wrapped from the outside?
        let wrappedOutside: Int  // how many marker characters to strip on each side, 0 = not wrapped
        if let c = runChar.map({ $0.utf16.first! }) {
            let before = run(ns, of: c, before: target.location)
            let after = run(ns, of: c, from: target.location + target.length)
            let n = min(before, after)
            if level == 2 { wrappedOutside = n >= 2 ? 2 : 0 } else { wrappedOutside = (n >= 1 && n % 2 == 1) ? 1 : 0 }
        } else {
            let before =
                target.location >= m ? ns.substring(with: NSRange(location: target.location - m, length: m)) : ""
            let afterStart = target.location + target.length
            let after = afterStart + m <= ns.length ? ns.substring(with: NSRange(location: afterStart, length: m)) : ""
            wrappedOutside = (before == marker && after == marker) ? m : 0
        }
        if wrappedOutside > 0 {
            let outer = NSRange(location: target.location - wrappedOutside, length: target.length + 2 * wrappedOutside)
            let inner = ns.substring(with: target)
            let selection =
                caret
                ? NSRange(location: max(outer.location, sel.location - wrappedOutside), length: 0)
                : NSRange(location: outer.location, length: target.length)
            return TextEdit(range: outer, replacement: inner, selection: selection)
        }

        // Selection that itself includes the markers (e.g. "**x**" selected): unwrap inside.
        if !caret {
            let s = ns.substring(with: target)
            var strip = 0
            if let c = runChar {
                let chars = Array(s)
                let lead = chars.prefix(while: { $0 == c }).count
                let trail = chars.reversed().prefix(while: { $0 == c }).count
                let n = min(lead, trail, chars.count / 2)  // a run of only stars has no inside
                strip = level == 2 ? (n >= 2 ? 2 : 0) : ((n >= 1 && n % 2 == 1) ? 1 : 0)
            } else if s.count >= 2 * marker.count, s.hasPrefix(marker), s.hasSuffix(marker) {
                strip = marker.count
            }
            if strip > 0 {
                let inner = String(s.dropFirst(strip).dropLast(strip))
                return TextEdit(
                    range: target, replacement: inner,
                    selection: NSRange(location: target.location, length: inner.utf16.count))
            }
        }

        let inner = ns.substring(with: target)
        let selection =
            caret
            ? NSRange(location: sel.location + m, length: 0)
            : NSRange(location: target.location + m, length: target.length)
        return TextEdit(range: target, replacement: marker + inner + marker, selection: selection)
    }

    private static func trimmed(_ ns: NSString, _ r: NSRange) -> NSRange {
        guard r.length > 0 else { return r }
        func space(_ i: Int) -> Bool { [0x20, 0x09].contains(ns.character(at: i)) }
        var lo = r.location, hi = r.upperBound
        while lo < hi, space(lo) { lo += 1 }
        while hi > lo, space(hi - 1) { hi -= 1 }
        return lo == hi ? NSRange(location: r.location, length: 0) : NSRange(location: lo, length: hi - lo)
    }

    private static func wrapLines(_ ns: NSString, _ sel: NSRange, marker: String, runChar: Character?, level: Int)
        -> TextEdit?
    {
        let (range, _) = affectedLines(ns, sel)
        var segments: [NSRange] = []
        ns.enumerateSubstrings(in: range, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let line = ns.substring(with: lineRange)
            let prefixLen =
                [listPrefix, quotePrefix, headingPrefix]
                .compactMap {
                    $0.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length))?.range
                        .length
                }
                .max() ?? 0
            let start = max(sel.location, lineRange.location + prefixLen)
            let end = min(sel.upperBound, lineRange.upperBound)
            guard end > start else { return }
            let seg = trimmed(ns, NSRange(location: start, length: end - start))
            if seg.length > 0 { segments.append(seg) }
        }
        guard !segments.isEmpty else { return nil }
        func isUnwrap(_ e: TextEdit) -> Bool { e.replacement.utf16.count < e.range.length }
        let edits = segments.map { wrap(ns, $0, marker: marker, runChar: runChar, level: level) }
        let allWrapped = edits.allSatisfy { $0.map(isUnwrap) ?? false }

        let work = NSMutableString(string: ns.substring(with: range))
        for edit in edits.reversed() {
            guard let edit, isUnwrap(edit) == allWrapped else { continue }
            work.replaceCharacters(
                in: NSRange(location: edit.range.location - range.location, length: edit.range.length),
                with: edit.replacement)
        }
        var length = work.length
        if work.hasSuffix("\r\n") { length -= 2 } else if work.hasSuffix("\n") { length -= 1 }
        return TextEdit(
            range: range, replacement: work as String, selection: NSRange(location: range.location, length: length))
    }

    // MARK: Link

    private static let existingLink = try! NSRegularExpression(pattern: #"\[([^\]]*)\]\(((?:[^()\s]|\([^()\s]*\))*)\)"#)

    private static func link(_ ns: NSString, _ sel: NSRange) -> TextEdit? {
        let lineRange = ns.lineRange(for: NSRange(location: sel.location, length: 0))
        for m in existingLink.matches(in: ns as String, range: lineRange)
        where sel.location >= m.range.location && sel.upperBound <= m.range.upperBound {
            let url = m.range(at: 2)
            return TextEdit(range: url, replacement: ns.substring(with: url), selection: url)
        }
        var target = sel
        if sel.length == 0, let word = wordRange(ns, at: sel.location) { target = word }
        let s = ns.substring(with: target)
        let looksLikeURL = s.contains("://") || s.hasPrefix("www.")
        if target.length == 0 {
            // `[](url)` with the caret in the label.
            return TextEdit(
                range: target, replacement: "[](url)", selection: NSRange(location: target.location + 1, length: 0))
        }
        if looksLikeURL {
            // A URL becomes the link target; the caret goes in the label.
            return TextEdit(
                range: target, replacement: "[](\(s))", selection: NSRange(location: target.location + 1, length: 0))
        }
        // Text becomes the label; "url" is selected, ready to be replaced.
        let urlStart = target.location + 1 + s.utf16.count + 2
        return TextEdit(range: target, replacement: "[\(s)](url)", selection: NSRange(location: urlStart, length: 3))
    }

    // MARK: Line-based commands

    private struct Line {
        var text: String  // without the newline
        var newline: String  // "\n", "\r\n" or ""
    }

    /// The whole lines touched by the selection. A selection that ends at the very start of a line
    /// does not include that line.
    private static func affectedLines(_ ns: NSString, _ sel: NSRange) -> (range: NSRange, lines: [Line]) {
        var probe = sel
        if sel.length > 0, ns.character(at: sel.location + sel.length - 1) == 0x0A { probe.length -= 1 }
        let range = ns.lineRange(for: probe)
        var lines: [Line] = []
        ns.enumerateSubstrings(in: range, options: [.byLines, .substringNotRequired]) { _, _, enclosing, _ in
            var content = ns.substring(with: enclosing)
            var nl = ""
            // "\r\n" is ONE Character in Swift, so each branch removes exactly one.
            if content.hasSuffix("\r\n") {
                content.removeLast(); nl = "\r\n"
            } else if content.hasSuffix("\n") {
                content.removeLast(); nl = "\n"
            }
            lines.append(Line(text: content, newline: nl))
        }
        if lines.isEmpty { lines = [Line(text: "", newline: "")] }  // empty document
        return (range, lines)
    }

    /// Builds the edit that replaces `range` by `lines`, with a sensible selection.
    private static func lineEdit(_ ns: NSString, _ sel: NSRange, range: NSRange, old: [Line], new: [Line]) -> TextEdit {
        let replacement = new.map { $0.text + $0.newline }.joined()
        let newLen = replacement.utf16.count
        if sel.length == 0 {
            // Caret: stay on the same line, shifted by however much its prefix changed.
            let offsetInFirst = sel.location - range.location
            let delta = new[0].text.utf16.count - old[0].text.utf16.count
            let caret = min(range.location + newLen, max(range.location, range.location + offsetInFirst + delta))
            return TextEdit(range: range, replacement: replacement, selection: NSRange(location: caret, length: 0))
        }
        // Selection: cover the changed lines (without the final newline).
        let trailing = new.last?.newline.utf16.count ?? 0
        return TextEdit(
            range: range, replacement: replacement,
            selection: NSRange(location: range.location, length: newLen - trailing))
    }

    private static let headingPrefix = try! NSRegularExpression(pattern: #"^#{1,6}[ \t]+"#)
    private static let listPrefix = try! NSRegularExpression(
        pattern: #"^([ \t]*)(?:([-*+])|([0-9]+)\.)[ \t]+(\[[ xX]\](?:[ \t]+|$))?"#)
    private static let quotePrefix = try! NSRegularExpression(pattern: #"^([ \t]*)>[ \t]?"#)

    private static func headingLevel(_ line: String) -> Int {
        let r = NSRange(location: 0, length: (line as NSString).length)
        guard headingPrefix.firstMatch(in: line, range: r) != nil else { return 0 }
        return line.prefix(while: { $0 == "#" }).count
    }

    private static func stripHeading(_ line: String) -> String {
        headingPrefix.stringByReplacingMatches(
            in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "")
    }

    private static func heading(_ ns: NSString, _ sel: NSRange, level: Int) -> TextEdit? {
        let (range, lines) = affectedLines(ns, sel)
        let content = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }
        // Pressing the level a block already has removes it (a toggle).
        let allAlready = level > 0 && !content.isEmpty && content.allSatisfy { headingLevel($0.text) == level }
        let new = lines.map { line -> Line in
            if line.text.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 { return line }
            let bare = stripHeading(line.text)
            let text = (level == 0 || allAlready) ? bare : String(repeating: "#", count: level) + " " + bare
            return Line(text: text, newline: line.newline)
        }
        return lineEdit(ns, sel, range: range, old: lines, new: new)
    }

    private enum ListKind { case bullet, numbered, todo }

    private struct ListInfo { var indent: String; var kind: ListKind; var rest: String; var checked: Bool }

    /// Splits a line into indent, list kind and the text after the marker (and checkbox).
    private static func parseList(_ line: String) -> ListInfo? {
        let ns = line as NSString
        guard let m = listPrefix.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        let indent = ns.substring(with: m.range(at: 1))
        let hasBox = m.range(at: 4).location != NSNotFound
        let kind: ListKind = m.range(at: 3).location != NSNotFound ? .numbered : (hasBox ? .todo : .bullet)
        let checked = hasBox && ns.substring(with: m.range(at: 4)).lowercased().contains("x")
        return ListInfo(indent: indent, kind: kind, rest: ns.substring(from: m.range.upperBound), checked: checked)
    }

    private static func list(_ ns: NSString, _ sel: NSRange, kind: ListKind) -> TextEdit? {
        let (range, lines) = affectedLines(ns, sel)
        let candidates = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty || lines.count == 1 }
        // Every line already has this kind of list: the command turns it off.
        let allAlready = candidates.allSatisfy { parseList($0.text)?.kind == kind }
        var number = 0
        let new = lines.map { line -> Line in
            let blank = line.text.trimmingCharacters(in: .whitespaces).isEmpty
            if blank && lines.count > 1 { return line }
            let info = parseList(line.text)
            let indent = info?.indent ?? (line.text.prefix(while: { $0 == " " || $0 == "\t" }).description)
            let rest = info?.rest ?? String(line.text.dropFirst(indent.count))
            if allAlready { return Line(text: indent + rest, newline: line.newline) }
            let marker: String
            switch kind {
            case .bullet: marker = "- "
            case .todo: marker = info?.checked == true ? "- [x] " : "- [ ] "
            case .numbered: number += 1; marker = "\(number). "
            }
            return Line(text: indent + marker + rest, newline: line.newline)
        }
        return lineEdit(ns, sel, range: range, old: lines, new: new)
    }

    private static func quote(_ ns: NSString, _ sel: NSRange) -> TextEdit? {
        let (range, lines) = affectedLines(ns, sel)
        let content = lines.filter { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty || lines.count == 1 }
        let allQuoted = content.allSatisfy {
            quotePrefix.firstMatch(in: $0.text, range: NSRange(location: 0, length: ($0.text as NSString).length))
                != nil
        }
        let new = lines.map { line -> Line in
            let blank = line.text.trimmingCharacters(in: .whitespaces).isEmpty
            if blank && lines.count > 1 { return line }
            let r = NSRange(location: 0, length: (line.text as NSString).length)
            if allQuoted {
                return Line(
                    text: quotePrefix.stringByReplacingMatches(in: line.text, range: r, withTemplate: "$1"),
                    newline: line.newline)
            }
            return Line(text: "> " + line.text, newline: line.newline)
        }
        return lineEdit(ns, sel, range: range, old: lines, new: new)
    }

    /// Two spaces per level. Outdent removes up to two leading spaces (or one tab).
    private static func reindent(_ ns: NSString, _ sel: NSRange, outdent: Bool) -> TextEdit? {
        let (range, lines) = affectedLines(ns, sel)
        let new = lines.map { line -> Line in
            if !outdent {
                if line.text.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 { return line }
                return Line(text: "  " + line.text, newline: line.newline)
            }
            if line.text.hasPrefix("\t") { return Line(text: String(line.text.dropFirst()), newline: line.newline) }
            let spaces = min(2, line.text.prefix(while: { $0 == " " }).count)
            return Line(text: String(line.text.dropFirst(spaces)), newline: line.newline)
        }
        if new.map(\.text) == lines.map(\.text) { return nil }  // nothing to outdent
        return lineEdit(ns, sel, range: range, old: lines, new: new)
    }
}
