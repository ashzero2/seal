import Foundation
import GRDB
import SealCore

// Store-level sync primitives. The network layer (SealSync) only moves data; every decision about
// what to do with a remote note lives here, inside one transaction, so a crash can never leave a
// half-applied page.
//
// The rules exist to guarantee one thing: **an edit is never lost.**
//   - remote changed + local changed  -> 3-way merge; if unmergeable, keep the server version AND
//                                        save the local text as a "Conflicted copy" note
//   - remote deleted + local edited   -> the edit wins; the note is resurrected on the next push
//   - local deleted + remote edited   -> the edit wins; the note is restored locally
//   - flags (pinned/archived/trashed) -> the local value wins while a local change is unsynced

/// A note as the server sent it.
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

/// What `applyRemote` did, for logging and UI ("2 conflicted copies were created").
public struct ApplyReport: Equatable, Sendable {
    public var inserted = 0
    public var replaced = 0
    public var merged = 0
    public var removed = 0
    public var skipped = 0
    /// Local edit kept because the server had deleted the note.
    public var keptLocalOverDelete = 0
    /// Local delete overridden because the server had a newer edit.
    public var restoredOverDelete = 0
    /// Ids of notes created to preserve unmergeable local edits.
    public var conflictedCopies: [String] = []

    public init() {}
}

/// Result of `NoteStore.commitEdit`.
public enum EditOutcome: Equatable, Sendable {
    /// Stored as typed.
    case saved
    /// The note changed underneath (sync); typed text and the change were merged. The editor must
    /// adopt `body`.
    case merged(body: String)
    /// Overlapping edits: the stored text stands (the editor must adopt `body`) and the typed text
    /// was saved as a new Conflicted copy.
    case conflicted(body: String, copyID: String)
    /// The note no longer exists (deleted by a sync).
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

    /// Forget everything about a previous server (new server, or a reset one): clear the cursor and
    /// make every note look never-synced and dirty, so the next sync uploads the whole library.
    /// Tombstones are dropped (nothing to tell a server that never heard of the note).
    public func resetSyncState() throws {
        try dbWriter.write { db in
            try db.execute(sql: "DELETE FROM sync_state")
            try db.execute(sql: "DELETE FROM note WHERE deleted = 1")
            try db.execute(sql: "UPDATE note SET rev = 0, base_body = NULL, dirty = 1")
        }
    }

    // MARK: Pulling

