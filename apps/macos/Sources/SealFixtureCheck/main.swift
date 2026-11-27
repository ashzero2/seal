import Foundation
import SealCore

// Runs every case in <repo>/spec/fixtures against SealCore. Exits non-zero on any failure.
// Usage: swift run SealFixtureCheck [path/to/spec/fixtures]

struct TagCase: Decodable { let name: String; let input: String; let tags: [String] }
struct TitleCase: Decodable { let name: String; let input: String; let title: String; let preview: String }
struct TodoCase: Decodable { let name: String; let input: String; let hasTodo: Bool }
struct FixtureFile<Case: Decodable>: Decodable { let cases: [Case] }

func fixturesDirectory() -> URL {
    if CommandLine.arguments.count > 1 { return URL(fileURLWithPath: CommandLine.arguments[1]) }
    // <repo>/apps/macos/Sources/SealFixtureCheck/main.swift -> <repo>/spec/fixtures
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

print("\(total - failures)/\(total) fixture checks passed")
exit(failures == 0 ? 0 : 1)
