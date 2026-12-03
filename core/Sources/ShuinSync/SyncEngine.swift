import Foundation
import ShuinStore

public struct SyncSummary: Equatable, Sendable {
    public var pull = ApplyReport()
    public var pushed = 0
    public var conflictsResolved = 0
    public var rejected: [Rejection] = []
    /// Push rounds ran out with notes still queued; the next cycle carries on.
    public var incomplete = false

    public struct Rejection: Equatable, Sendable {
        public let noteID: String
        public let code: String
        public let message: String
    }

    public init() {}

    public var needsAttention: Bool { incomplete || !pull.conflictedCopies.isEmpty || !rejected.isEmpty }
}

/// Pulls before pushing so most pushes fast-forward. Moves data only; NoteStore decides merges.
public actor SyncEngine {
    private let store: NoteStore
    private let api: ShuinAPI
    private let token: String
    // Server-side user ID; nil only for sessions saved before accounts were recorded.
    private let account: String?

    private let maxPushRounds = 5

    // One cycle at a time: callers during a cycle await its result instead of interleaving awaits.
    private var current: Task<SyncSummary, Error>?

    public init(store: NoteStore, api: ShuinAPI, token: String, account: String?) {
        self.store = store
        self.api = api
        self.token = token
        self.account = account
    }

    /// Throws leave unsynced edits queued; the next cycle retries from the same state.
    @discardableResult
    public func sync() async throws -> SyncSummary {
        if let current { return try await current.value }
        let task = Task { try await self.runSync() }
        current = task
        defer { current = nil }
        return try await task.value
    }

    private func runSync() async throws -> SyncSummary {
        var summary = SyncSummary()
        try bindToServer()
        try await pull(into: &summary)
        try await push(into: &summary)
        return summary
    }

    /// Revisions and cursors belong to one server account. A library bound elsewhere is never synced here:
    /// the sign-in flow decides (with the user) whether to upload it or start fresh.
    private func bindToServer() throws {
        let server = api.baseURL.absoluteString
        let known = try store.syncIdentity()
        guard let knownServer = known.server else {
            if let account {
                try store.bind(server: server, account: account, accountName: nil)
            } else {
                try store.setSyncValue("server", server)
            }
            return
        }
        guard knownServer == server else { throw SyncError.accountChanged }
        switch (known.account, account) {
        case (nil, let account?): try store.bind(server: server, account: account, accountName: nil)  // recorded late
        case (let a?, let b?) where a != b: throw SyncError.accountChanged
        default: break
        }
    }

    private func pull(into summary: inout SyncSummary) async throws {
        var cursor = try store.syncCursor()
        var pages = 0
        while true {
            let page = try await api.changes(token: token, since: cursor, limit: 200)
            // A rebind can land between pages; never merge another account's notes into this library.
            try verifyBinding()
            let progressed = page.cursor != cursor
            // Page and cursor commit together, so a crash re-pulls the page rather than skipping it.
            let report = try store.applyRemote(page.notes, cursor: page.cursor)
            summary.pull.add(report)
            cursor = page.cursor
            pages += 1
            if !page.hasMore { return }
            guard progressed else { throw SyncError.invalidResponse("changes cursor did not advance") }
            guard pages < 10_000 else { throw SyncError.invalidResponse("too many changes pages") }
        }
    }

    private func verifyBinding() throws {
        let known = try store.syncIdentity()
        guard known.server == api.baseURL.absoluteString else { throw SyncError.accountChanged }
        if let account, let bound = known.account, bound != account { throw SyncError.accountChanged }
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
        // Five rounds of conflicts still left notes queued: say so instead of reporting success.
        if try store.pendingPushes().contains(where: { !rejected.contains($0.id) }) {
            summary.incomplete = true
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
        conflictedNotes += other.conflictedNotes
    }
}
