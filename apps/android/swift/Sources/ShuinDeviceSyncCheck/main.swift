import Foundation
import ShuinStore
import ShuinSync

// Runs on an Android device against a shuind on the host (adb reverse), exercising the real HTTP stack.
// Usage: ShuinDeviceSyncCheck http://127.0.0.1:<port>

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var total = 0

func expect(_ ok: Bool, _ message: @autoclosure () -> String) {
    total += 1
    if !ok {
        failures += 1
        print("  FAIL: \(message())")
    }
}

struct Device {
    let store: NoteStore
    let engine: SyncEngine

    init(_ api: ShuinAPI, _ session: Session) throws {
        store = try NoteStore.inMemory()
        engine = SyncEngine(store: store, api: api, token: session.token, account: session.userID)
    }

    func body(_ id: String) throws -> String? { try store.note(id: id)?.body }
}

guard CommandLine.arguments.count > 1, let server = URL(string: CommandLine.arguments[1]) else {
    print("usage: ShuinDeviceSyncCheck <server url>")
    exit(2)
}
let api = ShuinAPI(baseURL: server)
let user = "device-\(UUID().uuidString.prefix(8).lowercased())"

do {
    let t0 = Date()
    let first = try await api.register(username: user, password: "correct horse battery", deviceName: "android-a")
    let second = try await api.login(username: user, password: "correct horse battery", deviceName: "android-b")
    print("• registered and logged in over HTTP (\(Int(Date().timeIntervalSince(t0) * 1000)) ms)")
    let a = try Device(api, first)
    let b = try Device(api, second)

    print("• a note created on A reaches B")
    let id = try a.store.createNote(body: "# From Android\n#mobile/spike the plan: ship friday, then rest").id
    let pushed = try await a.engine.sync().pushed
    expect(pushed == 1, "A pushed its note (\(pushed))")
    _ = try await b.engine.sync()
    expect(try b.body(id) == "# From Android\n#mobile/spike the plan: ship friday, then rest", "B received it")
    expect(try b.store.tagTree().map(\.id) == ["mobile"], "B derived its tags")

    print("• concurrent edits to different words merge on both devices")
    try a.store.updateBody(id: id, "# From Android\n#mobile/spike the plan: ship thursday, then rest")
    try b.store.updateBody(id: id, "# From Android\n#mobile/spike the plan: ship friday, then relax")
    _ = try await a.engine.sync()
    _ = try await b.engine.sync()
    _ = try await a.engine.sync()
    let merged = "# From Android\n#mobile/spike the plan: ship thursday, then relax"
    expect(try a.body(id) == merged && (try b.body(id)) == merged, "both have \(merged.debugDescription)")

    print("• a trash on B survives a text edit on A")
    try b.store.trash(id: id)
    _ = try await b.engine.sync()
    try a.store.updateBody(id: id, merged + "\nedited on A")
    _ = try await a.engine.sync()
    _ = try await b.engine.sync()
    expect(
        try a.store.note(id: id)?.trashed == true && (try b.store.note(id: id)?.trashed) == true,
        "still trashed on both")
    expect(try b.body(id) == merged + "\nedited on A", "and A's edit reached B")

    print("• a large library pages through the changes feed")
    try a.store.insert((0..<300).map { Note(body: "# Bulk \($0)\n#bulk") })
    let t1 = Date()
    let bulk = try await a.engine.sync().pushed
    let pull = try await b.engine.sync().pull.inserted
    expect(bulk == 300 && pull == 300, "300 pushed and pulled (\(bulk), \(pull))")
    print("  300 notes pushed and pulled in \(Int(Date().timeIntervalSince(t1) * 1000)) ms")
} catch {
    failures += 1
    total += 1
    print("  FAIL: threw \(error)")
}

print("\n\(total - failures)/\(total) device sync checks passed")
exit(failures == 0 ? 0 : 1)
