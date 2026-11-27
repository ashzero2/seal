import Foundation
import GRDB
import SealStore

// Behavioural checks + performance run for SealStore. Exits non-zero on any failure.
// Usage: swift run -c release SealStoreCheck [--no-perf]

var failures = 0
var total = 0

func expect(_ condition: Bool, _ message: @autoclosure () -> String) {
    total += 1
    if !condition { failures += 1; print("FAIL: \(message())") }
}

func expectEqual<T: Equatable>(_ got: T, _ want: T, _ message: String) {
    total += 1
    if got != want { failures += 1; print("FAIL: \(message)\n  got:  \(got)\n  want: \(want)") }
}

func ms(_ block: () throws -> Void) rethrows -> Double {
    let t0 = DispatchTime.now().uptimeNanoseconds
    try block()
    return Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
}

func titles(_ notes: [Note]) -> Set<String> { Set(notes.map(\.title)) }

var utc = Calendar(identifier: .gregorian)
utc.timeZone = TimeZone(identifier: "UTC")!
let now = ISO8601DateFormatter().date(from: "2026-11-27T12:00:00Z")!
let twoDaysAgo = now.addingTimeInterval(-2 * 86_400)

func run() throws {
    // MARK: Smart views, tags, search

    let store = try NoteStore.inMemory()
    func note(_ body: String, updated: Date? = nil, pinned: Bool = false, archived: Bool = false, trashed: Bool = false) -> Note {
        Note(body: body, pinned: pinned, archived: archived, trashed: trashed, createdAt: updated ?? now, updatedAt: updated ?? now)
    }
    let n1 = note("# Alpha\n\n#work/projects/seal ship it\n- [ ] write tests")
    let n2 = note("Beta\n#work/inbox and #Work")
    let n3 = note("Gamma\nuntagged")
    let n4 = note("Delta\n#workshop")
    let n5 = note("Epsilon\n#personal", pinned: true)
    let n6 = note("Zeta\n#work", trashed: true)
    let n7 = note("Eta\n#work", archived: true)
    let n8 = note("Theta\ncafé résumé", updated: twoDaysAgo)
    try store.insert([n1, n2, n3, n4, n5, n6, n7, n8])

    let counts = try store.counts(now: now, calendar: utc)
    expectEqual(counts, SidebarCounts(all: 6, untagged: 2, todo: 1, today: 5, pinned: 1, trash: 1), "sidebar counts")

    func list(_ f: NoteFilter, _ search: String? = nil) throws -> Set<String> {
        titles(try store.notes(in: f, search: search, now: now, calendar: utc))
    }
    expectEqual(try list(.all), ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Theta"], "all excludes trashed and archived")
    expectEqual(try list(.untagged), ["Gamma", "Theta"], "untagged")
    expectEqual(try list(.todo), ["Alpha"], "todo")
    expectEqual(try list(.today), ["Alpha", "Beta", "Gamma", "Delta", "Epsilon"], "today")
    expectEqual(try list(.pinned), ["Epsilon"], "pinned")
    expectEqual(try list(.trash), ["Zeta"], "trash")
    expectEqual(try list(.archive), ["Eta"], "archive")
    expectEqual(try list(.tag("work")), ["Alpha", "Beta"], "tag includes descendants, excludes workshop/trashed/archived")
    expectEqual(try list(.tag("Work/Projects")), ["Alpha"], "tag filter is case-insensitive")
    expectEqual(try list(.tag("work/inbox")), ["Beta"], "nested tag")
    expectEqual(try list(.tag("workshop")), ["Delta"], "prefix-sibling tag")
    expectEqual(try list(.tag("work/pro")), [], "partial segment is not a tag match")
    expectEqual(try store.notes(in: .all, now: now, calendar: utc).first?.title, "Epsilon", "pinned note sorts first")

    let tree = try store.tagTree()
    expectEqual(tree.map(\.id), ["personal", "work", "workshop"], "tag tree roots")
    if let work = tree.first(where: { $0.id == "work" }) {
        expectEqual(work.count, 2, "work count = distinct live notes incl. descendants")
        expectEqual(work.children.map(\.id), ["work/inbox", "work/projects"], "work children")
        expectEqual(work.children.last?.children.map(\.id) ?? [], ["work/projects/seal"], "deeply nested tag")
    } else { expect(false, "work node missing") }

    expectEqual(try list(.all, "alpha"), ["Alpha"], "search whole word")
    expectEqual(try list(.all, "alp"), ["Alpha"], "search prefix")
    expectEqual(try list(.all, "ship tests"), ["Alpha"], "search requires all words")
    expectEqual(try list(.all, "cafe"), ["Theta"], "search ignores diacritics (query)")
    expectEqual(try list(.all, "resume"), ["Theta"], "search ignores diacritics (body)")
    expectEqual(try list(.all, "zeta"), [], "search excludes trashed notes")
    expectEqual(try list(.trash, "zeta"), ["Zeta"], "search within trash")
    expectEqual(try list(.tag("work"), "ship"), ["Alpha"], "search within a tag")
    expectEqual(try list(.all, "   ").count, 6, "blank search is ignored")
    expectEqual(try list(.all, "\"(*").count, 6, "punctuation-only search does not throw")

    // MARK: Edits keep derived data and the FTS index in sync

    let before = try store.note(id: n3.id)!
    let edited = try store.updateBody(id: n3.id, "Gamma now\n#newtag", now: now.addingTimeInterval(60))!
    expectEqual(edited.title, "Gamma now", "title re-derived")
    expect(edited.updatedAt > before.updatedAt && edited.dirty, "edit bumps updatedAt and marks dirty")
    expectEqual(try list(.tag("newtag")), ["Gamma now"], "tags re-derived")
    expectEqual(try list(.untagged), ["Theta"], "untagged re-evaluated")
    expectEqual(try list(.all, "newtag"), ["Gamma now"], "FTS sees new body")
    expectEqual(try list(.all, "untagged"), [], "FTS forgets old body")
    let same = try store.updateBody(id: n3.id, "Gamma now\n#newtag", now: now.addingTimeInterval(3600))!
    expectEqual(same.updatedAt, edited.updatedAt, "unchanged body does not bump updatedAt")

    let pinnedBefore = try store.note(id: n2.id)!.updatedAt
    try store.setPinned(id: n2.id, true)
    expectEqual(try store.note(id: n2.id)!.updatedAt, pinnedBefore, "pinning does not change modified date")
    try store.setPinned(id: n2.id, false)

    try store.trash(id: n1.id, now: now)
    expectEqual(try store.counts(now: now, calendar: utc).all, 5, "trash removes from all")
    expectEqual(try store.tagTree().first(where: { $0.id == "work" })?.count, 1, "trashed note leaves the tag tree")
    try store.restore(id: n1.id)
    expectEqual(try store.counts(now: now, calendar: utc).all, 6, "restore")

    // MARK: Deletion: unsynced rows vanish, synced notes become tombstones

    func rows(_ sql: String, _ id: String) throws -> Int {
        try store.dbWriter.read { db in try Int.fetchOne(db, sql: sql, arguments: [id]) ?? -1 }
    }
    try store.deleteForever(id: n4.id)  // never synced
    expect(try store.note(id: n4.id) == nil, "unsynced note removed outright")
    expectEqual(try rows("SELECT COUNT(*) FROM note_tag WHERE note_id = ?", n4.id), 0, "tags cascade")
    expectEqual(try list(.all, "delta"), [], "FTS entry removed")

    try store.markSynced(id: n5.id, rev: 3, baseBody: n5.body)
    expect(!(try store.note(id: n5.id)!.dirty), "markSynced clears dirty")
    expectEqual(try store.dirtyNotes().count, 7 - 1, "dirty notes (8 inserted - 1 deleted - 1 synced)")
    try store.deleteForever(id: n5.id)
    let tomb = try store.note(id: n5.id)
    expect(tomb?.deleted == true && tomb?.body == "" && tomb?.dirty == true && tomb?.rev == 3, "synced note becomes a tombstone")
    expect(tomb?.baseBody == n5.body, "tombstone keeps base body for the push")
    expectEqual(try rows("SELECT COUNT(*) FROM note_tag WHERE note_id = ?", n5.id), 0, "tombstone has no tags")
    expectEqual(try list(.all, "epsilon"), [], "tombstone not searchable")
    let inAll = try list(.all), inPinned = try list(.pinned)
    expect(!inAll.contains("Epsilon") && !inPinned.contains("Epsilon"), "tombstone hidden from lists")
    expectEqual(try store.updateBody(id: n5.id, "resurrect")?.body, nil, "tombstone cannot be edited")

    try store.emptyTrash()
    expect(try store.note(id: n6.id) == nil, "emptyTrash removes trashed notes")

    // MARK: Persistence across reopen (WAL file)

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("seal-store-check-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let path = dir.appendingPathComponent("seal.db").path
    var savedID = ""
    do {
        let s = try NoteStore.open(at: path)
        savedID = try s.createNote(body: "Persisted\n#disk/test").id
    }
    let reopened = try NoteStore.open(at: path)
    expectEqual(try reopened.note(id: savedID)?.title, "Persisted", "note survives reopen")
    expectEqual(try reopened.notes(search: "persisted").count, 1, "FTS survives reopen")
    expectEqual(try reopened.tagTree().map(\.id), ["disk"], "tags survive reopen")

    // MARK: Observation

    let obs = try NoteStore.inMemory()
    var seen: [Int] = []
    let cancellable = obs.observeNotes(in: .all).start(
        in: obs.dbWriter, scheduling: .immediate, onError: { _ in }, onChange: { seen.append($0.count) })
    try obs.createNote(body: "one")
    try obs.createNote(body: "two")
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))  // let GRDB deliver on the main queue
    cancellable.cancel()
    expect(seen.last == 2 && seen.first == 0, "observation delivers initial value and changes: \(seen)")
}

