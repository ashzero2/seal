import Foundation
import SealCore

// Usage: swift run SealFixtureCheck [path/to/spec/fixtures]; exits non-zero on any failure.

struct TagCase: Decodable { let name: String; let input: String; let tags: [String] }
struct TitleCase: Decodable { let name: String; let input: String; let title: String; let preview: String }
struct TodoCase: Decodable { let name: String; let input: String; let hasTodo: Bool }
struct FormatCase: Decodable {
    struct Result: Decodable { let text: String; let selection: [Int] }
    let name: String; let text: String; let selection: [Int]; let command: String; let result: Result?
}
struct MergeCase: Decodable {
    let name: String; let base: String; let local: String; let remote: String; let merged: String?
}
struct FlagCase: Decodable { let name: String; let base: Bool?; let local: Bool; let remote: Bool; let merged: Bool }
struct FixtureFile<Case: Decodable>: Decodable { let cases: [Case] }

func fixturesDirectory() -> URL {
    if CommandLine.arguments.count > 1 { return URL(fileURLWithPath: CommandLine.arguments[1]) }
    // Resolved from this source file, not the cwd, so `swift run` works from any directory.
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { url.deleteLastPathComponent() }
    return url.appendingPathComponent("spec/fixtures")
}

func load<Case: Decodable>(_ file: String, as _: Case.Type) -> [Case] {
    let url = fixturesDirectory().appendingPathComponent(file)
    do {
        let cases = try JSONDecoder().decode(FixtureFile<Case>.self, from: Data(contentsOf: url)).cases
        if cases.isEmpty { fail("no cases in \(url.path)") }
        return cases
    } catch {
        fail("cannot load \(url.path): \(error)")
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(2)
}

var failures = 0
var total = 0

@MainActor
func check<T: Equatable>(_ kind: String, _ name: String, got: T, want: T) {
    total += 1
    if got != want {
        failures += 1
        print("FAIL \(kind): \(name)\n  got:  \(got)\n  want: \(want)")
    }
}

for c in load("tags.json", as: TagCase.self) {
    check("tags", c.name, got: TextRules.tags(in: c.input), want: c.tags)
}
for c in load("title.json", as: TitleCase.self) {
    check("title", c.name, got: TextRules.title(of: c.input), want: c.title)
    check("preview", c.name, got: TextRules.preview(of: c.input), want: c.preview)
}

for c in load("todo.json", as: TodoCase.self) {
    check("todo", c.name, got: TextRules.hasOpenTodo(in: c.input), want: c.hasTodo)
}

for c in load("merge.json", as: MergeCase.self) {
    check("merge", c.name, got: TextMerge.merge(base: c.base, local: c.local, remote: c.remote), want: c.merged)
}
for c in load("flags.json", as: FlagCase.self) {
    check("flags", c.name, got: FlagMerge.merge(base: c.base, local: c.local, remote: c.remote), want: c.merged)
}

// MARK: Formatting commands

func command(_ name: String) -> FormatCommand? {
    if name.hasPrefix("heading:"), let n = Int(name.dropFirst(8)) { return .heading(n) }
    switch name {
    case "bold": return .bold
    case "italic": return .italic
    case "strikethrough": return .strikethrough
    case "highlight": return .highlight
    case "code": return .code
    case "link": return .link
    case "bullet": return .bulletList
    case "numbered": return .numberedList
    case "todo": return .todoList
    case "quote": return .quote
    case "indent": return .indent
    case "outdent": return .outdent
    default: return nil
    }
}

for c in load("format.json", as: FormatCase.self) {
    guard let cmd = command(c.command) else {
        check("format", c.name, got: "unknown command \(c.command)", want: ""); continue
    }
    let sel = NSRange(location: c.selection[0], length: c.selection[1])
    let edit = TextFormat.edit(for: cmd, in: c.text, selection: sel)
    if let want = c.result {
        guard let edit else { check("format", c.name, got: "nil", want: want.text); continue }
        let got = (c.text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
        check("format", c.name + " (text)", got: got, want: want.text)
        check(
            "format", c.name + " (selection)", got: [edit.selection.location, edit.selection.length],
            want: want.selection)
    } else {
        check("format", c.name, got: edit == nil, want: true)
    }
}

// MARK: Merge properties (randomised): the guarantees the sync engine relies on.

do {
    struct Rng {
        var s: UInt64
        mutating func next() -> Int {
            s &+= 0x9E37_79B9_7F4A_7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Int((z ^ (z >> 31)) >> 1)
        }
        mutating func below(_ n: Int) -> Int { next() % n }
    }
    var rng = Rng(s: 7)
    let vocab = ["alpha", "beta", "gamma", "delta", "#tag", "- [ ]", "**b**", "x", "héllo", "🌍"]

    func randomText(_ rng: inout Rng, words: Int) -> String {
        var s = ""
        for i in 0..<words {
            s += vocab[rng.below(vocab.count)]
            s += (i % 9 == 8) ? "\n" : " "
        }
        return s
    }
    func replaceWord(_ text: String, at i: Int, with w: String) -> String {
        var parts = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        parts[i] = w
        return parts.joined(separator: " ")
    }

    for round in 0..<400 {
        let base = randomText(&rng, words: 30 + rng.below(60))
        let words = base.split(separator: " ", omittingEmptySubsequences: false).count
        let name = "round \(round)"

        // Identity laws.
        let edited = replaceWord(base, at: rng.below(words), with: "EDIT")
        check(
            "merge-law", "\(name): local-only edit is kept",
            got: TextMerge.merge(base: base, local: edited, remote: base), want: edited)
        check(
            "merge-law", "\(name): remote-only edit is kept",
            got: TextMerge.merge(base: base, local: base, remote: edited), want: edited)
        check(
            "merge-law", "\(name): identical edits agree",
            got: TextMerge.merge(base: base, local: edited, remote: edited), want: edited)

        // Two edits at least 3 words apart never conflict, and the result contains both.
        let i = rng.below(words)
        let j = rng.below(words)
        if abs(i - j) >= 3 {
            let a = replaceWord(base, at: i, with: "LOCAL")
            let b = replaceWord(base, at: j, with: "REMOTE")
            let want = replaceWord(replaceWord(base, at: i, with: "LOCAL"), at: j, with: "REMOTE")
            check(
                "merge-law", "\(name): distant edits merge (\(i),\(j))",
                got: TextMerge.merge(base: base, local: a, remote: b), want: want)
            check(
                "merge-law", "\(name): distant edits merge symmetrically",
                got: TextMerge.merge(base: base, local: b, remote: a), want: want)
        }

        // Two different edits of the SAME word are always a conflict, never a silent pick.
        let k = rng.below(words)
        let x = replaceWord(base, at: k, with: "ONE")
        let y = replaceWord(base, at: k, with: "TWO")
        let m = TextMerge.merge(base: base, local: x, remote: y)
        check("merge-law", "\(name): same-word conflict is reported", got: m == nil, want: true)
    }
}

print("\(total - failures)/\(total) fixture checks passed")
exit(failures == 0 ? 0 : 1)
