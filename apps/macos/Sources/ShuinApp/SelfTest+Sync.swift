import AppKit
import Foundation
import GRDB
import ShuinEditor
import ShuinStore
import ShuinSync
import SwiftUI

extension SelfTest {
    // MARK: Editor adopts external text without moving the caret

    static func editorAdoption() {
        step("editor adopts external text")
        let c = EditorController()
        var callbacks = 0
        c.onTextChange = { _ in callbacks += 1 }
        let tv = c.textView

        c.load("hello world")
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        c.adoptExternalText("hello brave world")
        expect(tv.string == "hello brave world", "text adopted: \(tv.string)")
        expect(
            tv.selectedRange() == NSRange(location: 5, length: 0),
            "caret before the change stays put: \(tv.selectedRange())")

        tv.setSelectedRange(NSRange(location: tv.string.utf16.count, length: 0))
        c.adoptExternalText("Oh, hello brave world")
        expect(
            tv.selectedRange().location == "Oh, hello brave world".utf16.count,
            "caret after the change moves with the text: \(tv.selectedRange())")

        c.load("one two three")
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        c.adoptExternalText("one 2 three")
        expect(
            tv.string == "one 2 three" && tv.selectedRange().location <= "one 2".utf16.count,
            "caret inside replaced text lands at its end: \(tv.selectedRange())")

        c.load("a🌍b")  // surrogate pairs must not be split
        tv.setSelectedRange(NSRange(location: 4, length: 0))
        c.adoptExternalText("a🌍🌍b")
        expect(tv.string == "a🌍🌍b", "emoji text adopted intact: \(tv.string)")

        c.load("same")
        c.adoptExternalText("same")
        expect(callbacks == 0, "adopting external text never reports a user edit")
        expect(tv.undoManager?.canUndo != true, "undo history is cleared (its ranges are stale)")
    }

    // MARK: Server address parsing

    static func normalizedURLs() {
        step("server address parsing")
        let n = SyncController.normalizedServerURL
        expect(n("notes.example.com")?.absoluteString == "https://notes.example.com", "bare host gets https")
        expect(
            n("  http://localhost:8080/ ")?.absoluteString == "http://localhost:8080", "trims space and trailing slash")
        expect(n("https://example.com/shuin//")?.absoluteString == "https://example.com/shuin", "keeps a path prefix")
        expect(n("") == nil && n("   ") == nil, "empty is rejected")
        expect(n("ftp://example.com") == nil, "non-http schemes are rejected")
        expect(n("https://") == nil, "scheme without a host is rejected")
    }

    // MARK: Account switch

