import Foundation
import GRDB
import SealCore

/// Local, offline-first storage: notes, derived tags, FTS5 search and smart views.
///
/// Every write re-derives title, preview, open-todo flag and tag rows from `body` using
/// `SealCore.TextRules`, in the same transaction, so derived data can never drift from the body.
public final class NoteStore: Sendable {
    public let dbWriter: any DatabaseWriter

    public init(_ dbWriter: any DatabaseWriter) throws {
        self.dbWriter = dbWriter
        try Self.migrator.migrate(dbWriter)
    }

    /// A WAL-mode database file (concurrent readers, one writer).
    public static func open(at path: String) throws -> NoteStore {
        try NoteStore(DatabasePool(path: path))
    }

    public static func inMemory() throws -> NoteStore {
        try NoteStore(DatabaseQueue())
    }

    // MARK: Schema

    static let migrator: DatabaseMigrator = {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("v1") { db in
            try db.create(table: "note") { t in
                t.primaryKey("id", .text)
                t.column("body", .text).notNull()
                t.column("title", .text).notNull().defaults(to: "")
                t.column("preview", .text).notNull().defaults(to: "")
                t.column("pinned", .boolean).notNull().defaults(to: false)
                t.column("archived", .boolean).notNull().defaults(to: false)
                t.column("trashed", .boolean).notNull().defaults(to: false)
                t.column("deleted", .boolean).notNull().defaults(to: false)
                t.column("has_open_todo", .boolean).notNull().defaults(to: false)
                t.column("created_at", .datetime).notNull()
                t.column("updated_at", .datetime).notNull()
                t.column("trashed_at", .datetime)
                t.column("rev", .integer).notNull().defaults(to: 0)
                t.column("base_body", .text)
                t.column("dirty", .boolean).notNull().defaults(to: false)
            }
            try db.create(index: "note_on_updated_at", on: "note", columns: ["updated_at"])
            try db.create(index: "note_on_dirty", on: "note", columns: ["dirty"], condition: Column("dirty") == true)

            // Derived from body; one row per distinct (case-insensitive) tag per note.
            try db.create(table: "note_tag") { t in
                t.column("note_id", .text).notNull().references("note", onDelete: .cascade)
                t.column("path", .text).notNull()
                t.column("key", .text).notNull()
                t.primaryKey(["note_id", "key"])
            }
            try db.create(index: "note_tag_on_key", on: "note_tag", columns: ["key"])

            // External-content FTS5 index kept in sync with `note` by triggers.
            try db.create(virtualTable: "note_fts", using: FTS5()) { t in
                t.synchronize(withTable: "note")
                t.tokenizer = .unicode61()
                t.column("title")
                t.column("body")
            }

            try db.create(table: "sync_state") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
        }
        return migrator
    }()

    // MARK: Derived data

    struct Derived {
        let title: String
        let preview: String
        let hasOpenTodo: Bool
        let tags: [String]
    }

    static func derive(_ body: String) -> Derived {
        Derived(
            title: TextRules.title(of: body),
            preview: TextRules.preview(of: body),
            hasOpenTodo: TextRules.hasOpenTodo(in: body),
            tags: TextRules.tags(in: body))
    }

    /// Case-insensitive identity of a tag path.
    static func tagKey(_ path: String) -> String { path.lowercased() }

    static func apply(_ d: Derived, to note: inout Note) {
        note.title = d.title
        note.preview = d.preview
        note.hasOpenTodo = d.hasOpenTodo
    }

    static func writeTags(_ db: Database, noteID: String, _ tags: [String]) throws {
        try db.execute(sql: "DELETE FROM note_tag WHERE note_id = ?", arguments: [noteID])
        for path in tags {
            try db.execute(
                sql: "INSERT OR IGNORE INTO note_tag (note_id, path, key) VALUES (?, ?, ?)",
                arguments: [noteID, path, tagKey(path)])
        }
    }

    static func insert(_ db: Database, _ note: Note) throws {
        var note = note
        let d = derive(note.body)
        apply(d, to: &note)
        try note.insert(db)
        try writeTags(db, noteID: note.id, d.tags)
    }

    // MARK: Writes

