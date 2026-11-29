import Foundation

/// Fenced code blocks, `spec/RULES.md` section 1.
public struct Fence: Equatable, Sendable {
    public let char: Unicode.Scalar
    public let length: Int

    public static func opening<S: Collection>(_ line: S) -> Fence? where S.Element == Unicode.Scalar {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let c = trimmed.first, c == "`" || c == "~" else { return nil }
        let n = trimmed.prefix(while: { $0 == c }).count
        guard n >= 3 else { return nil }
        // CommonMark: a backtick info string may not contain backticks, so "```code```" opens nothing.
        if c == "`", trimmed.dropFirst(n).contains("`") { return nil }
        return Fence(char: c, length: n)
    }

    public func isClosed<S: Collection>(by line: S) -> Bool where S.Element == Unicode.Scalar {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        let n = trimmed.prefix(while: { $0 == char }).count
        guard n >= length else { return false }
        return trimmed.dropFirst(n).allSatisfy { $0 == " " || $0 == "\t" || $0 == "\r" || $0 == "\n" }
    }

    public static func opening(_ line: String) -> Fence? { opening(line.unicodeScalars) }
    public func isClosed(by line: String) -> Bool { isClosed(by: line.unicodeScalars) }

    /// Every line's role in `text`, lines split on "\n" (a "\r" before it stays with its line).
    public static func lineRoles(in text: String) -> [FenceLine] {
        var roles: [FenceLine] = []
        var open: Fence?
        for line in text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false) {
            if let f = open {
                roles.append(f.isClosed(by: line) ? .close : .code)
                if roles.last == .close { open = nil }
            } else if let f = opening(line) {
                roles.append(.open)
                open = f
            } else {
                roles.append(.none)
            }
        }
        return roles
    }
}
