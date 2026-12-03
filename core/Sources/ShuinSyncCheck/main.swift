import Foundation
import GRDB
import ShuinStore
import ShuinSync

// Usage: swift run ShuinSyncCheck [--server-bin path/to/shuind]
// Without --server-bin the server is built from ../../server (needs Go on PATH).

setvbuf(stdout, nil, _IONBF, 0)

var failures = 0
var total = 0

func expect(_ ok: Bool, _ message: @autoclosure () -> String) {
    total += 1
    if !ok { failures += 1; print("  FAIL: \(message())") }
}

func expectEqual<T: Equatable>(_ got: T, _ want: T, _ message: String) {
    total += 1
    if got != want { failures += 1; print("  FAIL: \(message)\n    got:  \(got)\n    want: \(want)") }
}

// MARK: Setup

var repoRoot = URL(fileURLWithPath: #filePath)
for _ in 0..<4 { repoRoot.deleteLastPathComponent() }

let workDir = FileManager.default.temporaryDirectory.appendingPathComponent("shuin-sync-check-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: workDir) }

var serverBinary: String
if let i = CommandLine.arguments.firstIndex(of: "--server-bin"), i + 1 < CommandLine.arguments.count {
    serverBinary = CommandLine.arguments[i + 1]
} else {
    serverBinary = workDir.appendingPathComponent("shuind").path
    print("building server...")
    try ServerProcess.build(repoRoot: repoRoot, output: serverBinary)
}

struct Device {
    let name: String
    let store: NoteStore
    let api: ShuinAPI
    let session: Session
    let engine: SyncEngine
    var token: String { session.token }

    init(name: String, server: URL, session: Session, store: NoteStore? = nil) throws {
        self.name = name
        self.store = try store ?? NoteStore.inMemory()
        self.api = ShuinAPI(baseURL: server)
        self.session = session
        self.engine = SyncEngine(store: self.store, api: api, token: session.token, account: session.userID)
    }

    @discardableResult func create(_ body: String) throws -> String { try store.createNote(body: body).id }
    func edit(_ id: String, _ body: String) throws { try store.updateBody(id: id, body) }
    func body(_ id: String) throws -> String? { try store.note(id: id).flatMap { $0.deleted ? nil : $0.body } }
    func sync() async throws -> SyncSummary { try await engine.sync() }

    func library() throws -> [String: String] {
        try store.dbWriter.read { db in
            var out: [String: String] = [:]
            for n in try Note.fetchAll(db) where !n.deleted {
                out[n.id] = "\(n.body)|pinned=\(n.pinned)|trashed=\(n.trashed)|archived=\(n.archived)"
            }
            return out
        }
    }
}

func newDevices(_ server: ServerProcess, user: String = "alice") async throws -> (a: Device, b: Device) {
    let api = ShuinAPI(baseURL: server.url)
    let first = try await api.register(username: user, password: "correct horse battery", deviceName: "A")
    let second = try await api.login(username: user, password: "correct horse battery", deviceName: "B")
    return (
        try Device(name: "A", server: server.url, session: first),
        try Device(name: "B", server: server.url, session: second)
    )
}

func scenario(_ name: String, _ body: () async throws -> Void) async {
    print("• \(name)")
    do { try await body() } catch {
        failures += 1; total += 1
        print("  FAIL: threw \(error)")
    }
}

func serverDB(_ server: ServerProcess, _ sql: String) throws {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
    p.arguments = [server.dbPath, sql]
    try p.run(); p.waitUntilExit()
    if p.terminationStatus != 0 { throw NSError(domain: "sqlite3", code: Int(p.terminationStatus)) }
}

// MARK: Scenarios

func runAll() async throws {
    let server = ServerProcess(binary: serverBinary, dbPath: workDir.appendingPathComponent("one.db").path)
    try await server.start()
    defer { server.stop() }
    var (a, b) = try await newDevices(server)

    await scenario("a note created on A reaches B, clean and fully derived") {
        let id = try a.create("# Groceries\n#home/shopping\n- [ ] oat milk")
        let s1 = try await a.sync()
        expectEqual(s1.pushed, 1, "A pushed the note")
        let s2 = try await b.sync()
        expectEqual(s2.pull.inserted, 1, "B received it")
        let n = try b.store.note(id: id)!
        expect(!n.dirty && n.rev == 1 && n.baseBody == n.body, "B's copy is clean and based on the server body")
        expectEqual(n.title, "Groceries", "title derived on B")
        expectEqual(try b.store.tagTree().map(\.id), ["home"], "tags derived on B")
        expectEqual(try b.store.counts().todo, 1, "todo flag derived on B")
        expectEqual(try b.library(), try a.library(), "libraries identical")
    }

    await scenario("syncing twice with no changes does nothing") {
        let s = try await a.sync()
        let t = try await b.sync()
        expect(s.pushed == 0 && s.pull.inserted == 0 && s.pull.replaced == 0 && s.pull.merged == 0, "A idle: \(s)")
        expect(t.pushed == 0 && t.pull.inserted == 0 && t.pull.replaced == 0 && t.pull.merged == 0, "B idle: \(t)")
    }

    await scenario("an edit on B propagates to A without a conflict") {
        let id = try a.store.notes(search: "groceries")[0].id
        try b.edit(id, "# Groceries\n#home/shopping\n- [ ] oat milk\n- [ ] coffee")
        _ = try await b.sync()
        let s = try await a.sync()
        expectEqual(s.pull.replaced, 1, "A took the server's version")
        expectEqual(try a.body(id), "# Groceries\n#home/shopping\n- [ ] oat milk\n- [ ] coffee", "A has B's edit")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("concurrent edits to different words of one paragraph merge cleanly on both devices") {
        let base = "# Plan\n\nWe ship the editor on Friday and the server on Monday.\n#work"
        let id = try a.create(base)
        _ = try await a.sync(); _ = try await b.sync()

        try a.edit(id, base.replacingOccurrences(of: "Friday", with: "Thursday"))
        try b.edit(id, base.replacingOccurrences(of: "Monday", with: "Tuesday"))
        _ = try await a.sync()
        let s = try await b.sync()
        let want = "# Plan\n\nWe ship the editor on Thursday and the server on Tuesday.\n#work"
        expectEqual(try b.body(id), want, "B merged both edits")
        expect(
            s.pull.conflictedCopies.isEmpty && s.pull.merged == 1 && s.pushed == 1, "merged and pushed, no copy: \(s)")
        _ = try await a.sync()
        expectEqual(try a.body(id), want, "A converged to the merged text")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("editing the same word differently keeps both versions (Conflicted copy), on both devices") {
        let base = "# Release\n\nship on friday"
        let id = try a.create(base)
        _ = try await a.sync(); _ = try await b.sync()
        let before = try a.library().count

        try a.edit(id, "# Release\n\nship on monday")
        try b.edit(id, "# Release\n\nship on tuesday #beta")
        _ = try await a.sync()
        let s = try await b.sync()
        expectEqual(s.pull.conflictedCopies.count, 1, "B made one conflicted copy")
        expectEqual(try b.body(id), "# Release\n\nship on monday", "the server's version stands on B")
        let copyID = s.pull.conflictedCopies[0]
        let copy = try b.body(copyID) ?? ""
        expect(
            copy.contains("ship on tuesday #beta") && copy.hasPrefix("# Conflicted copy: Release"),
            "B's text survives in the copy: \(copy.debugDescription)")
        expectEqual(s.pushed, 1, "the copy was pushed in the same cycle")

        _ = try await a.sync()
        expectEqual(try a.body(copyID), copy, "A received the copy")
        expectEqual(try a.library().count, before + 1, "exactly one new note")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("a delete on A removes the note on B") {
        let id = try a.create("# Temporary")
        _ = try await a.sync(); _ = try await b.sync()
        try a.store.deleteForever(id: id)
        let s = try await a.sync()
        expectEqual(s.pushed, 1, "A pushed the tombstone")
        expect(try a.store.note(id: id) == nil, "A dropped the acknowledged tombstone")
        _ = try await b.sync()
        expect(try b.store.note(id: id) == nil, "B removed the note")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("an edit on B beats a concurrent delete on A (nothing is lost)") {
        let id = try a.create("# Keep me\n\noriginal")
        _ = try await a.sync(); _ = try await b.sync()

        try a.store.deleteForever(id: id)
        try b.edit(id, "# Keep me\n\noriginal, plus B's important edit")
        _ = try await a.sync()
        let s = try await b.sync()
        expectEqual(s.pull.keptLocalOverDelete, 1, "B kept its edit over the delete")
        expectEqual(s.pushed, 1, "B resurrected the note")
        _ = try await a.sync()
        expectEqual(
            try a.body(id), "# Keep me\n\noriginal, plus B's important edit", "A got the note back with B's edit")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("an edit on A beats a concurrent delete on B too") {
        let id = try a.create("# Keep me too")
        _ = try await a.sync(); _ = try await b.sync()
        try b.store.deleteForever(id: id)
        try a.edit(id, "# Keep me too\nA's edit")
        _ = try await a.sync()
        let s = try await b.sync()
        _ = try await a.sync()
        expectEqual(try b.body(id), "# Keep me too\nA's edit", "B restored the note with A's edit (\(s))")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("pin, archive and trash sync") {
        let id = try a.create("# Flags")
        _ = try await a.sync(); _ = try await b.sync()
        try a.store.setPinned(id: id, true)
        try a.store.trash(id: id)
        _ = try await a.sync(); _ = try await b.sync()
        let n = try b.store.note(id: id)!
        expect(n.pinned && n.trashed && n.trashedAt != nil && !n.dirty, "flags arrived on B: \(n)")
        try b.store.restore(id: id)
        _ = try await b.sync(); _ = try await a.sync()
        expect(try a.store.note(id: id)?.trashed == false, "restore synced back to A")
    }

    await scenario("a trash on one device survives a text edit on the other") {
        let id = try a.create("# Flag race\nbody")
        _ = try await a.sync(); _ = try await b.sync()
        try b.store.trash(id: id)
        _ = try await b.sync()
        try a.edit(id, "# Flag race\nbody, edited on A")
        _ = try await a.sync(); _ = try await b.sync()
        let onA = try a.store.note(id: id)!
        let onB = try b.store.note(id: id)!
        expect(onA.trashed && onB.trashed, "still in the trash on both devices (A: \(onA.trashed), B: \(onB.trashed))")
        expectEqual(try b.body(id), "# Flag race\nbody, edited on A", "and A's edit reached B")
    }

    await scenario("a large library pages through the changes feed") {
        var notes: [Note] = []
        for i in 0..<450 { notes.append(Note(body: "# Bulk \(i)\n#bulk/set\(i % 5)")) }
        try a.store.insert(notes)
        let pushed = try await a.sync().pushed
        expectEqual(pushed, 450, "A pushed all 450")
        let s = try await b.sync()
        expectEqual(s.pull.inserted, 450, "B pulled 450 notes over several pages")
        expectEqual(try a.library(), try b.library(), "libraries identical")
    }

    await scenario("offline: edits wait and are delivered when the server returns") {
        let id = try a.create("# Offline test")
        _ = try await a.sync(); _ = try await b.sync()
        server.stop()
        try a.edit(id, "# Offline test\nedited while the server was down")
        do {
            _ = try await a.sync()
            expect(false, "sync must fail while the server is down")
        } catch let e as SyncError {
            expect(e.isTransient, "failure is reported as transient: \(e)")
        }
        expectEqual(try a.store.pendingPushes().count, 1, "the edit is still queued")
        try await server.start()  // same port, same database
        let s = try await a.sync()
        expectEqual(s.pushed, 1, "delivered after the server came back")
        _ = try await b.sync()
        expectEqual(try b.body(id), "# Offline test\nedited while the server was down", "B received it")
    }

    await scenario("a note lost by the server is recreated (404 recovery)") {
        let id = try a.create("# Will vanish")
        _ = try await a.sync()
        try serverDB(server, "DELETE FROM notes WHERE id = '\(id)'")
        try a.edit(id, "# Will vanish\nbut A still has it")
        let s = try await a.sync()
        expectEqual(s.pushed, 1, "A recreated the note")
        let n = try a.store.note(id: id)!
        expect(!n.dirty && n.rev == 1, "A is in sync again at rev 1: \(n)")
        let fresh = try Device(name: "fresh", server: server.url, session: b.session)
        _ = try await fresh.sync()
        expectEqual(try fresh.body(id), "# Will vanish\nbut A still has it", "the server has it again")
    }

    await scenario("a revoked token stops sync and never touches local data") {
        let id = try b.create("# Local only")
        try await b.api.logout(token: b.token)
        try b.edit(id, "# Local only\nstill editing offline")
        do {
            _ = try await b.sync()
            expect(false, "sync must fail after logout")
        } catch let e as SyncError {
            expectEqual(e, SyncError.unauthorized, "reported as unauthorized")
        }
        expectEqual(try b.body(id), "# Local only\nstill editing offline", "local text is intact")
        expectEqual(try b.store.pendingPushes().contains { $0.id == id }, true, "the edit is still queued")
        let again = try await ShuinAPI(baseURL: server.url).login(
            username: "alice", password: "correct horse battery", deviceName: "B2")
        b = try Device(name: "B", server: server.url, session: again, store: b.store)
        let s = try await b.sync()
        expect(s.pushed >= 1, "queued edit delivered after signing in again")
        _ = try await a.sync()
        expectEqual(try a.body(id), "# Local only\nstill editing offline", "and it reached A")
    }

    let small = ServerProcess(
        binary: serverBinary, dbPath: workDir.appendingPathComponent("two.db").path,
        env: ["SHUIN_MAX_BODY_BYTES": "2000"])
    try await small.start()
    defer { small.stop() }

    await scenario(
        "moving a library to a different server uploads all of it; oversized notes are reported, not retried forever"
    ) {
        let api2 = ShuinAPI(baseURL: small.url)
        let session = try await api2.register(username: "carol", password: "correct horse battery", deviceName: "A")
        let before = try a.library()
        let moved = try Device(name: "A@2", server: small.url, session: session, store: a.store)
        do {
            _ = try await moved.sync()
            expect(false, "a library bound to another server must not sync before the user chooses")
        } catch let e as SyncError {
            expectEqual(e, SyncError.accountChanged, "refused as a different account")
        }
        try a.store.switchAccount(
            server: small.url.absoluteString, account: session.userID, accountName: "carol", keepNotes: true)

        let huge = try a.create("# Huge\n" + String(repeating: "x", count: 3000))  // over the 2000-byte limit
        let s = try await moved.sync()
        expectEqual(s.rejected.count, 1, "the oversized note is rejected")
        expectEqual(s.rejected.first?.noteID, huge, "...and identified")
        expectEqual(s.rejected.first?.code, "body_too_large", "...with the server's reason")
        expect(s.needsAttention, "flagged for the user")
        expectEqual(s.pushed, before.count, "every other note was uploaded to the new server")
        expectEqual(try a.store.pendingPushes().map(\.id), [huge], "the oversized note stays queued, nothing else")

        let other = try await api2.login(username: "carol", password: "correct horse battery", deviceName: "phone")
        let phone = try Device(name: "phone", server: small.url, session: other)
        let ps = try await phone.sync()
        expectEqual(ps.pull.inserted, before.count, "a new device on the new server receives the whole library")
        expectEqual(try phone.library(), before, "identical to what A had")
    }

    await scenario("two syncs started together share one cycle") {
        let device = b
        _ = try device.create("# Raced\n\nonly once")
        async let first = device.sync()
        async let second = device.sync()
        let (s1, s2) = try await (first, second)
        expect(s1 == s2, "both callers see the same cycle")
        expectEqual(s1.pushed, 1, "the note is pushed once")
        expectEqual(try device.store.pendingPushes().count, 0, "nothing stays queued")
    }

    let shared = ServerProcess(
        binary: serverBinary, dbPath: workDir.appendingPathComponent("three.db").path,
        env: ["SHUIN_REGISTRATION": "open"])
    try await shared.start()
    defer { shared.stop() }

    await scenario("another account on the same server never mixes into this library unless the user chooses") {
        let api3 = ShuinAPI(baseURL: shared.url)
        let alice = try await api3.register(username: "alice", password: "correct horse battery", deviceName: "mac")
        let mac = try Device(name: "alice@mac", server: shared.url, session: alice)
        try mac.create("# Alice one")
        try mac.create("# Alice two")
        _ = try await mac.sync()

        let bob = try await api3.register(username: "bob", password: "correct horse battery", deviceName: "phone")
        let bobPhone = try Device(name: "bob@phone", server: shared.url, session: bob)
        try bobPhone.create("# Bob one")
        _ = try await bobPhone.sync()

        let bobOnMac = try await api3.login(username: "bob", password: "correct horse battery", deviceName: "mac")
        let before = try mac.library()
        let switched = try Device(name: "bob@mac", server: shared.url, session: bobOnMac, store: mac.store)
        do {
            _ = try await switched.sync()
            expect(false, "bob's session must not sync alice's library")
        } catch let e as SyncError {
            expectEqual(e, SyncError.accountChanged, "refused as a different account")
        }
        expectEqual(try mac.library(), before, "alice's library is untouched")
        _ = try await bobPhone.sync()
        expectEqual(try bobPhone.library().count, 1, "bob's account received nothing from alice")

        try mac.store.switchAccount(
            server: shared.url.absoluteString, account: bobOnMac.userID, accountName: "bob", keepNotes: true)
        _ = try await switched.sync()
        expectEqual(try mac.library().count, 3, "upload: the Mac has alice's two notes and bob's one")
        _ = try await bobPhone.sync()
        expectEqual(try bobPhone.library(), try mac.library(), "...and bob's phone now has the same three")

        let otherMac = try Device(name: "alice@other", server: shared.url, session: alice)
        _ = try await otherMac.sync()
        let bobAgain = try await api3.login(username: "bob", password: "correct horse battery", deviceName: "other")
        try otherMac.store.switchAccount(
            server: shared.url.absoluteString, account: bobAgain.userID, accountName: "bob", keepNotes: false)
        let fresh = try Device(name: "bob@other", server: shared.url, session: bobAgain, store: otherMac.store)
        _ = try await fresh.sync()
        expectEqual(try fresh.library(), try bobPhone.library(), "start fresh: exactly bob's library")

        let aliceCheck = try Device(name: "alice@check", server: shared.url, session: alice)
        _ = try await aliceCheck.sync()
        expectEqual(try aliceCheck.library().count, 2, "alice's account still has just her two notes")
    }
}

do {
    try await runAll()
} catch {
    print("error: \(error)")
    exit(2)
}
print("\n\(total - failures)/\(total) sync checks passed")
exit(failures == 0 ? 0 : 1)