    @discardableResult
    public func createNote(body: String = "", now: Date = Date()) throws -> Note {
        let note = Note(body: body, createdAt: now)
        return try dbWriter.write { db in
            try Self.insert(db, note)
            return try Note.fetchOne(db, key: note.id)!
        }
    }

    /// Bulk insert (import, tests) in one transaction. Derived data is computed for every note.
    public func insert(_ notes: [Note]) throws {
        try dbWriter.write { db in
            for note in notes { try Self.insert(db, note) }
        }
    }

    /// Replaces a note's body. No-op (and no `updatedAt` bump) if the body is unchanged.
    @discardableResult
    public func updateBody(id: String, _ body: String, now: Date = Date()) throws -> Note? {
        try dbWriter.write { db in
            guard var note = try Note.fetchOne(db, key: id), !note.deleted else { return nil }
            guard note.body != body else { return note }
            try Self.writeBody(db, &note, body, now: now)
            return note
        }
    }

    /// Writes a new body with its derived data. `note` is updated in place.
    static func writeBody(_ db: Database, _ note: inout Note, _ body: String, now: Date) throws {
        let d = derive(body)
        // Most edits do not change the tag set; skipping the rewrite avoids waking tag-tree
        // observers (and a DELETE + INSERT per keystroke-autosave).
        let tagsChanged = TextRules.tags(in: note.body) != d.tags
        // updateChanges writes only the columns that differ, so observers of other columns
        // (e.g. the tag tree, which reads trashed/archived but not body) are not woken.
        _ = try note.updateChanges(db) {
            $0.body = body
            apply(d, to: &$0)
            $0.updatedAt = now
            $0.dirty = true
        }
        if tagsChanged { try writeTags(db, noteID: note.id, d.tags) }
    }

    public func setPinned(id: String, _ pinned: Bool) throws { try modify(id) { $0.pinned = pinned } }
    public func setArchived(id: String, _ archived: Bool) throws { try modify(id) { $0.archived = archived } }

    public func trash(id: String, now: Date = Date()) throws {
        try modify(id) {
            $0.trashed = true; $0.trashedAt = now
        }
    }

    public func restore(id: String) throws {
        try modify(id) {
            $0.trashed = false; $0.trashedAt = nil
        }
    }

    /// Flag changes mark the note dirty for sync but deliberately do not bump `updatedAt`
    /// (modified date means "content last edited").
    private func modify(_ id: String, _ change: (inout Note) -> Void) throws {
        try dbWriter.write { db in
            guard var note = try Note.fetchOne(db, key: id), !note.deleted else { return }
            change(&note)
            note.dirty = true
            try note.update(db)
        }
    }

    /// Permanently deletes. A note the server has never seen is simply removed; a synced note
    /// becomes a tombstone (empty body, `deleted = true`) so the deletion can be pushed.
    public func deleteForever(id: String) throws {
        try dbWriter.write { db in try Self.deleteForever(db, id: id) }
    }

    public func emptyTrash() throws {
        try dbWriter.write { db in
            let ids = try String.fetchAll(db, sql: "SELECT id FROM note WHERE trashed = 1 AND deleted = 0")
            for id in ids { try Self.deleteForever(db, id: id) }
        }
    }

    private static func deleteForever(_ db: Database, id: String) throws {
        guard var note = try Note.fetchOne(db, key: id), !note.deleted else { return }
        if note.rev == 0 {
            _ = try note.delete(db)  // tags cascade; FTS follows via triggers
        } else {
            note.deleted = true
            note.body = ""
            note.title = ""
            note.preview = ""
            note.hasOpenTodo = false
            note.dirty = true
            try note.update(db)
            try writeTags(db, noteID: id, [])
        }
    }

    /// Records a successful push/pull: the server now has `body` at `rev`.
    public func markSynced(id: String, rev: Int, baseBody: String) throws {
        try dbWriter.write { db in
            try db.execute(
                sql: "UPDATE note SET rev = ?, base_body = ?, dirty = 0 WHERE id = ?",
                arguments: [rev, baseBody, id])
        }
    }

    // MARK: Reads

    public func note(id: String) throws -> Note? {
        try dbWriter.read { db in try Note.fetchOne(db, key: id) }
    }

