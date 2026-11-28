import Foundation

/// Three-way text merge for note bodies. Implements `spec/RULES.md` section 5.
///
/// Texts are split into tokens (words, whitespace runs, newlines) and compared with a Myers diff,
/// so two devices editing different words of the same paragraph merge cleanly. Whenever the two
/// sides touch the same region the merge returns `nil` and the caller keeps both versions (a
/// "Conflicted copy"). It never guesses and never drops text.
public enum TextMerge {
    /// - Returns: the merged text, or `nil` if the edits overlap or touch (or the texts are too
    ///   different to diff within `maxEdits`).
    public static func merge(base: String, local: String, remote: String, maxEdits: Int = 1000) -> String? {
        if local == remote { return local }
        if local == base { return remote }
        if remote == base { return local }

        // Intern tokens as integers so comparisons are cheap.
        var ids: [Substring: Int] = [:]
        func tokens(_ s: String) -> (ids: [Int], text: [Substring]) {
            let parts = tokenize(s)
            var out: [Int] = []
            out.reserveCapacity(parts.count)
            for part in parts {
                if let id = ids[part] {
                    out.append(id)
                } else {
                    let id = ids.count
                    ids[part] = id
                    out.append(id)
                }
            }
            return (out, parts)
        }
        let o = tokens(base), a = tokens(local), b = tokens(remote)
        guard o.ids.count + max(a.ids.count, b.ids.count) <= 400_000 else { return nil }

        guard let hunksA = diff(o.ids, a.ids, maxEdits: maxEdits),
            let hunksB = diff(o.ids, b.ids, maxEdits: maxEdits)
        else { return nil }

        var out: [Substring] = []
        var pos = 0  // position in base
        var ia = 0, ib = 0

        while ia < hunksA.count || ib < hunksB.count {
            // Start a group with the earliest remaining hunk, then absorb every hunk (from either
            // side) that overlaps or touches the group so far.
            var lo: Int, hi: Int
            var groupA: [Hunk] = [], groupB: [Hunk] = []
            if ib >= hunksB.count || (ia < hunksA.count && hunksA[ia].oLo <= hunksB[ib].oLo) {
                lo = hunksA[ia].oLo; hi = hunksA[ia].oHi; groupA.append(hunksA[ia]); ia += 1
            } else {
                lo = hunksB[ib].oLo; hi = hunksB[ib].oHi; groupB.append(hunksB[ib]); ib += 1
            }
            var grew = true
            while grew {
                grew = false
                if ia < hunksA.count, hunksA[ia].oLo <= hi {
                    hi = max(hi, hunksA[ia].oHi); groupA.append(hunksA[ia]); ia += 1; grew = true
                }
                if ib < hunksB.count, hunksB[ib].oLo <= hi {
                    hi = max(hi, hunksB[ib].oHi); groupB.append(hunksB[ib]); ib += 1; grew = true
                }
            }

            out.append(contentsOf: o.text[pos..<lo])
            if groupB.isEmpty {
                out.append(contentsOf: apply(groupA, to: o.text, in: lo..<hi, replacement: a.text))
            } else if groupA.isEmpty {
                out.append(contentsOf: apply(groupB, to: o.text, in: lo..<hi, replacement: b.text))
            } else {
                // Both sides changed this region: fine only if they changed it identically.
                let ta = apply(groupA, to: o.text, in: lo..<hi, replacement: a.text)
                let tb = apply(groupB, to: o.text, in: lo..<hi, replacement: b.text)
                guard ta == tb else { return nil }
                out.append(contentsOf: ta)
            }
            pos = hi
        }
        out.append(contentsOf: o.text[pos...])
        return out.joined()
    }

    // MARK: Tokenizing

    /// Splits into newline tokens (`\n`, `\r\n`, `\r`), runs of other whitespace, and runs of
    /// non-whitespace. Concatenating the tokens reproduces the input exactly.
    static func tokenize(_ s: String) -> [Substring] {
        enum Kind { case newline, space, word }
        func kind(_ c: Character) -> Kind { c.isNewline ? .newline : (c.isWhitespace ? .space : .word) }

        var tokens: [Substring] = []
        var start = s.startIndex
        var current: Kind?
        var i = s.startIndex
        while i < s.endIndex {
            let k = kind(s[i])
            if let c = current, c == k, k != .newline {
                // extend run
            } else {
                if current != nil { tokens.append(s[start..<i]) }
                start = i
                current = k
            }
            i = s.index(after: i)
        }
        if current != nil { tokens.append(s[start..<s.endIndex]) }
        return tokens
    }

