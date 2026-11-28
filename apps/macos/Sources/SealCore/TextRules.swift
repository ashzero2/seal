import Foundation

/// A tag found in a single line. Offsets are Unicode-scalar offsets into that line.
public struct TagMatch: Equatable, Sendable {
    public let range: Range<Int>
    public let path: String
}

/// Implementation of `spec/RULES.md`. Keep in lockstep with the TypeScript implementation; both run
/// every case in `spec/fixtures/`.
public enum TextRules {
    private typealias Scalars = [Unicode.Scalar]

    private static let trailingPunctuation: Set<Unicode.Scalar> = [
        ".", ",", ";", ":", "!", "?", ")", "]", "}", "'", "\"",
    ]

    // MARK: Public API

    /// Tags in `body`, in order of first appearance, de-duplicated case-insensitively.
    public static func tags(in body: String) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for line in unfencedLines(splitLines(body)) {
            for match in scanTags(inLine: line) {
                if seen.insert(match.path.lowercased()).inserted {
                    result.append(match.path)
                }
            }
        }
        return result
    }

    /// Title: first non-blank line, minus a leading ATX heading marker.
    public static func title(of body: String) -> String {
        let lines = splitLines(body)
        guard let index = titleLineIndex(lines) else { return "" }
        var text = string(lines[index]).trimmingCharacters(in: .whitespacesAndNewlines)
        text = text.replacingOccurrences(of: #"^#{1,6} +"#, with: "", options: .regularExpression)
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Flattened text after the title line, at most 140 Unicode scalars.
    public static func preview(of body: String) -> String {
        let lines = splitLines(body)
        guard let index = titleLineIndex(lines) else { return "" }
        var parts: [String] = []
        for line in unfencedLines(Array(lines[(index + 1)...])) {
            var text = string(line).trimmingCharacters(in: .whitespaces.union(.newlines))
            if text.isEmpty { continue }
            text = text.replacingOccurrences(of: #"^#{1,6} "#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: #"^> ?"#, with: "", options: .regularExpression)
            // A marker that ends the line counts too, so an empty item ("-", "- [ ]") adds nothing.
            text = text.replacingOccurrences(of: #"^(?:[-*+]|[0-9]+\.)(?: |$)"#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: #"^\[[ xX]\](?: |$)"#, with: "", options: .regularExpression)

            var scalars = Array(text.unicodeScalars)
            for match in scanTags(inLine: scalars).reversed() {
                scalars.replaceSubrange(match.range, with: [" "])
            }
            // Escaped punctuation becomes a private-use stand-in so the marker stripping below
            // can't touch it, then is restored as the plain character.
            var escaped: [Unicode.Scalar] = []
            var i = 0
            let raw = scalars
            while i < raw.count {
                if raw[i] == "\\", i + 1 < raw.count, isASCIIPunctuation(raw[i + 1]) {
                    escaped.append(Unicode.Scalar(0xF0000 + raw[i + 1].value)!)
                    i += 2
                } else {
                    escaped.append(raw[i])
                    i += 1
                }
            }
            text = string(escaped)
            for marker in ["**", "__", "~~", "==", "*", "_", "`"] {
                text = text.replacingOccurrences(of: marker, with: "")
            }
            text = text.replacingOccurrences(
                of: #"\[([^\]]*)\]\((?:[^()]|\([^()]*\))*\)"#, with: "$1", options: .regularExpression)
            text = string(
                text.unicodeScalars.map {
                    $0.value >= 0xF0000 && $0.value < 0xF0080 ? Unicode.Scalar($0.value - 0xF0000)! : $0
                })
            parts.append(text)
        }
        let collapsed = parts.joined(separator: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        return string(Array(collapsed.unicodeScalars.prefix(140)))
    }

    /// True if any line outside fenced code is an unchecked task-list item (`- [ ] ...`).
    public static func hasOpenTodo(in body: String) -> Bool {
        for line in unfencedLines(splitLines(body)) {
            var rest = line.drop(while: isSpace)
            // List marker: -, *, + or digits followed by '.'
            if let first = rest.first, first == "-" || first == "*" || first == "+" {
                rest = rest.dropFirst()
            } else {
                let digits = rest.prefix(while: { $0.value >= 0x30 && $0.value <= 0x39 })
                guard !digits.isEmpty, rest.dropFirst(digits.count).first == "." else { continue }
                rest = rest.dropFirst(digits.count + 1)
            }
            guard let sep = rest.first, sep == " " || sep == "\t" else { continue }
            rest = rest.drop(while: { $0 == " " || $0 == "\t" })
            guard rest.starts(with: ["[", " ", "]"]) else { continue }
            let after = rest.dropFirst(3)
            if after.isEmpty || isSpace(after.first!) { return true }
        }
        return false
    }

    /// Tags in a single line (fences already handled by the caller). Exposed for the editor's
    /// per-paragraph styling.
    public static func scanTags(inLine line: [Unicode.Scalar]) -> [TagMatch] {
        let b = blankingInlineCode(line)
        let n = b.count
        var out: [TagMatch] = []
        var i = 0
        while i < n {
            guard b[i] == "#",
                i == 0 || isSpace(b[i - 1]),
                i + 1 < n, !isSpace(b[i + 1]), b[i + 1] != "#"
            else { i += 1; continue }

            var text: Scalars?
            var end = 0

            // 1. Multi-word: nearest closing '#' that is preceded by non-space and followed by
            //    end/space/punctuation. Must contain a space and no other '#'.
            var j = i + 1
            while let k = b[j...].firstIndex(of: "#") {
                if !isSpace(b[k - 1]) && (k + 1 == n || isSpace(b[k + 1]) || trailingPunctuation.contains(b[k + 1])) {
                    let candidate = Array(b[(i + 1)..<k])
                    if candidate.contains(" ") && !candidate.contains("#") {
                        text = candidate
                        end = k + 1
                    }
                    break
                }
                j = k + 1
            }

            // 2. Plain tag.
            if text == nil {
                var k = i + 1
                while k < n, !isSpace(b[k]), b[k] != "#" { k += 1 }
                var candidate = Array(b[(i + 1)..<k])
                while let last = candidate.last, trailingPunctuation.contains(last) || last == "/" {
                    candidate.removeLast()
                }
                text = candidate
                end = i + 1 + candidate.count
            }

            if let text, isValidTag(text) {
                out.append(TagMatch(range: i..<end, path: string(text)))
            }
            i = max(end, i + 1)
        }
        return out
    }

    // MARK: Helpers

    private static func isValidTag(_ text: Scalars) -> Bool {
        guard !text.isEmpty else { return false }
        if text.split(separator: "/", omittingEmptySubsequences: false).contains(where: \.isEmpty) { return false }
        if text.allSatisfy({ $0.value >= 0x30 && $0.value <= 0x39 }) { return false }
        return true
    }

    private static func isSpace(_ s: Unicode.Scalar) -> Bool { s.properties.isWhitespace }
    private static func isASCIIPunctuation(_ s: Unicode.Scalar) -> Bool {
        (0x21...0x2F).contains(s.value) || (0x3A...0x40).contains(s.value) || (0x5B...0x60).contains(s.value)
            || (0x7B...0x7E).contains(s.value)
    }

    private static func string(_ scalars: Scalars) -> String {
        var view = String.UnicodeScalarView()
        view.append(contentsOf: scalars)
        return String(view)
    }

    /// Split on `\n` / `\r\n` (a `\r` directly before `\n` is dropped).
    private static func splitLines(_ body: String) -> [Scalars] {
        var lines: [Scalars] = []
        var current: Scalars = []
        for s in body.unicodeScalars {
            if s == "\n" {
                if current.last == "\r" { current.removeLast() }
                lines.append(current)
                current = []
            } else {
                current.append(s)
            }
        }
        lines.append(current)
        return lines
    }

    private static func titleLineIndex(_ lines: [Scalars]) -> Int? {
        lines.firstIndex { !string($0).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Lines outside fenced code blocks. Fence lines themselves are dropped.
    private static func unfencedLines(_ lines: [Scalars]) -> [Scalars] {
        var open: Fence?
        var out: [Scalars] = []
        for line in lines {
            if let f = open {
                if f.isClosed(by: line) { open = nil }
                continue
            }
            if let f = Fence.opening(line) { open = f; continue }
            out.append(line)
        }
        return out
    }

    /// Replace inline code spans (matching backtick runs of equal length) with spaces, so offsets
    /// are preserved.
    private static func blankingInlineCode(_ line: Scalars) -> Scalars {
        var out = line
        var i = 0
        while i < line.count {
            guard line[i] == "`" else { i += 1; continue }
            var runEnd = i
            while runEnd < line.count, line[runEnd] == "`" { runEnd += 1 }
            let runLength = runEnd - i
            // Find the next run of exactly the same length.
            var k = runEnd
            var closeEnd: Int?
            while k < line.count {
                if line[k] == "`" {
                    var e = k
                    while e < line.count, line[e] == "`" { e += 1 }
                    if e - k == runLength { closeEnd = e; break }
                    k = e
                } else {
                    k += 1
                }
            }
            if let closeEnd, closeEnd - runLength > runEnd {  // span must contain at least one scalar
                for x in i..<closeEnd { out[x] = " " }
                i = closeEnd
            } else {
                i = runEnd
            }
        }
        return out
    }
}