// MARK: Performance (budgets from docs/PLAN.md: search < 50 ms on 10k notes)

func perf() throws {
    struct Rng { var s: UInt64; mutating func next() -> UInt64 { s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9; z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31) } }
    var rng = Rng(s: 42)
    let vocab = "note tag sync server editor markdown folder search offline native glass sidebar list preview pin trash draft quick bright simple careful small steady local fast clean plain shared merge change revision cursor token write read type render layout frame glyph paragraph heading quote bullet checkbox link image table fold".split(separator: " ").map(String.init)
    let roots = (0..<20).map { "area\($0)" }
    func tag() -> String {
        let r = roots[Int(rng.next() % 20)]
        return rng.next() % 2 == 0 ? "#\(r)" : "#\(r)/sub\(rng.next() % 10)/leaf\(rng.next() % 5)"
    }
    func word() -> String { vocab[Int(rng.next() % UInt64(vocab.count))] }

    let n = 10_000
    var notes: [Note] = []
    notes.reserveCapacity(n)
    for i in 0..<n {
        var body = "# Note \(i) \(word()) \(word())\n\n"
        for _ in 0..<3 { body += (0..<30).map { _ in word() }.joined(separator: " ") + ".\n\n" }
        body += "\(tag()) \(tag())\n"
        if i % 10 == 0 { body += "- [ ] \(word()) \(word())\n" }
        let t = now.addingTimeInterval(-Double(rng.next() % 86_400 * 30))
        notes.append(Note(body: body, pinned: i % 200 == 0, trashed: i % 50 == 0, createdAt: t, updatedAt: t))
    }
    let store = try NoteStore.inMemory()
    let insertMs = try ms { try store.insert(notes) }
    print(String(format: "perf: insert 10,000 notes (derive + tags + FTS): %.0f ms", insertMs))

    func avg(_ label: String, runs: Int = 30, budget: Double? = nil, _ block: () throws -> Void) throws {
        try block()  // warm up
        var samples: [Double] = []
        for _ in 0..<runs { samples.append(try ms(block)) }
        samples.sort()
        let line = String(format: "perf: %@: avg %.2f ms, p95 %.2f ms", label, samples.reduce(0, +) / Double(runs), samples[Int(Double(runs) * 0.95)])
        print(line + (budget.map { samples[Int(Double(runs) * 0.95)] <= $0 ? "  [within \(Int($0)) ms budget]" : "  [OVER \(Int($0)) ms budget]" } ?? ""))
        if let budget { expect(samples[Int(Double(runs) * 0.95)] <= budget, "\(label) p95 within \(budget) ms") }
    }
    try avg("search 'merge cursor' (2 words)", budget: 50) { _ = try store.notes(search: "merge cursor", limit: 100) }
    try avg("search 'ren' (3-letter prefix)", budget: 50) { _ = try store.notes(search: "ren", limit: 100) }
    try avg("search inside a tag", budget: 50) { _ = try store.notes(in: .tag("area3"), search: "layout", limit: 100) }
    try avg("list: all, first 200") { _ = try store.notes(in: .all, limit: 200) }
    try avg("list: all, every row (no limit)", runs: 10) { _ = try store.notes(in: .all) }
    try avg("list: tag area3 (with descendants)") { _ = try store.notes(in: .tag("area3"), limit: 200) }
    try avg("list: todo") { _ = try store.notes(in: .todo, limit: 200) }
    try avg("sidebar counts") { _ = try store.counts(now: now, calendar: utc) }
    try avg("tag tree") { _ = try store.tagTree() }
    var edits = 0
    let target = try store.notes(in: .all, limit: 1)[0]
    try avg("autosave: updateBody on one note", runs: 100) {
        edits += 1
        _ = try store.updateBody(id: target.id, target.body + " x\(edits)", now: now)
    }
}

do {
    try run()
    if !CommandLine.arguments.contains("--no-perf") { try perf() }
} catch {
    print("error: \(error)")
    exit(2)
}
print("\(total - failures)/\(total) store checks passed")
exit(failures == 0 ? 0 : 1)
