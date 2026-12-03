import Foundation
import GRDB
import ShuinCore

// Every remote-vs-local decision lives here, in one transaction. Edits are never lost: an edit beats
// a delete on either side, and unmergeable text is kept as a Conflicted copy (RULES.md section 5).

public struct RemoteNote: Equatable, Sendable {
    public var id: String
    public var body: String
    public var bodyFormat: String
    public var pinned: Bool
    public var archived: Bool
    public var trashed: Bool
    public var deleted: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var trashedAt: Date?
    public var rev: Int

    public init(
        id: String, body: String, bodyFormat: String = "markdown",
        pinned: Bool = false, archived: Bool = false, trashed: Bool = false, deleted: Bool = false,
        createdAt: Date, updatedAt: Date, trashedAt: Date? = nil, rev: Int
    ) {
        self.id = id; self.body = body; self.bodyFormat = bodyFormat
        self.pinned = pinned; self.archived = archived; self.trashed = trashed; self.deleted = deleted
        self.createdAt = createdAt; self.updatedAt = updatedAt; self.trashedAt = trashedAt; self.rev = rev
    }
}

public struct ApplyReport: Equatable, Sendable {
    public var inserted = 0
    public var replaced = 0
    public var merged = 0
    public var removed = 0
    public var skipped = 0
    public var keptLocalOverDelete = 0
    public var restoredOverDelete = 0
    public var conflictedCopies: [String] = []
    /// The notes whose local text moved to those copies, so an open editor can say so.
    public var conflictedNotes: [String] = []

    public init() {}
}

public enum EditOutcome: Equatable, Sendable {
    case saved
    /// Typed text was merged with the remote change; the editor must adopt `body`.
    case merged(body: String)
    /// Stored text stands (the editor must adopt `body`); typed text went to a new Conflicted copy.
    case conflicted(body: String, copyID: String)
    case missing
}

extension NoteStore {
    // MARK: Sync state

    private static let cursorKey = "cursor"

