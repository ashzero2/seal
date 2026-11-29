package app.seal.editor

// spec/RULES.md section 1, over [start, end) of the document so no line strings are allocated.
internal object Fences {
    private class Open(val char: Char, val length: Int)

    private fun indentEnd(s: String, start: Int, end: Int): Int {
        var i = start
        while (i < end && (s[i] == ' ' || s[i] == '\t')) i++
        return i
    }

    private fun opening(s: String, start: Int, end: Int): Open? {
        val i = indentEnd(s, start, end)
        if (i >= end) return null
        val c = s[i]
        if (c != '`' && c != '~') return null
        var n = 0
        while (i + n < end && s[i + n] == c) n++
        if (n < 3) return null
        if (c == '`') for (k in i + n until end) if (s[k] == '`') return null
        return Open(c, n)
    }

    private fun closes(open: Open, s: String, start: Int, end: Int): Boolean {
        val i = indentEnd(s, start, end)
        var n = 0
        while (i + n < end && s[i + n] == open.char) n++
        if (n < open.length) return false
        for (k in i + n until end) if (s[k] != ' ' && s[k] != '\t' && s[k] != '\r') return false
        return true
    }

    fun roles(s: String, starts: IntArray): Array<FenceRole> {
        val out = Array(starts.size) { FenceRole.NONE }
        var open: Open? = null
        for (i in starts.indices) {
            val a = starts[i]
            val b = if (i + 1 < starts.size) starts[i + 1] - 1 else s.length
            val f = open
            if (f != null) {
                if (closes(f, s, a, b)) {
                    out[i] = FenceRole.CLOSE
                    open = null
                } else {
                    out[i] = FenceRole.CODE
                }
            } else {
                open = opening(s, a, b)
                if (open != null) out[i] = FenceRole.OPEN
            }
        }
        return out
    }
}