    public func dirtyNotes() throws -> [Note] {
        try dbWriter.read { db in try Note.filter(Column("dirty") == true).fetchAll(db) }
    }

    /// Notes for a sidebar selection, optionally narrowed by a full-text search. With a search the
    /// result is ordered by relevance; otherwise pinned first, then `sort`.
    public func notes(
        in filter: NoteFilter = .all,
        search: String? = nil,
        sort: NoteSort = .updatedDescending,
        limit: Int? = nil,
        now: Date = Date(),
        calendar: Calendar = .current
    ) throws -> [Note] {
        let startOfToday = calendar.startOfDay(for: now)
        return try dbWriter.read { db in
            try Self.fetchNotes(
                db, filter: filter, search: search, sort: sort, limit: limit, startOfToday: startOfToday)
        }
    }

    /// Re-delivers the list whenever any relevant table changes (for UI binding).
    public func observeNotes(
        in filter: NoteFilter = .all,
        search: String? = nil,
        sort: NoteSort = .updatedDescending
    ) -> ValueObservation<ValueReducers.Fetch<[Note]>> {
        ValueObservation.tracking { db in
            try Self.fetchNotes(
                db, filter: filter, search: search, sort: sort, limit: nil,
                startOfToday: Calendar.current.startOfDay(for: Date()))
        }
    }

    public func counts(now: Date = Date(), calendar: Calendar = .current) throws -> SidebarCounts {
        let startOfToday = calendar.startOfDay(for: now)
        return try dbWriter.read { db in try Self.fetchCounts(db, startOfToday: startOfToday) }
    }

    public func observeCounts() -> ValueObservation<ValueReducers.Fetch<SidebarCounts>> {
        ValueObservation.tracking { db in
            try Self.fetchCounts(db, startOfToday: Calendar.current.startOfDay(for: Date()))
        }
    }

    public func tagTree() throws -> [TagNode] {
        try dbWriter.read { db in try Self.fetchTagTree(db) }
    }

    public func observeTagTree() -> ValueObservation<ValueReducers.Fetch<[TagNode]>> {
        ValueObservation.tracking { db in try Self.fetchTagTree(db) }
    }

    // MARK: Query building

    private struct Clause {
        var sql: String
        var arguments: StatementArguments
    }