    public func syncCursor() throws -> String? {
        try dbWriter.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = ?", arguments: [Self.cursorKey])
        }
    }

    public func syncValue(_ key: String) throws -> String? {
        try dbWriter.read { db in
            try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = ?", arguments: [key])
        }
    }

    public func setSyncValue(_ key: String, _ value: String?) throws {
        try dbWriter.write { db in
            if let value {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)", arguments: [key, value])
            } else {
                try db.execute(sql: "DELETE FROM sync_state WHERE key = ?", arguments: [key])
            }
        }
    }

    /// Tombstones are dropped: a reset server never heard of them.
    public func resetSyncState() throws {
        try dbWriter.write { db in try Self.resetSyncState(db) }
    }

    private static func resetSyncState(_ db: Database) throws {
        try db.execute(sql: "DELETE FROM sync_state")
        try db.execute(sql: "DELETE FROM note WHERE deleted = 1")
        try db.execute(
            sql: """
                UPDATE note SET rev = 0, base_body = NULL, dirty = 1,
                    base_pinned = NULL, base_archived = NULL, base_trashed = NULL
                """)
    }

    // MARK: Account

    /// The server and account this library syncs with. Revisions and cursors only mean something there.
    public struct SyncIdentity: Equatable, Sendable {
        public var server: String?
        public var account: String?
        public var accountName: String?

        public init(server: String? = nil, account: String? = nil, accountName: String? = nil) {
            self.server = server; self.account = account; self.accountName = accountName
        }
    }

    public func syncIdentity() throws -> SyncIdentity {
        try dbWriter.read { db in
            func value(_ key: String) throws -> String? {
                try String.fetchOne(db, sql: "SELECT value FROM sync_state WHERE key = ?", arguments: [key])
            }
            return SyncIdentity(
                server: try value("server"), account: try value("account"), accountName: try value("account_name"))
        }
    }

    /// A different account signs in: either upload this library to it (`keepNotes`) or replace the library
    /// with that account's notes. Atomic, so a crash leaves the old binding or the new one, never a mix.
    public func switchAccount(server: String, account: String, accountName: String, keepNotes: Bool) throws {
        try dbWriter.write { db in
            if keepNotes {
                try Self.resetSyncState(db)
            } else {
                try db.execute(sql: "DELETE FROM note")  // tags cascade, FTS follows via triggers
                try db.execute(sql: "DELETE FROM sync_state")
            }
            try Self.bind(db, server: server, account: account, accountName: accountName)
        }
    }

    /// Signing in to `server` as `account`: must the user first choose between uploading this library
    /// and starting fresh? An empty library, a first sign-in, or the same account (including one bound
    /// before accounts were recorded) needs no choice.
    public func needsAccountChoice(server: String, account: String) throws -> Bool {
        Self.needsAccountChoice(bound: try syncIdentity(), server: server, account: account, hasNotes: try hasNotes())
    }

    public static func needsAccountChoice(bound: SyncIdentity, server: String, account: String, hasNotes: Bool)
        -> Bool
    {
        guard hasNotes, let boundServer = bound.server else { return false }
        if boundServer != server { return true }
        guard let boundAccount = bound.account else { return false }
        return boundAccount != account
    }

    /// Tombstones count: they are deletions this account's server still has to hear about.
    public func hasNotes() throws -> Bool {
        try dbWriter.read { db in try Note.fetchCount(db) > 0 }
    }

    public func bind(server: String, account: String, accountName: String?) throws {
        try dbWriter.write { db in try Self.bind(db, server: server, account: account, accountName: accountName) }
    }

    private static func bind(_ db: Database, server: String, account: String, accountName: String?) throws {
        var values = ["server": server, "account": account]
        if let accountName { values["account_name"] = accountName }
        for (key, value) in values {
            try db.execute(
                sql: "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)", arguments: [key, value])
        }
    }

    // MARK: Pulling

    @discardableResult
    public func applyRemote(_ remote: [RemoteNote], cursor: String?) throws -> ApplyReport {
        try dbWriter.write { db in
            var report = ApplyReport()
            for r in remote { try Self.applyOne(db, r, &report) }
            if let cursor {
                try db.execute(
                    sql: "INSERT OR REPLACE INTO sync_state (key, value) VALUES (?, ?)",
                    arguments: [Self.cursorKey, cursor])
            }
            return report
        }
    }

    private static func note(from r: RemoteNote) -> Note {
        var n = Note(id: r.id, body: r.body, createdAt: r.createdAt, updatedAt: r.updatedAt)
        n.pinned = r.pinned; n.archived = r.archived; n.trashed = r.trashed; n.deleted = false
        n.trashedAt = r.trashedAt
        n.rebase(rev: r.rev, body: r.body, pinned: r.pinned, archived: r.archived, trashed: r.trashed)
        n.dirty = false
        return n
    }

    private static func rebase(_ n: inout Note, on r: RemoteNote) {
        n.rebase(rev: r.rev, body: r.body, pinned: r.pinned, archived: r.archived, trashed: r.trashed)
    }

    /// Each flag merges against its base (RULES.md section 5); returns whether the result differs from `r`.
    private static func mergeFlags(_ n: inout Note, with r: RemoteNote) -> Bool {
        n.pinned = FlagMerge.merge(base: n.basePinned, local: n.pinned, remote: r.pinned)
        n.archived = FlagMerge.merge(base: n.baseArchived, local: n.archived, remote: r.archived)
        let trashed = FlagMerge.merge(base: n.baseTrashed, local: n.trashed, remote: r.trashed)
        if trashed != n.trashed { n.trashedAt = trashed ? (r.trashedAt ?? r.updatedAt) : nil }
        n.trashed = trashed
        return n.pinned != r.pinned || n.archived != r.archived || n.trashed != r.trashed
    }

    private static func replace(_ db: Database, with r: RemoteNote) throws {
        var n = note(from: r)
        let d = derive(n.body)
        apply(d, to: &n)
        try n.save(db)
        try writeTags(db, noteID: n.id, d.tags)
    }

    private static func applyOne(_ db: Database, _ r: RemoteNote, _ report: inout ApplyReport) throws {
        guard var local = try Note.fetchOne(db, key: r.id) else {
            if r.deleted { report.skipped += 1; return }  // a delete for a note we never had
            try insert(db, note(from: r))
            report.inserted += 1
            return
        }

        // Duplicate or out-of-date delivery (e.g. the echo of our own push): nothing new.
        guard r.rev > local.rev else { report.skipped += 1; return }

        if !local.dirty {
            if r.deleted {
                _ = try local.delete(db)  // tags cascade, FTS follows via triggers
                report.removed += 1
            } else {
                try replace(db, with: r)
                report.replaced += 1
            }
            return
        }

        if r.deleted {
            if local.deleted {
                _ = try local.delete(db)
                report.removed += 1
            } else {
                // Edit beats delete: re-base onto the tombstone's rev so the next push resurrects the note.
                rebase(&local, on: r)
                local.dirty = true
                try local.update(db)
                report.keptLocalOverDelete += 1
            }
            return
        }
        if local.deleted {
            try replace(db, with: r)
            report.restoredOverDelete += 1
            return
        }

        if local.body == r.body {
            let flagsDiffer = mergeFlags(&local, with: r)
            rebase(&local, on: r)
            local.dirty = flagsDiffer
            local.updatedAt = max(local.updatedAt, r.updatedAt)
            try local.update(db)
            report.merged += 1
            return
        }

        // No base survives a rebind. Treat the arriving body as the base so the local text stands:
        // the user chose to upload this library, and an empty base turned every difference into a copy.
        let base = local.baseBody ?? r.body
        if let merged = TextMerge.merge(base: base, local: local.body, remote: r.body) {
            let d = derive(merged)
            local.body = merged
            apply(d, to: &local)
            let flagsDiffer = mergeFlags(&local, with: r)
            rebase(&local, on: r)
            local.updatedAt = max(local.updatedAt, r.updatedAt)
            local.dirty = merged != r.body || flagsDiffer
            try local.update(db)
            try writeTags(db, noteID: local.id, d.tags)
            report.merged += 1
            return
        }

        // Unmergeable: keep the local text as its own note so nothing is lost; the server version stands.
        var copy = Note(
            body: conflictedCopyBody(title: local.title, body: local.body),
            createdAt: local.createdAt, updatedAt: max(local.updatedAt, r.updatedAt))
        copy.dirty = true
        try insert(db, copy)
        report.conflictedCopies.append(copy.id)
        report.conflictedNotes.append(local.id)

        try replace(db, with: r)
        report.replaced += 1
    }

    /// Tags stay in the body, so the copy is filed under the same tags.
    static func conflictedCopyBody(title: String, body: String) -> String {
        "# Conflicted copy: \(title.isEmpty ? "Untitled" : title)\n\n" + body
    }

    // MARK: Editing while sync runs

    /// Three-way merges typed text against `base`, so a sync that landed mid-typing is not clobbered.
    public func commitEdit(id: String, base: String, text: String, now: Date = Date()) throws -> EditOutcome {
        try dbWriter.write { db in
            guard var n = try Note.fetchOne(db, key: id), !n.deleted else { return .missing }
            if n.body == text { return .saved }
            if n.body == base {
                try Self.writeBody(db, &n, text, now: now)
                return .saved
            }
            if let merged = TextMerge.merge(base: base, local: text, remote: n.body) {
                if merged != n.body { try Self.writeBody(db, &n, merged, now: now) }
                return .merged(body: merged)
            }
            var copy = Note(
                body: Self.conflictedCopyBody(title: TextRules.title(of: text), body: text),
                createdAt: n.createdAt, updatedAt: now)
            copy.dirty = true
            try Self.insert(db, copy)
            return .conflicted(body: n.body, copyID: copy.id)
        }
    }

    // MARK: Pushing

    public func pendingPushes() throws -> [Note] {
        try dbWriter.read { db in
            try Note.fetchAll(db, sql: "SELECT * FROM note WHERE dirty = 1 ORDER BY updated_at, id")
        }
    }

    /// Re-bases on the server's rev so an edit made mid-push stays dirty without conflicting with itself.
    public func recordPushed(sent: Note, serverRev: Int) throws {
        try dbWriter.write { db in
            guard var n = try Note.fetchOne(db, key: sent.id) else { return }
            let unchanged =
                n.body == sent.body && n.pinned == sent.pinned && n.archived == sent.archived
                && n.trashed == sent.trashed && n.deleted == sent.deleted
            n.rebase(
                rev: serverRev, body: sent.body, pinned: sent.pinned, archived: sent.archived, trashed: sent.trashed)
            n.dirty = !unchanged
            if n.deleted && !n.dirty {
                _ = try n.delete(db)
            } else {
                try n.update(db)
            }
        }
    }

    /// Server 404'd a push with a non-zero base rev (it lost the note); the next push recreates it.
    public func markNeverSynced(id: String) throws {
        try dbWriter.write { db in
            try db.execute(
                sql: """
                    UPDATE note SET rev = 0, base_body = NULL, dirty = 1,
                        base_pinned = NULL, base_archived = NULL, base_trashed = NULL
                    WHERE id = ?
                    """, arguments: [id])
        }
    }
}
