import Foundation
import GRDB
import ShuinStore

// Usage: swift run -c release ShuinStoreCheck [--no-perf]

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
    func note(_ body: String, updated: Date? = nil, pinned: Bool = false, archived: Bool = false, trashed: Bool = false)
        -> Note
    {
        Note(
            body: body, pinned: pinned, archived: archived, trashed: trashed, createdAt: updated ?? now,
            updatedAt: updated ?? now)
    }
    let n1 = note("# Alpha\n\n#work/projects/shuin ship it\n- [ ] write tests")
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
    expectEqual(
        try list(.all), ["Alpha", "Beta", "Gamma", "Delta", "Epsilon", "Theta"], "all excludes trashed and archived")
    expectEqual(try list(.untagged), ["Gamma", "Theta"], "untagged")
    expectEqual(try list(.todo), ["Alpha"], "todo")
    expectEqual(try list(.today), ["Alpha", "Beta", "Gamma", "Delta", "Epsilon"], "today")
    expectEqual(try list(.pinned), ["Epsilon"], "pinned")
    expectEqual(try list(.trash), ["Zeta"], "trash")
    expectEqual(try list(.archive), ["Eta"], "archive")
    expectEqual(
        try list(.tag("work")), ["Alpha", "Beta"], "tag includes descendants, excludes workshop/trashed/archived")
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
        expectEqual(work.children.last?.children.map(\.id) ?? [], ["work/projects/shuin"], "deeply nested tag")
    } else {
        expect(false, "work node missing")
    }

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
    try store.deleteForever(id: n4.id)
    expect(try store.note(id: n4.id) == nil, "unsynced note removed outright")
    expectEqual(try rows("SELECT COUNT(*) FROM note_tag WHERE note_id = ?", n4.id), 0, "tags cascade")
    expectEqual(try list(.all, "delta"), [], "FTS entry removed")

    try store.markSynced(id: n5.id, rev: 3, baseBody: n5.body)
    expect(!(try store.note(id: n5.id)!.dirty), "markSynced clears dirty")
    expectEqual(try store.dirtyNotes().count, 7 - 1, "dirty notes (8 inserted - 1 deleted - 1 synced)")
    try store.deleteForever(id: n5.id)
    let tomb = try store.note(id: n5.id)
    expect(
        tomb?.deleted == true && tomb?.body == "" && tomb?.dirty == true && tomb?.rev == 3,
        "synced note becomes a tombstone")
    expect(tomb?.baseBody == n5.body, "tombstone keeps base body for the push")
    expectEqual(try rows("SELECT COUNT(*) FROM note_tag WHERE note_id = ?", n5.id), 0, "tombstone has no tags")
    expectEqual(try list(.all, "epsilon"), [], "tombstone not searchable")
    let inAll = try list(.all), inPinned = try list(.pinned)
    expect(!inAll.contains("Epsilon") && !inPinned.contains("Epsilon"), "tombstone hidden from lists")
    expectEqual(try store.updateBody(id: n5.id, "resurrect")?.body, nil, "tombstone cannot be edited")

    try store.emptyTrash()
    expect(try store.note(id: n6.id) == nil, "emptyTrash removes trashed notes")

    // MARK: Trash auto-empty and export

    let shelf = try NoteStore.inMemory()
    let exportT0 = Date()
    let old = try shelf.createNote(body: "Old\nbody one", now: exportT0)
    let recent = try shelf.createNote(body: "Recent", now: exportT0.addingTimeInterval(1))
    let kept = try shelf.createNote(body: "Old", now: exportT0.addingTimeInterval(2))
    try shelf.trash(id: old.id, now: Date().addingTimeInterval(-40 * 86_400))
    try shelf.trash(id: recent.id, now: Date().addingTimeInterval(-5 * 86_400))
    expectEqual(
        try shelf.exportNotes(), [ExportedNote(fileName: "Old.md", body: "Old")], "export skips Trash")
    expectEqual(try shelf.purgeTrash(trashedBefore: Date().addingTimeInterval(-30 * 86_400)), 1, "purge count")
    expect(try shelf.note(id: old.id) == nil, "purge removes notes trashed before the cutoff")
    expect(try shelf.note(id: recent.id)?.trashed == true, "purge keeps recently trashed notes")
    try shelf.restore(id: recent.id)
    _ = try shelf.createNote(body: "old", now: exportT0.addingTimeInterval(3))
    expectEqual(
        try shelf.exportNotes().map(\.fileName), ["Recent.md", "Old.md", "old 2.md"],
        "export names follow RULES.md section 7 in creation order")
    expect(kept.title == "Old", "export fixture note has its title")

    // MARK: Persistence across reopen (WAL file)

    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("shuin-store-check-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    let path = dir.appendingPathComponent("shuin.db").path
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

// MARK: Renaming and deleting tags

func tagEdits() throws {
    let store = try NoteStore.inMemory()
    let a = Note(body: "A\n#work/a x", createdAt: twoDaysAgo, updatedAt: twoDaysAgo)
    let b = Note(body: "B\n#Work", createdAt: now, updatedAt: now)
    let c = Note(body: "C\n#work", trashed: true, createdAt: now, updatedAt: now)
    let d = Note(body: "D\n#workshop", createdAt: now, updatedAt: now)
    let e = Note(body: "E\n```\n#work\n```", createdAt: now, updatedAt: now)
    try store.insert([a, b, c, d, e])
    try store.markSynced(id: a.id, rev: 1, baseBody: a.body)

    expectEqual(try store.renameTag("work", to: "a#b"), 0, "an invalid name renames nothing")
    expectEqual(try store.renameTag("work", to: "job"), 3, "rename rewrites tagged notes, Trash included")
    expectEqual(try store.note(id: a.id)?.body, "A\n#job/a x", "subtags follow the rename")
    expectEqual(try store.note(id: c.id)?.body, "C\n#job", "a trashed note is renamed too")
    expectEqual(try store.note(id: e.id)?.body, "E\n```\n#work\n```", "code is left alone")
    expectEqual(try store.note(id: a.id)?.updatedAt, twoDaysAgo, "a rename keeps the modified date")
    expectEqual(try store.note(id: a.id)?.dirty, true, "a renamed note is queued for sync")
    expectEqual(try store.tagTree().map(\.id), ["job", "workshop"], "the tag tree follows the rename")
    expectEqual(try store.tagTree().first?.children.map(\.id), ["job/a"], "subtags move under the new name")

    expectEqual(try store.deleteTag("job"), 3, "delete rewrites tagged notes")
    expectEqual(try store.note(id: a.id)?.body, "A\nx", "delete keeps the note's other text")
    expectEqual(try store.note(id: b.id)?.body, "B", "delete drops a tag-only line")
    expectEqual(try store.tagTree().map(\.id), ["workshop"], "a deleted tag leaves the tree")
    expectEqual(try store.notes(in: .all).count, 4, "deleting a tag keeps its notes")
}

// MARK: Sync rules (no rule may lose an edit)

func syncRules() throws {
    func fresh() throws -> NoteStore { try NoteStore.inMemory() }
    func remote(
        _ id: String, _ body: String, rev: Int, deleted: Bool = false, pinned: Bool = false, archived: Bool = false,
        trashed: Bool = false
    ) -> RemoteNote {
        RemoteNote(
            id: id, body: body, pinned: pinned, archived: archived, trashed: trashed, deleted: deleted, createdAt: now,
            updatedAt: now.addingTimeInterval(Double(rev)), rev: rev)
    }
    func synced(_ s: NoteStore, _ id: String, _ body: String) throws {
        var n = Note(id: id, body: body, createdAt: now, updatedAt: now)
        n.dirty = true
        try s.insert([n])
        try s.markSynced(id: id, rev: 1, baseBody: body)
    }
    let id = "aaaaaaaa-0000-4000-8000-000000000001"

    do {
        let s = try fresh()
        let r = try s.applyRemote([remote(id, "# Hi\n#sync/tag ship it", rev: 3)], cursor: "c1")
        let n = try s.note(id: id)!
        expectEqual(r.inserted, 1, "remote note inserted")
        expect(!n.dirty && n.rev == 3 && n.baseBody == n.body, "inserted note is clean and based on the remote body")
        expectEqual(n.title, "Hi", "title derived for a remote note")
        expectEqual(try s.tagTree().map(\.id), ["sync"], "tags derived for a remote note")
        expectEqual(try s.notes(search: "ship").count, 1, "remote note is searchable")
        expectEqual(try s.syncCursor(), "c1", "cursor stored with the page")
        expectEqual(
            try s.applyRemote(
                [remote("bbbbbbbb-0000-4000-8000-000000000002", "x", rev: 1, deleted: true)], cursor: "c2"
            ).skipped, 1, "delete for an unknown note is skipped")
        expectEqual(try s.syncCursor(), "c2", "cursor advances even when everything is skipped")
    }

    do {
        let s = try fresh()
        try synced(s, id, "old")
        expectEqual(try s.applyRemote([remote(id, "new", rev: 2)], cursor: nil).replaced, 1, "clean local replaced")
        expectEqual(try s.note(id: id)?.body, "new", "body replaced")
        expectEqual(
            try s.applyRemote([remote(id, "ancient", rev: 1)], cursor: nil).skipped, 1, "stale delivery skipped")
        expectEqual(
            try s.applyRemote([remote(id, "new", rev: 2)], cursor: nil).skipped, 1, "duplicate delivery skipped")
        expectEqual(try s.note(id: id)?.body, "new", "stale delivery did not overwrite")
        expectEqual(
            try s.applyRemote([remote(id, "", rev: 3, deleted: true)], cursor: nil).removed, 1,
            "remote delete removes a clean note")
        expect(try s.note(id: id) == nil, "row is gone")
    }

    do {
        let s = try fresh()
        try synced(s, id, "The quick brown fox\n#base")
        try s.updateBody(id: id, "The quick red fox\n#base #localtag")
        let r = try s.applyRemote([remote(id, "The quick brown fox jumps\n#base", rev: 2)], cursor: nil)
        let n = try s.note(id: id)!
        expectEqual(r.merged, 1, "merged report")
        expectEqual(n.body, "The quick red fox jumps\n#base #localtag", "both edits are present")
        expect(
            n.dirty && n.rev == 2 && n.baseBody == "The quick brown fox jumps\n#base",
            "merged note is dirty, rev=remote, base=remote body")
        expectEqual(Set(try s.tagTree().map(\.id)), ["base", "localtag"], "tags re-derived from the merged body")
        expect(r.conflictedCopies.isEmpty, "no conflicted copy for a clean merge")
    }

    do {
        let s = try fresh()
        try synced(s, id, "a b c")
        try s.updateBody(id: id, "a X c")
        try s.applyRemote([remote(id, "a X c", rev: 2)], cursor: nil)
        let n = try s.note(id: id)!
        expect(!n.dirty && n.rev == 2, "identical edits converge without a push")
    }

    do {
        let s = try fresh()
        try synced(s, id, "# Plan\n\nship on friday")
        try s.updateBody(id: id, "# Plan\n\nship on monday #local")
        let r = try s.applyRemote([remote(id, "# Plan\n\nship on tuesday", rev: 2)], cursor: nil)
        let n = try s.note(id: id)!
        expectEqual(n.body, "# Plan\n\nship on tuesday", "server version stands")
        expect(!n.dirty && n.rev == 2, "the original note is clean again")
        expectEqual(r.conflictedCopies.count, 1, "one conflicted copy")
        expectEqual(r.conflictedNotes, [id], "the report names the note that lost its local text")
        let copy = try s.note(id: r.conflictedCopies[0])!
        expect(
            copy.body.hasPrefix("# Conflicted copy: Plan\n\n") && copy.body.contains("ship on monday #local"),
            "copy preserves the local text: \(copy.body.debugDescription)")
        expect(copy.dirty && copy.rev == 0 && copy.id != id, "copy is a new, unsynced note")
        expectEqual(try s.notes(in: .tag("local")).count, 1, "copy keeps the local tags")
    }

    do {
        let s = try fresh()
        try synced(s, id, "keep me")
        try s.updateBody(id: id, "keep me, edited")
        let r = try s.applyRemote([remote(id, "", rev: 2, deleted: true)], cursor: nil)
        let n = try s.note(id: id)!
        expectEqual(r.keptLocalOverDelete, 1, "edit kept over remote delete")
        expect(
            n.body == "keep me, edited" && n.dirty && n.rev == 2 && !n.deleted,
            "re-based on the tombstone, ready to resurrect")

        let s2 = try fresh()
        try synced(s2, id, "mine")
        try s2.deleteForever(id: id)
        let r2 = try s2.applyRemote([remote(id, "edited elsewhere", rev: 2)], cursor: nil)
        let n2 = try s2.note(id: id)!
        expectEqual(r2.restoredOverDelete, 1, "local delete overridden by a remote edit")
        expect(!n2.deleted && n2.body == "edited elsewhere" && !n2.dirty, "note restored from the server")

        let s3 = try fresh()
        try synced(s3, id, "x")
        try s3.deleteForever(id: id)
        expectEqual(
            try s3.applyRemote([remote(id, "", rev: 2, deleted: true)], cursor: nil).removed, 1,
            "both sides deleted: converged")
        expect(try s3.note(id: id) == nil, "tombstone dropped once the server agrees")
    }

    do {
        let s = try fresh()
        try synced(s, id, "same text")
        try s.setPinned(id: id, true)
        try s.updateBody(id: id, "same text edited")
        try s.applyRemote([remote(id, "same text", rev: 2, pinned: false)], cursor: nil)
        let n = try s.note(id: id)!
        expect(n.pinned && n.body == "same text edited" && n.dirty, "local pin and edit survive")
    }

    do {
        // Flags merge per field against their base: an untouched local flag must not undo a remote change.
        let s = try fresh()
        try synced(s, id, "flags base")
        try s.updateBody(id: id, "flags base, edited here")
        try s.applyRemote([remote(id, "flags base", rev: 2, trashed: true)], cursor: nil)
        let n = try s.note(id: id)!
        expect(n.trashed && n.trashedAt != nil, "remote trash survives a local text edit: \(n)")
        expect(n.body == "flags base, edited here" && n.dirty, "and the local edit survives too")

        let s2 = try fresh()
        try synced(s2, id, "pin base")
        try s2.setPinned(id: id, true)
        try s2.applyRemote([remote(id, "pin base, edited there", rev: 2, archived: true)], cursor: nil)
        let m = try s2.note(id: id)!
        expect(
            m.pinned && m.archived && m.body == "pin base, edited there",
            "local pin, remote archive and remote edit are all kept: \(m)")
        expect(m.dirty, "still dirty: the pin has to reach the server")

        let s3 = try fresh()
        try synced(s3, id, "pinned once")
        try s3.setPinned(id: id, true)
        try s3.recordPushed(sent: try s3.note(id: id)!, serverRev: 2)
        try s3.updateBody(id: id, "pinned once, edited")
        try s3.applyRemote([remote(id, "pinned once", rev: 3, pinned: false)], cursor: nil)
        let p = try s3.note(id: id)!
        expect(!p.pinned && p.body == "pinned once, edited", "an unpin elsewhere wins over a pin already pushed: \(p)")

        let s4 = try fresh()
        try synced(s4, id, "agree")
        try s4.updateBody(id: id, "agree, edited")
        try s4.applyRemote([remote(id, "agree, edited", rev: 2)], cursor: nil)
        expect(try s4.note(id: id)?.dirty == false, "nothing left to push when text and flags agree")
    }

    do {
        let s = try fresh()
        try synced(s, id, "v1")
        try s.updateBody(id: id, "v2")
        let sent = try s.note(id: id)!
        try s.recordPushed(sent: sent, serverRev: 2)
        let n = try s.note(id: id)!
        expect(!n.dirty && n.rev == 2 && n.baseBody == "v2", "push acknowledged")

        try s.updateBody(id: id, "v3")
        let inFlight = try s.note(id: id)!
        try s.updateBody(id: id, "v4 typed during the request")
        try s.recordPushed(sent: inFlight, serverRev: 3)
        let m = try s.note(id: id)!
        expect(
            m.dirty && m.body == "v4 typed during the request" && m.rev == 3 && m.baseBody == "v3",
            "in-flight edit is not lost or marked clean")

        try s.deleteForever(id: id)
        expect(try s.pendingPushes().first?.deleted == true, "tombstone is pending")
        try s.recordPushed(sent: try s.note(id: id)!, serverRev: 4)
        expect(try s.note(id: id) == nil, "acknowledged tombstone is dropped")
    }

    do {
        let s = try fresh()
        try synced(s, id, "The plan: ship friday, then rest")
        expectEqual(
            try s.commitEdit(
                id: id, base: "The plan: ship friday, then rest", text: "The plan: ship friday, then relax"), .saved,
            "plain save")
        expectEqual(try s.note(id: id)?.body, "The plan: ship friday, then relax", "saved as typed")

        // Without a base check, the next keystroke would erase the remote edit.
        let s2 = try fresh()
        try synced(s2, id, "The plan: ship friday, then rest")
        try s2.updateBody(id: id, "The plan: ship friday, then rest\nlocal line")
        try s2.applyRemote([remote(id, "The plan: ship thursday, then rest", rev: 2)], cursor: nil)
        let afterSync = try s2.note(id: id)!.body
        expectEqual(afterSync, "The plan: ship thursday, then rest\nlocal line", "sync merged the remote edit")
        let outcome = try s2.commitEdit(
            id: id, base: "The plan: ship friday, then rest\nlocal line",
            text: "The plan: ship friday, then rest\nlocal line, typed more")
        expectEqual(
            outcome, .merged(body: "The plan: ship thursday, then rest\nlocal line, typed more"),
            "keystrokes and remote edit merge")
        expectEqual(
            try s2.note(id: id)?.body, "The plan: ship thursday, then rest\nlocal line, typed more", "both are stored")
        expect(try s2.note(id: id)?.dirty == true, "and queued for push")

        let s3 = try fresh()
        try synced(s3, id, "# T\n\nship on friday")
        try s3.updateBody(id: id, "# T\n\nship on monday")
        try s3.applyRemote([remote(id, "# T\n\nship on tuesday", rev: 2)], cursor: nil)
        let before = try s3.counts().all
        let o3 = try s3.commitEdit(id: id, base: "# T\n\nship on friday", text: "# T\n\nship on wednesday")
        if case .conflicted(let body, let copyID) = o3 {
            expectEqual(body, "# T\n\nship on tuesday", "stored text stands")
            expect(try s3.note(id: copyID)?.body.contains("ship on wednesday") == true, "typed text kept as a copy")
            expectEqual(try s3.counts().all, before + 1, "exactly one new note")
        } else {
            expect(false, "expected a conflicted outcome, got \(o3)")
        }

        expectEqual(
            try s3.commitEdit(id: id, base: "x", text: "# T\n\nship on tuesday"), .saved,
            "no-op when the text already matches")
        expectEqual(try s3.commitEdit(id: "no-such-note", base: "", text: "x"), .missing, "missing note")
    }

    do {
        let s = try fresh()
        try synced(s, id, "clean")
        try s.setPinned(id: id, false)
        try s.setArchived(id: id, false)
        try s.restore(id: id)
        expectEqual(try s.pendingPushes().count, 0, "no-op flag writes stay clean")
        try s.setPinned(id: id, true)
        let n = try s.note(id: id)!
        expect(n.dirty && n.pinned, "a real flag change is queued")
    }

    do {
        let s = try fresh()
        try synced(s, id, "x")
        try s.markNeverSynced(id: id)
        let n = try s.note(id: id)!
        expect(n.rev == 0 && n.baseBody == nil && n.dirty, "markNeverSynced")

        try s.setSyncValue("server", "https://a.example")
        try s.applyRemote([], cursor: "cur")
        try s.resetSyncState()
        expect(try s.syncCursor() == nil && (try s.syncValue("server")) == nil, "resetSyncState forgets the server")
        expect(try s.pendingPushes().count == 1, "everything is queued for upload after a reset")

        // A rebind wipes the base; the library being uploaded must still win over the target account's copy.
        try s.updateBody(id: id, "shared body plus a local tail")
        let afterRebind = try s.applyRemote([remote(id, "shared body", rev: 1)], cursor: nil)
        expect(afterRebind.conflictedCopies.isEmpty, "a rebind does not conflict-copy a note with no base")
        expectEqual(try s.note(id: id)?.body, "shared body plus a local tail", "the uploaded library wins")
        expect(try s.note(id: id)?.dirty == true, "and stays queued for the new server")
    }
}

// MARK: Performance (search budget: p95 50 ms on 10k notes)

func perf() throws {
    struct Rng {
        var s: UInt64;
        mutating func next() -> UInt64 {
            s &+= 0x9E37_79B9_7F4A_7C15; var z = s; z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9;
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB; return z ^ (z >> 31)
        }
    }
    var rng = Rng(s: 42)
    let vocab =
        "note tag sync server editor markdown folder search offline native glass sidebar list preview pin trash draft quick bright simple careful small steady local fast clean plain shared merge change revision cursor token write read type render layout frame glyph paragraph heading quote bullet checkbox link image table fold"
        .split(separator: " ").map(String.init)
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
        try block()
        var samples: [Double] = []
        for _ in 0..<runs { samples.append(try ms(block)) }
        samples.sort()
        let line = String(
            format: "perf: %@: avg %.2f ms, p95 %.2f ms", label, samples.reduce(0, +) / Double(runs),
            samples[Int(Double(runs) * 0.95)])
        print(
            line
                + (budget.map {
                    samples[Int(Double(runs) * 0.95)] <= $0
                        ? "  [within \(Int($0)) ms budget]" : "  [OVER \(Int($0)) ms budget]"
                } ?? ""))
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
    try tagEdits()
    try syncRules()
    if !CommandLine.arguments.contains("--no-perf") { try perf() }
} catch {
    print("error: \(error)")
    exit(2)
}
print("\(total - failures)/\(total) store checks passed")
exit(failures == 0 ? 0 : 1)
