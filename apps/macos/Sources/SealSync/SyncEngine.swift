import Foundation
import SealStore

/// What one sync cycle did.
public struct SyncSummary: Equatable, Sendable {
    /// Aggregate of everything applied from the server (inserted, merged, conflicted copies...).
    public var pull = ApplyReport()
    /// Notes the server accepted.
    public var pushed = 0
    /// Pushes the server rejected as stale (409) that were merged and retried.
    public var conflictsResolved = 0
    /// Notes the server refused for a reason that retrying will not fix (e.g. too large).
    public var rejected: [Rejection] = []

    public struct Rejection: Equatable, Sendable {
        public let noteID: String
        public let code: String
        public let message: String
    }

    public init() {}

    /// Notes the user may want to look at: conflicted copies and refused notes.
    public var needsAttention: Bool { !pull.conflictedCopies.isEmpty || !rejected.isEmpty }
}

/// Pulls server changes, then pushes local ones. One cycle at a time (it is an actor).
///
/// Order matters: pulling first means local edits are merged with whatever the server has before
/// they are pushed, so most pushes are clean fast-forwards. Nothing here decides what to do with a
/// remote note; that is `NoteStore.applyRemote`, which is atomic and tested on its own.
public actor SyncEngine {
    private let store: NoteStore
    private let api: SealAPI
    private let token: String

    /// How many push rounds to attempt when the server keeps reporting newer revisions.
    private let maxPushRounds = 5

    public init(store: NoteStore, api: SealAPI, token: String) {
        self.store = store
        self.api = api
        self.token = token
    }

    /// Runs one pull + push cycle. Throws `SyncError.unauthorized` if the token is no longer valid
    /// and `SyncError.network` (or another transient error) if the server is unreachable; in both
    /// cases local data and unsynced edits are untouched and the next cycle picks up where this
    /// one stopped.
    @discardableResult
    public func sync() async throws -> SyncSummary {
        var summary = SyncSummary()
        try bindToServer()
        try await pull(into: &summary)
        try await push(into: &summary)
        return summary
    }

    // MARK: Server identity

    /// Remembers which server this library is synced with. Pointing the app at a different server
    /// resets sync state so the whole library is uploaded there, instead of silently mixing
    /// revision numbers from two servers.
    private func bindToServer() throws {
        let current = api.baseURL.absoluteString
        let known = try store.syncValue("server")
        if known == current { return }
        if known != nil { try store.resetSyncState() }
        try store.setSyncValue("server", current)
    }

    // MARK: Pull

    private func pull(into summary: inout SyncSummary) async throws {
        var cursor = try store.syncCursor()
        while true {
            let page = try await api.changes(token: token, since: cursor, limit: 200)
            // Atomic: the page and its cursor are committed together, so a crash mid-sync re-pulls
            // the page (idempotent) rather than skipping part of it.
            let report = try store.applyRemote(page.notes, cursor: page.cursor)
            summary.pull.add(report)
            cursor = page.cursor
            if !page.hasMore { return }
        }
    }

    // MARK: Push

    private func push(into summary: inout SyncSummary) async throws {
        var rejected = Set<String>()
        for _ in 0..<maxPushRounds {
            let pending = try store.pendingPushes().filter { !rejected.contains($0.id) }
            if pending.isEmpty { return }
            var needsAnotherRound = false

            for note in pending {
                let result: PutResult
                do {
                    result = try await api.put(token: token, note: note, baseRev: note.rev)
                } catch let error as SyncError {
                    if case .server(let status, let code, let message) = error, !error.isTransient, status != 401 {
                        // The server will never accept this note as is (e.g. 413): park it, keep
                        // pushing the rest, and tell the caller.
                        rejected.insert(note.id)
                        summary.rejected.append(.init(noteID: note.id, code: code, message: message))
                        continue
                    }
                    throw error  // unauthorized / network / 5xx: stop; everything stays queued
                }

                switch result {
                case .accepted(let accepted):
                    try store.recordPushed(sent: note, serverRev: accepted.rev)
                    summary.pushed += 1
                case .conflict(let serverCopy):
                    // Someone else got there first. Merge their version into ours (or preserve
                    // ours as a Conflicted copy), then push the result next round.
                    let report = try store.applyRemote([serverCopy], cursor: nil)
                    summary.pull.add(report)
                    summary.conflictsResolved += 1
                    needsAnotherRound = true
                case .unknownNote:
                    try store.markNeverSynced(id: note.id)
                    needsAnotherRound = true
                }
            }
            if !needsAnotherRound { return }
        }
    }
}

extension ApplyReport {
    mutating func add(_ other: ApplyReport) {
        inserted += other.inserted
        replaced += other.replaced
        merged += other.merged
        removed += other.removed
        skipped += other.skipped
        keptLocalOverDelete += other.keptLocalOverDelete
        restoredOverDelete += other.restoredOverDelete
        conflictedCopies += other.conflictedCopies
    }
}