    static func accountSwitchDecision() {
        step("signing in as another account asks first")
        let ask: (NoteStore.SyncIdentity, String, String, Bool) -> Bool = NoteStore.needsAccountChoice
        let a = "https://a.example", b = "https://b.example"
        let bound = NoteStore.SyncIdentity(server: a, account: "alice-id", accountName: "alice")
        expect(ask(bound, a, "bob-id", true), "another account on the same server asks")
        expect(ask(bound, b, "alice-id", true), "another server asks")
        expect(!ask(bound, a, "alice-id", true), "the same account signs straight in")
        expect(!ask(bound, a, "bob-id", false), "an empty library has nothing to protect")
        expect(!ask(NoteStore.SyncIdentity(), a, "bob-id", true), "a first sign-in uploads without asking")
        expect(
            !ask(NoteStore.SyncIdentity(server: a, account: nil, accountName: nil), a, "alice-id", true),
            "a library bound before accounts were recorded keeps syncing")
        let legacy = try? JSONDecoder().decode(
            Credentials.self, from: Data(#"{"server":"https://a.example","username":"alice","token":"t"}"#.utf8))
        expect(legacy?.userID == nil && legacy?.username == "alice", "saved sessions without a user ID still load")
    }

    /// SHUIN_RENDER_DIR=/path writes the account-switch sheet to a PNG, since `--snapshot` captures no sheets.
    static func renderAccountSwitch(_ model: AppModel) async {
        guard let dir = ProcessInfo.processInfo.environment["SHUIN_RENDER_DIR"] else { return }
        let pending = SyncController.PendingSwitch(
            credentials: Credentials(server: URL(string: "https://notes.example.com")!, username: "bob", token: "t"),
            previousAccount: "alice", unsyncedEdits: 3)
        let host = NSHostingView(rootView: AccountSwitchView(pending: pending).environment(model))
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.contentView = host
        window.orderFront(nil)
        try? await Task.sleep(for: .milliseconds(600))  // SwiftUI draws text a few run loop turns later
        AppRuntime.captureWindow(window, to: (dir as NSString).appendingPathComponent("account-switch.png"))
        window.orderOut(nil)
    }

    // MARK: Keychain

    static func keychainRoundTrip() {
        step("keychain round trip")
        let store = KeychainCredentialStore(service: "dev.shuin.app.selftest")
        store.clear()
        defer { store.clear() }
        let creds = Credentials(
            server: URL(string: "https://notes.example.com")!, username: "alice", token: "shuin_test_token")
        do {
            try store.save(creds)
        } catch {
            print("  SKIP: Keychain not available in this environment (\(error.localizedDescription))")
            return
        }
        expect(store.load() == creds, "credentials load back")
        let updated = Credentials(server: creds.server, username: "alice", token: "shuin_other_token")
        try? store.save(updated)
        expect(store.load() == updated, "saving again replaces the item")
        store.clear()
        expect(store.load() == nil, "clear removes it")
    }

    // MARK: SyncController against the real server

    private static func eventually(timeout: Double = 8, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        return condition()
    }

    private static func localNotes(_ model: AppModel) -> [Note] {
        (try? model.store.dbWriter.read { try Note.fetchAll($0) }) ?? []
    }

    static func syncFlows(_ model: AppModel) async {
        guard let binary = ProcessInfo.processInfo.environment["SHUIN_SERVER_BIN"] else {
            print("step: sync flows SKIPPED (set SHUIN_SERVER_BIN to the built shuind binary to run them)")
            return
        }
        step("sync flows against the real server")
        model.sync.isPaused = false
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(
            "shuin-app-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let port = Int.random(in: 40_000..<49_000)
        let server = Process()
        server.executableURL = URL(fileURLWithPath: binary)
        server.environment = ProcessInfo.processInfo.environment.merging([
            "SHUIN_ADDR": "127.0.0.1:\(port)", "SHUIN_DB": dir.appendingPathComponent("s.db").path,
            "SHUIN_REGISTRATION": "first",
        ]) { _, new in new }
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        do { try server.run() } catch { expect(false, "could not start server: \(error)"); return }
        defer { server.terminate(); server.waitUntilExit() }

        let url = URL(string: "http://127.0.0.1:\(port)")!
        let api = ShuinAPI(baseURL: url)
        var up = false
        for _ in 0..<100 {
            if (try? await URLSession.shared.data(from: url.appendingPathComponent("healthz"))) != nil {
                up = true; break
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        guard up else { expect(false, "server did not start"); return }

        let sync = model.sync
        sync.editDebounce = .milliseconds(150)
        sync.pollInterval = .seconds(3600)
        let live = localNotes(model).filter { !$0.deleted }

        sync.presentSignIn()
        sync.form.server = url.absoluteString
        sync.form.username = "alice"
        sync.form.password = "whatever1"
        sync.form.mode = .signIn
        await sync.submit()
        expect(
            sync.formError == "Wrong username or password." && sync.credentials == nil,
            "sign in to a server with no accounts: \(String(describing: sync.formError))")

        sync.form.mode = .createAccount
        sync.form.password = "correct horse battery"
        await sync.submit()
        expect(
            sync.credentials?.username == "alice" && !sync.showingSignIn && sync.form.password.isEmpty,
            "account created and signed in; password cleared from the form")
        let uploaded = await eventually { sync.phase == .idle && sync.lastSync != nil }
        expect(uploaded, "first sync completed: \(sync.phase)")

        let verify = try? await api.login(username: "alice", password: "correct horse battery", deviceName: "verifier")
        guard let verify else { expect(false, "verifier login failed"); return }
        func serverNotes() async -> [RemoteNote] {
            var all: [RemoteNote] = [], cursor: String? = nil
            while let page = try? await api.changes(token: verify.token, since: cursor) {
                all += page.notes; cursor = page.cursor
                if !page.hasMore { break }
            }
            return all
        }
        expectEqual2(
            await serverNotes().filter { !$0.deleted }.count, live.count, "every local note reached the server")

        sync.presentSignIn()
        sync.form.mode = .createAccount
        sync.form.username = "mallory"
        await sync.signOut()
        sync.presentSignIn()
        sync.form.mode = .createAccount
        sync.form.username = "mallory"
        sync.form.password = "correct horse battery"
        await sync.submit()
        expect(
            sync.formError?.contains("isn't accepting new accounts") == true,
            "closed registration explained: \(String(describing: sync.formError))")

        sync.form.mode = .signIn
        sync.form.username = "alice"
        await sync.submit()
        expect(sync.credentials != nil, "signed back in: \(String(describing: sync.formError))")
        _ = await eventually { sync.phase == .idle }
        expectEqual2(
            localNotes(model).filter { !$0.deleted }.count, live.count,
            "no notes duplicated or lost by signing out and in")

        guard let target = live.first(where: { $0.title == "Welcome to Shuin" }) ?? live.first else { return }
        let base = model.note(target.id)!.body
        _ = model.commitEdit(target.id, base: base, text: base + "\nedited locally")
        let pushed = await eventually {
            sync.phase == .idle && !((try? model.store.pendingPushes().contains { $0.id == target.id }) ?? true)
        }
        expect(pushed, "edit auto-synced")
        let onServer = await serverNotes().first { $0.id == target.id }
        expect(onServer?.body == base + "\nedited locally", "server has the edit")

        sync.isPaused = true
        let pausedBase = model.note(target.id)!.body
        _ = model.commitEdit(target.id, base: pausedBase, text: pausedBase + "\npaused edit")
        sync.syncNow()
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        expect(
            (try? model.store.pendingPushes().contains { $0.id == target.id }) == true,
            "paused: the edit stays queued on this Mac")
        expect(sync.statusText.contains("paused"), "status says sync is paused: \(sync.statusText)")
        sync.isPaused = false
        let resumed = await eventually {
            sync.phase == .idle && !((try? model.store.pendingPushes().contains { $0.id == target.id }) ?? true)
        }
        expect(resumed, "resuming sends the queued edit")

        if let remote = await serverNotes().first(where: { $0.id == target.id }) {
            var n = Note(
                id: remote.id, body: remote.body + "\nedited remotely", createdAt: remote.createdAt, updatedAt: Date())
            n.pinned = remote.pinned
            _ = try? await api.put(token: verify.token, note: n, baseRev: remote.rev)
            sync.syncNow()
            let got = await eventually { model.note(target.id)?.body.hasSuffix("edited remotely") == true }
            expect(got, "remote edit pulled into the local note")
        }

        if let latest = await serverNotes().first(where: { $0.id == target.id }) {
            let localBase = model.note(target.id)!.body
            let local = localBase.replacingOccurrences(of: "Welcome", with: "LOCALWORD")
            let remoteText = latest.body.replacingOccurrences(of: "Welcome", with: "REMOTEWORD")
            _ = model.commitEdit(target.id, base: localBase, text: local)
            var n = Note(id: latest.id, body: remoteText, createdAt: latest.createdAt, updatedAt: Date())
            n.pinned = latest.pinned
            sync.cancelScheduledSync()  // keep the local edit queued until the remote edit has landed
            _ = try? await api.put(token: verify.token, note: n, baseRev: latest.rev)
            sync.syncNow()
            let noticed = await eventually { sync.notices.contains { $0.showsConflicts } }
            expect(noticed, "a conflict notice is shown: \(sync.notices)")
            let copies = localNotes(model).filter { $0.body.hasPrefix("# Conflicted copy:") }
            expect(
                copies.count >= 1 && copies.contains { $0.body.contains("LOCALWORD") },
                "the local text survives as a copy")
            expect(model.note(target.id)?.body.contains("REMOTEWORD") == true, "the server's text stands")
            if let notice = sync.notices.first { sync.dismiss(notice) }
        }

        let before = localNotes(model).filter { !$0.deleted }.count
        if let token = sync.credentials?.token { try? await api.logout(token: token) }
        sync.syncNow()
        let signedOut = await eventually { sync.phase == .signedOut && sync.showingSignIn }
        expect(signedOut, "revoked token leads to the sign-in sheet: \(sync.phase)")
        expect(sync.credentials == nil && sync.formError != nil, "credentials dropped with an explanation")
        expectEqual2(localNotes(model).filter { !$0.deleted }.count, before, "local notes untouched")
        sync.cancelSignIn()
    }

    static func expectEqual2<T: Equatable>(_ got: T, _ want: T, _ message: String) {
        expect(got == want, "\(message) — got \(got), want \(want)")
    }
}
