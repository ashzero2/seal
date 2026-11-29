import Foundation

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
                masked[i] = true
                masked[i + 1] = true
                i += 2
                continue
            }
            if c == 0x60 {
                var end = i
                while end < u.count, u[end] == 0x60 { end += 1 }
                let run = end - i
                var k = end
                var close: Int?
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
