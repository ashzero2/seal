import Foundation

/// Fenced code blocks, `spec/RULES.md` section 1. Shared by the text rules and the editor.
public struct Fence: Equatable, Sendable {
    public let char: Unicode.Scalar
    public let length: Int

    public static func opening<S: Collection>(_ line: S) -> Fence? where S.Element == Unicode.Scalar {
        let trimmed = line.drop(while: { $0 == " " || $0 == "\t" })
        guard let c = trimmed.first, c == "`" || c == "~" else { return nil }
        let n = trimmed.prefix(while: { $0 == c }).count
        guard n >= 3 else { return nil }
        // A backtick fence's info string ("```swift") may not contain backticks (CommonMark);
        // otherwise "```code```" on one line would open a block.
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
}
