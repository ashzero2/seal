import Foundation

/// CommonMark emphasis for `*` and `_` (flanking rules, the "multiple of 3" rule) on one line.
enum Emphasis {
    struct Span {
        var open: NSRange
        var close: NSRange
        var strong: Bool
        var whole: NSRange { NSRange(location: open.location, length: close.upperBound - open.location) }
    }

    private struct Delimiter {
        let char: unichar
        var start: Int  // first unused marker (closers are used from the left)
        var count: Int
        let original: Int
        let canOpen: Bool
        let canClose: Bool
        var end: Int { start + count }
    }

    private static func isSpace(_ c: unichar) -> Bool {
        c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0xA0
    }

    private static func isPunct(_ c: unichar) -> Bool {
        if InlineScan.isASCIIPunct(c) { return true }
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
            let canOpen: Bool
            let canClose: Bool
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
