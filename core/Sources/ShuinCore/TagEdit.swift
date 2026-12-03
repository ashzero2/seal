import Foundation

/// Renaming and deleting a tag across a note body, `spec/RULES.md` section 8.
public enum TagEdit {
    private typealias Scalars = [Unicode.Scalar]

    private static let punctuation: Set<Unicode.Scalar> = [".", ",", ";", ":", "!", "?", ")", "]", "}", "'", "\""]

    /// The normalised path, or nil when the name cannot be a tag.
    public static func normalizedName(_ name: String) -> String? {
        guard !name.contains("#"), !name.contains(where: \.isNewline) else { return nil }
        let segments = name.split(separator: "/", omittingEmptySubsequences: false).map {
            $0.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        guard !segments.contains(where: \.isEmpty) else { return nil }
        let path = segments.joined(separator: "/")
        let written = Array(writtenForm(path).unicodeScalars)
        let found = TextRules.scanTags(inLine: written)
        guard found.count == 1, found[0].path == path, found[0].range == 0..<written.count else { return nil }
        return path
    }

    /// `#path`, or `#path#` when it has a space.
    public static func writtenForm(_ path: String) -> String {
        path.contains(" ") ? "#" + path + "#" : "#" + path
    }

    /// Whether `path` is `tag` or one of its subtags (case-insensitive, by segment).
    public static func isWithin(_ path: String, tag: String) -> Bool { remainder(of: path, under: tag) != nil }

    /// What `path` becomes when `tag` is renamed to `newPath`, or nil when `path` is not within `tag`.
    public static func renamedPath(_ path: String, tag: String, to newPath: String) -> String? {
        remainder(of: path, under: tag).map { ([newPath] + $0).joined(separator: "/") }
    }

    public static func rename(_ tag: String, to name: String, in body: String) -> String {
        guard let target = normalizedName(name) else { return body }
        return rewrite(body, tag: tag) { line, match in
            guard let rest = remainder(of: match.path, under: tag) else { return false }
            let path = ([target] + rest).joined(separator: "/")
            let wasMulti = line[match.range.upperBound - 1] == "#"
            let next = match.range.upperBound < line.count ? line[match.range.upperBound] : nil
            var out = Array(writtenForm(path).unicodeScalars)
            if path.contains(" ") {
                if let next, !next.properties.isWhitespace, !punctuation.contains(next) { out.append(" ") }
            } else if wasMulti {
                if let next, punctuation.contains(next) { out.append("#") }
            } else {
                out += line[(match.range.lowerBound + 1 + match.path.unicodeScalars.count)..<match.range.upperBound]
            }
            line.replaceSubrange(match.range, with: out)
            return false
        }
    }

    public static func remove(_ tag: String, from body: String) -> String {
        rewrite(body, tag: tag) { line, match in
            guard remainder(of: match.path, under: tag) != nil else { return false }
            var lo = match.range.lowerBound
            var hi = match.range.upperBound
            if line[..<lo].contains(where: { !isBlank($0) }) {
                while lo > 0, isBlank(line[lo - 1]) { lo -= 1 }
            } else {
                while hi < line.count, isBlank(line[hi]) { hi += 1 }
            }
            line.removeSubrange(lo..<hi)
            return line.allSatisfy(isBlank)
        }
    }

    // MARK: Helpers

    private static func isBlank(_ s: Unicode.Scalar) -> Bool { s == " " || s == "\t" }

    /// The segments of `path` after `tag`'s, or nil when `path` is not `tag` or below it.
    private static func remainder(of path: String, under tag: String) -> [String]? {
        let p = path.split(separator: "/", omittingEmptySubsequences: false)
        let t = tag.split(separator: "/", omittingEmptySubsequences: false)
        guard p.count >= t.count, zip(p, t).allSatisfy({ $0.lowercased() == $1.lowercased() }) else { return nil }
        return p.dropFirst(t.count).map(String.init)
    }

    /// Calls `edit` for each tag occurrence outside code, right to left per line; `edit` returns true
    /// when the line should be dropped (only once it no longer holds anything else).
    private static func rewrite(
        _ body: String, tag: String, edit: (inout Scalars, TagMatch) -> Bool
    ) -> String {
        var lines: [(text: Scalars, end: Scalars)] = []
        var current: Scalars = []
        for s in body.unicodeScalars {
            if s == "\n" {
                let cr = current.last == "\r"
                if cr { current.removeLast() }
                lines.append((current, cr ? ["\r", "\n"] : ["\n"]))
                current = []
            } else {
                current.append(s)
            }
        }
        lines.append((current, []))

        var out: [(text: Scalars, end: Scalars)] = []
        var fence: Fence?
        var changed = false
        for (text, end) in lines {
            if let f = fence {
                if f.isClosed(by: text) { fence = nil }
                out.append((text, end)); continue
            }
            if let f = Fence.opening(text) {
                fence = f
                out.append((text, end)); continue
            }
            var line = text
            var drop = false
            for match in TextRules.scanTags(inLine: text).reversed() {
                let before = line
                drop = edit(&line, match) || drop
                if line != before { changed = true }
            }
            if drop && line.allSatisfy(isBlank) {
                if end.isEmpty, !out.isEmpty { out[out.count - 1].end = [] }
                continue
            }
            out.append((line, end))
        }
        guard changed else { return body }
        var view = String.UnicodeScalarView()
        for (text, end) in out { view.append(contentsOf: text); view.append(contentsOf: end) }
        return String(view)
    }
}