    private static func clause(for filter: NoteFilter, startOfToday: Date) -> Clause {
        let visible = "note.deleted = 0 AND note.trashed = 0 AND note.archived = 0"
        switch filter {
        case .all:
            return Clause(sql: visible, arguments: [])
        case .untagged:
            return Clause(
                sql: visible + " AND NOT EXISTS (SELECT 1 FROM note_tag t WHERE t.note_id = note.id)", arguments: [])
        case .todo:
            return Clause(sql: visible + " AND note.has_open_todo = 1", arguments: [])
        case .today:
            return Clause(sql: visible + " AND note.updated_at >= ?", arguments: [startOfToday])
        case .pinned:
            return Clause(sql: visible + " AND note.pinned = 1", arguments: [])
        case .archive:
            return Clause(sql: "note.deleted = 0 AND note.archived = 1 AND note.trashed = 0", arguments: [])
        case .trash:
            return Clause(sql: "note.deleted = 0 AND note.trashed = 1", arguments: [])
        case .tag(let path):
            let key = tagKey(path)
            let descendants =
                key
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "%", with: "\\%")
                .replacingOccurrences(of: "_", with: "\\_") + "/%"
            return Clause(
                sql: visible + " AND EXISTS (SELECT 1 FROM note_tag t WHERE t.note_id = note.id"
                    + " AND (t.key = ? OR t.key LIKE ? ESCAPE '\\'))",
                arguments: [key, descendants])
        }
    }

    private static func fetchNotes(
        _ db: Database, filter: NoteFilter, search: String?, sort: NoteSort, limit: Int?, startOfToday: Date
    ) throws -> [Note] {
        let clause = clause(for: filter, startOfToday: startOfToday)
        var sql = "SELECT note.* FROM note"
        var arguments = clause.arguments
        var conditions = [clause.sql]
        var order: String

        if let search, let pattern = FTS5Pattern(matchingAllPrefixesIn: search) {
            sql += " JOIN note_fts ON note_fts.rowid = note.rowid"
            conditions.append("note_fts MATCH ?")
            arguments += [pattern]
            order = "note_fts.rank"
        } else {
            switch sort {
            case .updatedDescending: order = "note.updated_at DESC"
            case .createdDescending: order = "note.created_at DESC"
            case .titleAscending: order = "note.title COLLATE NOCASE ASC, note.updated_at DESC"
            }
            order = filter == .trash ? "note.trashed_at DESC" : "note.pinned DESC, " + order
        }

        sql += " WHERE " + conditions.joined(separator: " AND ") + " ORDER BY " + order
        if let limit { sql += " LIMIT \(limit)" }
        return try Note.fetchAll(db, sql: sql, arguments: arguments)
    }

    private static func fetchCounts(_ db: Database, startOfToday: Date) throws -> SidebarCounts {
        let live = "NOT note.trashed AND NOT note.archived"
        let row = try Row.fetchOne(
            db,
            sql: """
                SELECT
                  COALESCE(SUM(CASE WHEN \(live) THEN 1 ELSE 0 END), 0) AS c_all,
                  COALESCE(SUM(CASE WHEN \(live) AND NOT EXISTS (SELECT 1 FROM note_tag t WHERE t.note_id = note.id) THEN 1 ELSE 0 END), 0) AS c_untagged,
                  COALESCE(SUM(CASE WHEN \(live) AND note.has_open_todo THEN 1 ELSE 0 END), 0) AS c_todo,
                  COALESCE(SUM(CASE WHEN \(live) AND note.updated_at >= ? THEN 1 ELSE 0 END), 0) AS c_today,
                  COALESCE(SUM(CASE WHEN \(live) AND note.pinned THEN 1 ELSE 0 END), 0) AS c_pinned,
                  COALESCE(SUM(CASE WHEN note.trashed THEN 1 ELSE 0 END), 0) AS c_trash
                FROM note WHERE note.deleted = 0
                """, arguments: [startOfToday])
        guard let row else { return SidebarCounts() }
        return SidebarCounts(
            all: row["c_all"], untagged: row["c_untagged"], todo: row["c_todo"],
            today: row["c_today"], pinned: row["c_pinned"], trash: row["c_trash"])
    }

    // MARK: Tag tree

    private final class Builder {
        var display: String
        var notes = Set<Int64>()  // note rowids: cheaper to hash than UUID strings
        var children = [String: Builder]()
        init(display: String) { self.display = display }
    }

    private static func fetchTagTree(_ db: Database) throws -> [TagNode] {
        // Positional columns on a cursor: avoids allocating a Row dictionary per tag occurrence.
        let cursor = try Row.fetchCursor(
            db,
            sql: """
                SELECT t.path, n.rowid
                FROM note_tag t JOIN note n ON n.id = t.note_id
                WHERE n.deleted = 0 AND n.trashed = 0 AND n.archived = 0
                """)
        let root = Builder(display: "")
        while let row = try cursor.next() {
            let path: String = row[0]
            let noteID: Int64 = row[1]
            var node = root
            for segment in path.split(separator: "/", omittingEmptySubsequences: true) {
                let key = segment.lowercased()
                let child: Builder
                if let existing = node.children[key] {
                    child = existing
                } else {
                    child = Builder(display: String(segment))
                    node.children[key] = child
                }
                // Several spellings can share a key (#Work / #work): pick one deterministically.
                if segment < child.display { child.display = String(segment) }
                child.notes.insert(noteID)
                node = child
            }
        }
        func build(_ builder: Builder, parentKey: String, parentPath: String) -> [TagNode] {
            builder.children
                .map { key, child -> TagNode in
                    let id = parentKey.isEmpty ? key : parentKey + "/" + key
                    let path = parentPath.isEmpty ? child.display : parentPath + "/" + child.display
                    return TagNode(
                        id: id, name: child.display, path: path, count: child.notes.count,
                        children: build(child, parentKey: id, parentPath: path))
                }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return build(root, parentKey: "", parentPath: "")
    }
}