    // MARK: Diff

    /// Replace `base[oLo..<oHi]` with `new[nLo..<nHi]`.
    struct Hunk {
        var oLo: Int, oHi: Int
        var nLo: Int, nHi: Int
    }

    private static func apply(_ hunks: [Hunk], to base: [Substring], in range: Range<Int>, replacement new: [Substring])
        -> [Substring]
    {
        var out: [Substring] = []
        var pos = range.lowerBound
        for h in hunks {
            out.append(contentsOf: base[pos..<h.oLo])
            out.append(contentsOf: new[h.nLo..<h.nHi])
            pos = h.oHi
        }
        out.append(contentsOf: base[pos..<range.upperBound])
        return out
    }

    private enum Op { case keep, del, ins }

    /// Minimal edit script as hunks (Myers O(ND)). Common prefix and suffix are trimmed first, which
    /// makes the usual case (a small local edit) nearly free. Returns nil if more than `maxEdits`
    /// edits are needed.
    static func diff(_ o: [Int], _ n: [Int], maxEdits: Int) -> [Hunk]? {
        var prefix = 0
        while prefix < o.count, prefix < n.count, o[prefix] == n[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < o.count - prefix, suffix < n.count - prefix, o[o.count - 1 - suffix] == n[n.count - 1 - suffix] {
            suffix += 1
        }
        let a = Array(o[prefix..<(o.count - suffix)])
        let b = Array(n[prefix..<(n.count - suffix)])

        if a.isEmpty && b.isEmpty { return [] }
        if a.isEmpty { return [Hunk(oLo: prefix, oHi: prefix, nLo: prefix, nHi: prefix + b.count)] }
        if b.isEmpty { return [Hunk(oLo: prefix, oHi: prefix + a.count, nLo: prefix, nHi: prefix)] }

        let N = a.count, M = b.count
        let maxD = min(N + M, maxEdits)
        let off = maxD + 1
        var v = [Int](repeating: 0, count: 2 * maxD + 3)
        var trace: [[Int]] = []  // trace[d][k + d] = v[k] before round d
        var found = -1

        search: for d in 0...maxD {
            trace.append(Array(v[(off - d)...(off + d)]))
            var k = -d
            while k <= d {
                var x: Int
                if k == -d || (k != d && v[off + k - 1] < v[off + k + 1]) {
                    x = v[off + k + 1]
                } else {
                    x = v[off + k - 1] + 1
                }
                var y = x - k
                while x < N, y < M, a[x] == b[y] { x += 1; y += 1 }
                v[off + k] = x
                if x >= N && y >= M { found = d; break search }
                k += 2
            }
        }
        guard found >= 0 else { return nil }

        // Walk back from (N, M) to recover the edit script.
        var ops: [Op] = []
        var x = N, y = M
        var d = found
        while d > 0 {
            let vd = trace[d]
            let k = x - y
            let down = (k == -d || (k != d && vd[k - 1 + d] < vd[k + 1 + d]))  // insertion step
            let prevK = down ? k + 1 : k - 1
            let prevX = vd[prevK + d]
            let prevY = prevX - prevK
            let editX = down ? prevX : prevX + 1
            let editY = down ? prevY + 1 : prevY
            while x > editX && y > editY { ops.append(.keep); x -= 1; y -= 1 }
            ops.append(down ? .ins : .del)
            x = prevX; y = prevY
            d -= 1
        }
        while x > 0 && y > 0 { ops.append(.keep); x -= 1; y -= 1 }
        ops.reverse()

        var hunks: [Hunk] = []
        var current: Hunk?
        var i = prefix, j = prefix
        for op in ops {
            switch op {
            case .keep:
                if let h = current { hunks.append(h); current = nil }
                i += 1; j += 1
            case .del:
                if current == nil { current = Hunk(oLo: i, oHi: i, nLo: j, nHi: j) }
                current!.oHi += 1; i += 1
            case .ins:
                if current == nil { current = Hunk(oLo: i, oHi: i, nLo: j, nHi: j) }
                current!.nHi += 1; j += 1
            }
        }
        if let h = current { hunks.append(h) }
        return hunks
    }
}
