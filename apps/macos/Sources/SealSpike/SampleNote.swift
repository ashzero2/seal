import Foundation

/// A deterministic ~5k-word markdown note: a hand-written showcase on top (everything the styler
/// supports, visible in the first screen), then generated filler to reach the size budget.
enum SampleNote {
    static let typingTargetMarker = "Typing target:"

    static let showcase = """
        Behaviour SDLC wiring

        #desk/AI-SDLC/behaviour

        - usecase -> plan -> design
        - For a new behaviour
          - usecase
          - plan
          - design
          - Implementation
            - bc - properties, constants, events, ehandler
          - verify
            - lint rule - properties jsconschema, default value in propers not in code
        - [ ] sss
        - [x] sssss

        ## Comments
        - A class diagram for domain ?
        - proper LLD and HLD for usecase, visual representation for all in design doc
        - smaller chunks for proper implementation - for reveiw clarity, and long enough to wrap onto a second line so the hanging indent can be checked
        1. numbered
        2. numbered again

        A **bold** claim, some *italic*, ~~strike~~, ==highlight==, `inline code` and a [link](https://example.com), tagged #spike/editor and #multi word tag# for good measure.

        > Ship the smallest thing that feels great. A quote with *emphasis*.

        ```swift
        let x = 1 // #notatag
        let y = x + 1
        ```

        \(typingTargetMarker) type here, ending the line with a #tag

        """

    static func make(minimumWords: Int = 5000) -> String {
        var rng = SplitMix(seed: 0x5EA1)
        var out = showcase + "\n"
        var words = out.split(whereSeparator: \.isWhitespace).count
        var section = 1
        while words < minimumWords {
            var block = "## Section \(section)\n\n"
            section += 1
            for _ in 0..<(2 + Int(rng.next() % 3)) {
                block += paragraph(&rng) + "\n\n"
                if rng.next() % 4 == 0 {
                    block +=
                        (0..<(3 + Int(rng.next() % 3))).map { _ in "- \(sentence(&rng, words: 6 + Int(rng.next() % 8)))"
                        }.joined(separator: "\n") + "\n\n"
                }
                if rng.next() % 9 == 0 {
                    block += "```\n\(sentence(&rng, words: 8)) #inside/code\n```\n\n"
                }
                if rng.next() % 7 == 0 {
                    block += "- [ ] \(sentence(&rng, words: 5))\n- [x] \(sentence(&rng, words: 5))\n\n"
                }
            }
            out += block
            words += block.split(whereSeparator: \.isWhitespace).count
        }
        return out
    }

    // MARK: Generation

    private static let vocabulary =
        ("note tag sync server editor markdown folder search offline native glass sidebar list preview pin trash draft "
        + "quick bright simple careful small steady local fast clean plain shared merge change revision cursor token "
        + "write read type render layout frame glyph paragraph heading quote bullet checkbox link image table fold")
        .split(separator: " ").map(String.init)

    private static let tags = [
        "#work/projects/seal", "#ideas", "#reading/books", "#todo", "#personal/health", "#multi word tag#",
    ]

    private static func sentence(_ rng: inout SplitMix, words n: Int) -> String {
        var parts: [String] = []
        for i in 0..<n {
            var w = vocabulary[Int(rng.next() % UInt64(vocabulary.count))]
            if i > 0, rng.next() % 14 == 0 {
                w = "**\(w)**"
            } else if i > 0, rng.next() % 16 == 0 {
                w = "*\(w)*"
            } else if i > 0, rng.next() % 22 == 0 {
                w = "`\(w)`"
            } else if i > 0, rng.next() % 30 == 0 {
                w = "==\(w)=="
            } else if i > 0, rng.next() % 26 == 0 {
                w = tags[Int(rng.next() % UInt64(tags.count))]
            }
            parts.append(w)
        }
        let s = parts.joined(separator: " ")
        return s.prefix(1).uppercased() + s.dropFirst() + "."
    }

    private static func paragraph(_ rng: inout SplitMix) -> String {
        (0..<(3 + Int(rng.next() % 3))).map { _ in sentence(&rng, words: 8 + Int(rng.next() % 12)) }.joined(
            separator: " ")
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
