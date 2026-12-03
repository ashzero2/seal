import AppKit
import Foundation
import Observation
import ShuinStore
import ShuinSync

/// Separate observable object: view-local `@State` needs the Xcode-only macro plugin.
@MainActor @Observable
final class SignInForm {
    enum Mode: String, CaseIterable { case signIn = "Sign In", createAccount = "Create Account" }
    var mode: Mode = .signIn
    var server = ""
    var username = ""
    var password = ""
}

/// Decides when to sync (launch, activation, each minute, after edits); SyncEngine only moves data.
@MainActor @Observable
final class SyncController {
    enum Phase: Equatable {
        case signedOut
        case idle
        case syncing
        case failed(String)
    }

    struct Notice: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var showsConflicts = false
    }

    private(set) var phase: Phase = .signedOut
    private(set) var credentials: Credentials?
    private(set) var lastSync: Date?
    private(set) var notices: [Notice] = []

    /// Signed in to an account other than the one this library syncs with; the sheet asks what to do.
    struct PendingSwitch: Equatable {
        let credentials: Credentials
        let previousAccount: String?
        let unsyncedEdits: Int
    }

    /// Edits keep queueing while paused; resuming syncs them.
    var isPaused = UserDefaults.standard.bool(forKey: "syncPaused") {
        didSet {
            UserDefaults.standard.set(isPaused, forKey: "syncPaused")
            if !isPaused { syncNow() }
        }
    }

    var showingSignIn = false
    let form = SignInForm()
    private(set) var formError: String?
    private(set) var isSubmitting = false
    private(set) var pendingSwitch: PendingSwitch?

    // Tunables (tests shorten them).
    @ObservationIgnored var editDebounce: Duration = .seconds(2)
    @ObservationIgnored var pollInterval: Duration = .seconds(60)
    @ObservationIgnored var urlSession: URLSession = .shared

    @ObservationIgnored private let store: NoteStore
    @ObservationIgnored private let credentialStore: CredentialStore
    @ObservationIgnored private var engine: SyncEngine?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var inFlight = false
    @ObservationIgnored private var runAgain = false
    @ObservationIgnored private var activationObserver: NSObjectProtocol?

    init(store: NoteStore, credentialStore: CredentialStore) {
        self.store = store
        self.credentialStore = credentialStore
    }

    // MARK: Lifecycle

    /// Call once at launch. Resumes a saved session and starts the schedule.
    func start() {
        if let saved = credentialStore.load() {
            activate(saved)
            syncNow()
        }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.appBecameActive() }
        }
    }

    private func appBecameActive() {
        // Coming back to the app is a good moment to pull, but not if we just synced.
        if let last = lastSync, Date().timeIntervalSince(last) < 5 { return }
        syncNow()
    }

    private func activate(_ c: Credentials) {
        credentials = c
        engine = SyncEngine(
            store: store, api: ShuinAPI(baseURL: c.server, session: urlSession), token: c.token, account: c.userID)
        phase = .idle
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.pollInterval ?? .seconds(60))
                if Task.isCancelled { return }
                self?.syncNow()
            }
        }
    }

    // MARK: Sign in / out

    func presentSignIn() {
        if form.server.isEmpty { form.server = credentials?.server.absoluteString ?? "" }
        if form.username.isEmpty { form.username = credentials?.username ?? "" }
        formError = nil
        showingSignIn = true
    }

    func cancelSignIn() {
        if pendingSwitch != nil { Task { await cancelSwitch() } }
        showingSignIn = false
        form.password = ""
        formError = nil
    }

    func submit() async {
        guard !isSubmitting else { return }
        guard let server = Self.normalizedServerURL(form.server) else {
            formError = "Enter the server address, for example https://notes.example.com"
            return
        }
        let username = form.username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !username.isEmpty, !form.password.isEmpty else {
            formError = "Enter your username and password."
            return
        }
        isSubmitting = true
        formError = nil
        defer { isSubmitting = false }

        let api = ShuinAPI(baseURL: server, session: urlSession)
        let device = Host.current().localizedName ?? "Mac"
        do {
            let session: Session
            switch form.mode {
            case .signIn: session = try await api.login(username: username, password: form.password, deviceName: device)
            case .createAccount:
                session = try await api.register(username: username, password: form.password, deviceName: device)
            }
            let c = Credentials(server: server, username: username, token: session.token, userID: session.userID)
            form.password = ""
            let bound = try store.syncIdentity()
            if try store.needsAccountChoice(server: server.absoluteString, account: session.userID) {
                pendingSwitch = PendingSwitch(
                    credentials: c, previousAccount: bound.accountName, unsyncedEdits: try store.pendingPushes().count)
                return
            }
            try store.bind(server: server.absoluteString, account: session.userID, accountName: username)
            try finishSignIn(c)
        } catch let error as SyncError {
            formError = Self.message(for: error, mode: form.mode)
        } catch {
            formError = "Couldn't save your sign-in: \(error.localizedDescription)"
        }
    }

    /// `keepNotes`: upload this Mac's notes to the new account; otherwise replace them with its notes.
    func resolveSwitch(keepNotes: Bool) {
        guard let p = pendingSwitch else { return }
        do {
            try store.switchAccount(
                server: p.credentials.server.absoluteString, account: p.credentials.userID ?? "",
                accountName: p.credentials.username, keepNotes: keepNotes)
            pendingSwitch = nil
            try finishSignIn(p.credentials)
        } catch {
            formError = "Couldn't switch accounts: \(error.localizedDescription)"
        }
    }

    /// Nothing changes locally; the new session is discarded on the server too.
    func cancelSwitch() async {
        guard let p = pendingSwitch else { return }
        pendingSwitch = nil
        try? await ShuinAPI(baseURL: p.credentials.server, session: urlSession).logout(token: p.credentials.token)
    }

    private func finishSignIn(_ c: Credentials) throws {
        try credentialStore.save(c)
        showingSignIn = false
        activate(c)
        syncNow()
    }

    /// Signs out of the server. Local notes stay exactly as they are.
    func signOut() async {
        pollTask?.cancel()
        debounceTask?.cancel()
        if let c = credentials {
            // Best effort: revoke this device's token; a failure is ignored.
            let api = ShuinAPI(baseURL: c.server, session: urlSession)
            try? await api.logout(token: c.token)
        }
        credentialStore.clear()
        engine = nil
        phase = .signedOut
        // Keep server/username so signing back in is one field away; drop the token.
        if let c = credentials { form.server = c.server.absoluteString; form.username = c.username }
        credentials = nil
    }

    static func normalizedServerURL(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.contains("://") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s), let scheme = url.scheme, ["http", "https"].contains(scheme), url.host != nil
        else { return nil }
        return url
    }

    private static func message(for error: SyncError, mode: SignInForm.Mode) -> String {
        switch error {
        case .unauthorized: return "Wrong username or password."
        case .server(_, "invalid_credentials", _): return "Wrong username or password."
        case .server(_, "rate_limited", _): return "Too many failed attempts. Try again in a few minutes."
        case .server(_, "registration_closed", _):
            return "This server isn't accepting new accounts. Ask its owner to create one, then sign in."
        case .server(_, "username_taken", _): return "That username is taken. Sign in instead, or pick another."
        case .server(_, "invalid_credentials_format", let m): return m.prefix(1).uppercased() + m.dropFirst() + "."
        case .network: return "Can't reach that server. Check the address and your connection."
        default: return error.localizedDescription
        }
    }

    // MARK: Syncing

    /// Call after any local change; syncs shortly after the user pauses.
    func noteChanged() {
        guard engine != nil, !isPaused else { return }
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(for: self?.editDebounce ?? .seconds(2))
            if Task.isCancelled { return }
            self?.syncNow()
        }
    }

    /// Cancels the pending debounced sync; tests use it to make races deterministic.
    func cancelScheduledSync() { debounceTask?.cancel() }

    /// If a cycle is running, one more runs after it: changes may have arrived mid-cycle.
    func syncNow() {
        guard let engine else {
            if credentials == nil {
                phase = .signedOut
            } else {
                // The library is bound to another account; signing in again leads to the upload-or-fresh choice.
                showingSignIn = true
            }
            return
        }
        if isPaused { return }
        if inFlight { runAgain = true; return }
        inFlight = true
        phase = .syncing
        Task { [weak self] in
            do {
                let summary = try await engine.sync()
                self?.finished(summary)
            } catch let error as SyncError {
                self?.failed(error)
            } catch {
                self?.failed(.network(error.localizedDescription))
            }
        }
    }

    private func finished(_ summary: SyncSummary) {
        inFlight = false
        lastSync = Date()
        phase = .idle

        let copies = summary.pull.conflictedCopies.count
        if copies > 0 {
            notices.append(
                Notice(
                    text: copies == 1
                        ? "Two devices edited the same text. Your version was saved as a “Conflicted copy”."
                        : "\(copies) notes were edited on two devices at once. Your versions were saved as “Conflicted copies”.",
                    showsConflicts: true))
        }
        for r in summary.rejected {
            let title = (try? store.note(id: r.noteID))?.title ?? "A note"
            notices.append(Notice(text: "“\(title.isEmpty ? "Untitled" : title)” can't sync: \(r.message)"))
        }
        if summary.incomplete {
            notices.append(Notice(text: "Some notes still need to sync. Shuin will try again on the next cycle."))
        }
        if runAgain { runAgain = false; syncNow() }
    }

    private func failed(_ error: SyncError) {
        inFlight = false
        runAgain = false
        if error == .unauthorized {
            // Token revoked (e.g. removed on the server): keep notes and queued edits; ask to sign in again.
            credentialStore.clear()
            if let c = credentials { form.server = c.server.absoluteString; form.username = c.username }
            credentials = nil
            engine = nil
            pollTask?.cancel()
            phase = .signedOut
            formError = "You were signed out. Sign in again to keep syncing; your notes are safe."
            showingSignIn = true
        } else if error == .accountChanged {
            // A saved session for another account; signing in again leads to the upload-or-start-fresh choice.
            engine = nil
            pollTask?.cancel()
            phase = .failed(error.localizedDescription)
        } else if error.isTransient {
            phase = .failed("Offline. Will retry.")
        } else {
            phase = .failed(error.localizedDescription)
        }
    }

    func dismiss(_ notice: Notice) { notices.removeAll { $0.id == notice.id } }

    func post(_ text: String, showsConflicts: Bool = false) {
        notices.append(Notice(text: text, showsConflicts: showsConflicts))
    }

    // MARK: Display

    var statusText: String {
        if isPaused, credentials != nil { return "Sync is paused on this Mac." }
        switch phase {
        case .signedOut: return "Not syncing. Sign in to sync with your server."
        case .syncing: return "Syncing…"
        case .failed(let message): return message
        case .idle:
            guard let last = lastSync else { return "Signed in as \(credentials?.username ?? "")" }
            return "Synced \(last.formatted(.relative(presentation: .named)))"
        }
    }
}
