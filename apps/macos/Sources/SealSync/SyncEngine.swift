import Foundation
import SealStore

public struct SyncSummary: Equatable, Sendable {
    public var pull = ApplyReport()
    public var pushed = 0
    public var conflictsResolved = 0
    public var rejected: [Rejection] = []

    public struct Rejection: Equatable, Sendable {
        public let noteID: String
        public let code: String
        public let message: String
    }

    public init() {}

    public var needsAttention: Bool { !pull.conflictedCopies.isEmpty || !rejected.isEmpty }
}

/// Pulls before pushing so most pushes fast-forward. Moves data only; NoteStore decides merges.
public actor SyncEngine {
    private let store: NoteStore
    private let api: SealAPI
    private let token: String

    private let maxPushRounds = 5

    public init(store: NoteStore, api: SealAPI, token: String) {
        self.store = store
        self.api = api
        self.token = token
    }

    /// Throws leave unsynced edits queued; the next cycle retries from the same state.
    @discardableResult
    public func sync() async throws -> SyncSummary {
        var summary = SyncSummary()
        try bindToServer()
        try await pull(into: &summary)
        try await push(into: &summary)
        return summary
    }

    /// Revisions are per server: switching servers resets sync state rather than mixing revs.
    private func bindToServer() throws {
        let current = api.baseURL.absoluteString
        let known = try store.syncValue("server")
        if known == current { return }
        if known != nil { try store.resetSyncState() }
        try store.setSyncValue("server", current)
    }

    private func pull(into summary: inout SyncSummary) async throws {
        var cursor = try store.syncCursor()
        while true {
            let page = try await api.changes(token: token, since: cursor, limit: 200)
            // Page and cursor commit together, so a crash re-pulls the page rather than skipping it.
            let report = try store.applyRemote(page.notes, cursor: page.cursor)
            summary.pull.add(report)
            cursor = page.cursor
            if !page.hasMore { return }
        }
    }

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
                        // Permanent refusal (e.g. 413): park this note and keep pushing the rest.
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
