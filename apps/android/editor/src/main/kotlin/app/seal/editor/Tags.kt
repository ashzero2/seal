package app.seal.editor

import kotlin.math.max

// spec/RULES.md section 1, on UTF-16 offsets (the Swift core uses scalars; fine for the spike).
internal object Tags {
    private const val TRAIL = ".,;:!?)]}'\""

    class Match(val start: Int, val end: Int, val path: String)

    private fun isSpace(c: Char) = Character.isWhitespace(c) || c == ' '

    fun scan(line: String): List<Match> {
        val b = blankCode(line)
        val n = b.size
        val out = ArrayList<Match>()
        var i = 0
        while (i < n) {
            if (!(b[i] == '#' && (i == 0 || isSpace(b[i - 1])) && i + 1 < n && !isSpace(b[i + 1]) && b[i + 1] != '#')) {
                i++
                continue
            }
            var text: String? = null
            var end = 0
            var j = i + 1
            while (true) {
                var k = -1
                for (x in j until n) if (b[x] == '#') { k = x; break }
                if (k < 0) break
                if (!isSpace(b[k - 1]) && (k + 1 == n || isSpace(b[k + 1]) || TRAIL.indexOf(b[k + 1]) >= 0)) {
                    val candidate = String(b, i + 1, k - i - 1)
                    if (candidate.contains(' ') && !candidate.contains('#')) {
                        text = candidate
                        end = k + 1
                    }
                    break
                }
                j = k + 1
            }
            if (text == null) {
                var k = i + 1
                while (k < n && !isSpace(b[k]) && b[k] != '#') k++
                var len = k - i - 1
                while (len > 0 && (TRAIL.indexOf(b[i + len]) >= 0 || b[i + len] == '/')) len--
                text = String(b, i + 1, len)
                end = i + 1 + len
            }
            if (isValid(text)) out.add(Match(i, end, text))
            i = max(end, i + 1)
        }
        return out
    }

    private fun isValid(t: String): Boolean {
        if (t.isEmpty()) return false
        if (t.split('/').any { it.isEmpty() }) return false
        return !t.all { it in '0'..'9' }
    }

    private fun blankCode(line: String): CharArray {
        val out = line.toCharArray()
        var i = 0
        while (i < line.length) {
            if (line[i] != '`') { i++; continue }
            var runEnd = i
            while (runEnd < line.length && line[runEnd] == '`') runEnd++
            val run = runEnd - i
            var k = runEnd
            var closeEnd = -1
            while (k < line.length) {
                if (line[k] == '`') {
                    var e = k
                    while (e < line.length && line[e] == '`') e++
                    if (e - k == run) { closeEnd = e; break }
                    k = e
                } else {
                    k++
                }
            }
            if (closeEnd >= 0 && closeEnd - run > runEnd) {
                for (x in i until closeEnd) out[x] = ' '
                i = closeEnd
            } else {
                i = runEnd
            }
        }
        return out
    }
}
