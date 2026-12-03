package app.shuin.spike

// Same deterministic ~5k-word note as apps/macos/Sources/ShuinSpike/SampleNote.swift.
object SampleNote {
    const val TYPING_TARGET = "Typing target:"

    private val showcase = """
        |Behaviour SDLC wiring
        |
        |#desk/AI-SDLC/behaviour
        |
        |- usecase -> plan -> design
        |- For a new behaviour
        |  - usecase
        |  - plan
        |  - design
        |  - Implementation
        |    - bc - properties, constants, events, ehandler
        |  - verify
        |    - lint rule - properties jsconschema, default value in propers not in code
        |- [ ] sss
        |- [x] sssss
        |
        |## Comments
        |- A class diagram for domain ?
        |- proper LLD and HLD for usecase, visual representation for all in design doc
        |- smaller chunks for proper implementation - for reveiw clarity, and long enough to wrap onto a second line so the hanging indent can be checked
        |1. numbered
        |2. numbered again
        |
        |A **bold** claim, some *italic*, ~~strike~~, ==highlight==, `inline code` and a [link](https://example.com), tagged #spike/editor and #multi word tag# for good measure.
        |
        |> Ship the smallest thing that feels great. A quote with *emphasis*.
        |
        |```swift
        |let x = 1 // #notatag
        |let y = x + 1
        |```
        |
        |$TYPING_TARGET type here, ending the line with a #tag
        |
    """.trimMargin() + "\n"

    private val vocabulary = (
        "note tag sync server editor markdown folder search offline native glass sidebar list preview pin trash draft " +
            "quick bright simple careful small steady local fast clean plain shared merge change revision cursor token " +
            "write read type render layout frame glyph paragraph heading quote bullet checkbox link image table fold"
        ).split(" ")

    private val tags = listOf(
        "#work/projects/shuin", "#ideas", "#reading/books", "#todo", "#personal/health", "#multi word tag#",
    )

    fun make(minimumWords: Int = 5000): String {
        val rng = SplitMix(0x5EA1uL)
        val out = StringBuilder(showcase).append("\n")
        var words = countWords(out)
        var section = 1
        while (words < minimumWords) {
            val block = StringBuilder("## Section ${section++}\n\n")
            repeat(2 + (rng.next() % 3uL).toInt()) {
                block.append(paragraph(rng)).append("\n\n")
                if (rng.next() % 4uL == 0uL) {
                    val n = 3 + (rng.next() % 3uL).toInt()
                    block.append((0 until n).joinToString("\n") { "- " + sentence(rng, 6 + (rng.next() % 8uL).toInt()) })
                    block.append("\n\n")
                }
                if (rng.next() % 9uL == 0uL) block.append("```\n${sentence(rng, 8)} #inside/code\n```\n\n")
                if (rng.next() % 7uL == 0uL) {
                    block.append("- [ ] ${sentence(rng, 5)}\n- [x] ${sentence(rng, 5)}\n\n")
                }
            }
            out.append(block)
            words += countWords(block)
        }
        return out.toString()
    }

    private fun countWords(s: CharSequence) = s.split(Regex("\\s+")).count { it.isNotEmpty() }

    private fun sentence(rng: SplitMix, n: Int): String {
        val parts = ArrayList<String>()
        for (i in 0 until n) {
            var w = vocabulary[(rng.next() % vocabulary.size.toULong()).toInt()]
            if (i > 0 && rng.next() % 14uL == 0uL) {
                w = "**$w**"
            } else if (i > 0 && rng.next() % 16uL == 0uL) {
                w = "*$w*"
            } else if (i > 0 && rng.next() % 22uL == 0uL) {
                w = "`$w`"
            } else if (i > 0 && rng.next() % 30uL == 0uL) {
                w = "==$w=="
            } else if (i > 0 && rng.next() % 26uL == 0uL) {
                w = tags[(rng.next() % tags.size.toULong()).toInt()]
            }
            parts.add(w)
        }
        val s = parts.joinToString(" ")
        return s.substring(0, 1).uppercase() + s.substring(1) + "."
    }

    private fun paragraph(rng: SplitMix): String {
        val n = 3 + (rng.next() % 3uL).toInt()
        return (0 until n).joinToString(" ") { sentence(rng, 8 + (rng.next() % 12uL).toInt()) }
    }
}

class SplitMix(private var state: ULong) {
    fun next(): ULong {
        state += 0x9E3779B97F4A7C15uL
        var z = state
        z = (z xor (z shr 30)) * 0xBF58476D1CE4E5B9uL
        z = (z xor (z shr 27)) * 0x94D049BB133111EBuL
        return z xor (z shr 31)
    }
}
