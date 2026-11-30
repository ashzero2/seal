import Foundation
import GRDB

public struct Note: Codable, Equatable, Sendable, Identifiable, FetchableRecord, PersistableRecord {
    public static let databaseTableName = "note"

    public var id: String
    public var body: String
    public var title: String
    public var preview: String
    public var pinned: Bool
    public var archived: Bool
    public var trashed: Bool
    // Tombstone until the deletion is pushed.
    public var deleted: Bool
    public var hasOpenTodo: Bool
    public var createdAt: Date
    public var updatedAt: Date
    public var trashedAt: Date?
    // 0 = never synced.
    public var rev: Int
    // Body and flags as of `rev`: the merge base on conflict.
    public var baseBody: String?
    public var basePinned: Bool?
    public var baseArchived: Bool?
    public var baseTrashed: Bool?
    public var dirty: Bool

    enum CodingKeys: String, CodingKey {
        case id, body, title, preview, pinned, archived, trashed, deleted, rev, dirty
        case hasOpenTodo = "has_open_todo"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case trashedAt = "trashed_at"
        case baseBody = "base_body"
        case basePinned = "base_pinned"
        case baseArchived = "base_archived"
        case baseTrashed = "base_trashed"
    }

    public init(
        id: String = UUID().uuidString.lowercased(),
        body: String = "",
        pinned: Bool = false,
        archived: Bool = false,
        trashed: Bool = false,
        createdAt: Date = Date(),
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.body = body
        self.title = ""
        self.preview = ""
        self.pinned = pinned
        self.archived = archived
        self.trashed = trashed
        self.deleted = false
        self.hasOpenTodo = false
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
        self.trashedAt = trashed ? (updatedAt ?? createdAt) : nil
        self.rev = 0
        self.baseBody = nil
        self.basePinned = nil
        self.baseArchived = nil
        self.baseTrashed = nil
        self.dirty = true
    }

    /// Records the server's state as the new merge base.
    mutating func rebase(rev: Int, body: String, pinned: Bool, archived: Bool, trashed: Bool) {
        self.rev = rev
        baseBody = body
        basePinned = pinned
        baseArchived = archived
        baseTrashed = trashed
    }
}

public struct TagNode: Identifiable, Equatable, Sendable {
    // Lower-cased so #Work and #work share one node.
    public let id: String
    public let name: String
    public let path: String
    // Distinct notes, including those tagged only with a descendant.
    public var count: Int
    public var children: [TagNode]
}

public enum NoteFilter: Equatable, Sendable {
    case all, untagged, todo, today, pinned, archive, trash
    // Includes descendants: `.tag("work")` matches `work/projects`.
    case tag(String)
}

public enum NoteSort: Equatable, Sendable {
    case updatedDescending, createdDescending, titleAscending
}

public struct ExportedNote: Equatable, Sendable {
    public let fileName: String
    public let body: String

    public init(fileName: String, body: String) {
        self.fileName = fileName; self.body = body
    }
}

public struct SidebarCounts: Equatable, Sendable {
    public var all = 0, untagged = 0, todo = 0, today = 0, pinned = 0, trash = 0

    public init(all: Int = 0, untagged: Int = 0, todo: Int = 0, today: Int = 0, pinned: Int = 0, trash: Int = 0) {
        self.all = all; self.untagged = untagged; self.todo = todo
        self.today = today; self.pinned = pinned; self.trash = trash
    }
}