    /// Applies one page of remote changes and stores the new cursor, atomically.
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
        n.rev = r.rev
        n.baseBody = r.body
        n.dirty = false
        return n
    }

    /// Writes `remote` over the stored note (body, flags, timestamps), clean and in sync.
    private static func replace(_ db: Database, with r: RemoteNote) throws {
        var n = note(from: r)
        let d = derive(n.body)
        apply(d, to: &n)
        try n.save(db)  // insert or update by primary key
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

        // 1. No unsynced local changes: the server simply wins.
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

        // 2. Unsynced local changes AND the server moved on.
        if r.deleted {
            if local.deleted {  // both sides deleted it: converged
                _ = try local.delete(db)
                report.removed += 1
            } else {
                // Edit beats delete. Re-base onto the tombstone's revision so the next push
                // resurrects the note with our text.
                local.rev = r.rev
                local.baseBody = r.body
                local.dirty = true
                try local.update(db)
                report.keptLocalOverDelete += 1
            }
            return
        }
        if local.deleted {
            // We deleted it but someone edited it meanwhile: edit beats delete.
            try replace(db, with: r)
            report.restoredOverDelete += 1
            return
        }

        // 3. Both sides edited a live note.
        let flagsDiffer = local.pinned != r.pinned || local.archived != r.archived || local.trashed != r.trashed

        if local.body == r.body {  // same text: only flags (or nothing) differ
            local.rev = r.rev
            local.baseBody = r.body
            local.dirty = flagsDiffer
            local.updatedAt = max(local.updatedAt, r.updatedAt)
            try local.update(db)
            report.merged += 1
            return
        }

        let base = local.baseBody ?? ""
        if let merged = TextMerge.merge(base: base, local: local.body, remote: r.body) {
            let d = derive(merged)
            local.body = merged
            apply(d, to: &local)
            local.rev = r.rev
            local.baseBody = r.body
            local.updatedAt = max(local.updatedAt, r.updatedAt)
            local.dirty = merged != r.body || flagsDiffer
            try local.update(db)
            try writeTags(db, noteID: local.id, d.tags)
            report.merged += 1
            return
        }

        // Unmergeable: nothing may be lost. Preserve the local text as its own note, then let the
        // server's version stand.
        var copy = Note(
            body: conflictedCopyBody(title: local.title, body: local.body),
            createdAt: local.createdAt, updatedAt: max(local.updatedAt, r.updatedAt))
        copy.dirty = true  // never synced: pushed as a brand-new note
        try insert(db, copy)
        report.conflictedCopies.append(copy.id)

        try replace(db, with: r)
        report.replaced += 1
    }

    /// A heading above the original text makes the copy obvious in the list; the original tags stay
    /// in the body, so the copy is filed in the same places.
    static func conflictedCopyBody(title: String, body: String) -> String {
        "# Conflicted copy: \(title.isEmpty ? "Untitled" : title)\n\n" + body
    }

    // MARK: Editing while sync runs

    /// Saves the text a user typed, **without clobbering anything sync changed underneath them**.
    ///
    /// `base` is the body the editor last agreed on with the store. If the stored body is still
    /// `base`, this is a plain save. If it moved (a sync merged a remote edit while the user was
    /// typing) the two are merged three ways, so neither the keystrokes nor the remote edit are lost.
    public func commitEdit(id: String, base: String, text: String, now: Date = Date()) throws -> EditOutcome {
        try dbWriter.write { db in
            guard var n = try Note.fetchOne(db, key: id), !n.deleted else { return .missing }
            if n.body == text { return .saved }
            if n.body == base {
                try Self.writeBody(db, &n, text, now: now)
                return .saved
            }
            // The store changed since the editor last synced with it.
            if let merged = TextMerge.merge(base: base, local: text, remote: n.body) {
                if merged != n.body { try Self.writeBody(db, &n, merged, now: now) }
                return .merged(body: merged)
            }
            // Overlapping edits: the stored text stands, and the typed text is kept as a copy.
            var copy = Note(
                body: Self.conflictedCopyBody(title: TextRules.title(of: text), body: text),
                createdAt: n.createdAt, updatedAt: now)
            copy.dirty = true
            try Self.insert(db, copy)
            return .conflicted(body: n.body, copyID: copy.id)
        }
    }

    // MARK: Pushing

    /// Notes with local changes the server has not seen, tombstones included, oldest first.
    public func pendingPushes() throws -> [Note] {
        try dbWriter.read { db in
            try Note.fetchAll(db, sql: "SELECT * FROM note WHERE dirty = 1 ORDER BY updated_at, id")
        }
    }

    /// The server accepted `sent` and assigned `serverRev`.
    ///
    /// The note may have been edited again while the request was in flight. In that case it stays
    /// dirty but is re-based on what the server now has (`rev`, `baseBody`), so the next push is a
    /// clean continuation rather than a conflict with ourselves.
    public func recordPushed(sent: Note, serverRev: Int) throws {
        try dbWriter.write { db in
            guard var n = try Note.fetchOne(db, key: sent.id) else { return }
            let unchanged =
                n.body == sent.body && n.pinned == sent.pinned && n.archived == sent.archived
                && n.trashed == sent.trashed && n.deleted == sent.deleted
            n.rev = serverRev
            n.baseBody = sent.body
            n.dirty = !unchanged
            if n.deleted && !n.dirty {
                _ = try n.delete(db)  // tombstone acknowledged: nothing left to remember
            } else {
                try n.update(db)
            }
        }
    }

    /// The server answered 404 to a push with a non-zero base revision (it lost the note, e.g. a
    /// restored backup). Treat the note as never synced so the next push recreates it.
    public func markNeverSynced(id: String) throws {
        try dbWriter.write { db in
            try db.execute(sql: "UPDATE note SET rev = 0, base_body = NULL, dirty = 1 WHERE id = ?", arguments: [id])
        }
    }
}
