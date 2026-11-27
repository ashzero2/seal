import Foundation
import GRDB
import Observation
import SealStore

/// A row in the sidebar. Tags are identified by their lower-cased path (`TagNode.id`).
enum SidebarItem: Hashable {
    case all, untagged, todo, today, pinned, trash
    case tag(String)

    var filter: NoteFilter {
        switch self {
        case .all: .all
        case .untagged: .untagged
        case .todo: .todo
        case .today: .today
        case .pinned: .pinned
        case .trash: .trash
        case .tag(let path): .tag(path)
        }
    }

    var title: String {
        switch self {
        case .all: "Notes"
        case .untagged: "Untagged"
        case .todo: "Todo"
        case .today: "Today"
        case .pinned: "Pinned"
        case .trash: "Trash"
        case .tag(let path): "#" + path
        }
    }

    var symbol: String {
        switch self {
        case .all: "note.text"
        case .untagged: "tag.slash"
        case .todo: "checklist"
        case .today: "calendar"
        case .pinned: "pin"
        case .trash: "trash"
        case .tag: "number"
        }
    }
}

extension TagNode {
    /// `List`/`OutlineGroup` want nil for leaves.
    var optionalChildren: [TagNode]? { children.isEmpty ? nil : children }
}

/// App state: sidebar selection, search, the visible notes, and the selected note. Lists are driven
/// by GRDB observations, so every write (including from sync later) updates the UI.
@MainActor @Observable
final class AppModel {
    let store: NoteStore

    private(set) var sidebar: SidebarItem? = .all
    private(set) var search = ""
    private(set) var sort: NoteSort = .updatedDescending

    private(set) var notes: [Note] = []
    private(set) var counts = SidebarCounts()
    private(set) var tagTree: [TagNode] = []

    var selectedNoteID: String?
    /// Set when a note was just created so the editor takes keyboard focus once.
    var focusRequest: String?

    @ObservationIgnored private var listTask: Task<Void, Never>?
    @ObservationIgnored private var sideTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var pendingSelectionID: String?

    let sync: SyncController

    init(store: NoteStore, credentials: CredentialStore) {
        self.store = store
        self.sync = SyncController(store: store, credentialStore: credentials)
        startSidebarObservers()
        restartListObservation()
    }

    // MARK: Derived UI state

    var title: String { (sidebar ?? .all).title }
    var isTrash: Bool { sidebar == .trash }

    var selectedNote: Note? {
        guard let id = selectedNoteID else { return nil }
        return notes.first { $0.id == id }
    }

    // MARK: Navigation

    func selectSidebar(_ item: SidebarItem?) {
        guard item != sidebar else { return }
        sidebar = item
        selectedNoteID = nil
        restartListObservation()
    }

    func setSearch(_ text: String) {
        guard text != search else { return }
        search = text
        restartListObservation()
    }

    func setSort(_ sort: NoteSort) {
        guard sort != self.sort else { return }
        self.sort = sort
        restartListObservation()
    }

    // MARK: Note actions

    func note(_ id: String) -> Note? { try? store.note(id: id) }

    func newNote() {
        // Inside a tag, new notes start tagged (Bear behaviour).
        var body = ""
        if case .tag(let path)? = sidebar { body = "\n#\(path)" }
        // Make sure the new note will be visible: views that cannot contain an empty, untagged
        // note fall back to Notes, and an active search is cleared.
        switch sidebar {
        case .trash?, .untagged?, .todo?, .pinned?, nil: selectSidebar(.all)
        default: break
        }
        setSearch("")
        guard let note = try? store.createNote(body: body) else { return }
        // Selected when the list delivers the row (see `apply`), never before: selecting a row
        // that does not exist yet makes SwiftUI's NSTableView re-enter its delegate.
        pendingSelectionID = note.id
        focusRequest = note.id
        sync.noteChanged()
    }

    /// Saves what the user typed. `base` is the body the editor last agreed on with the store; if
    /// a sync changed the note since, the store merges rather than overwrites (see
    /// `NoteStore.commitEdit`), and the editor must adopt the returned text.
    func commitEdit(_ id: String, base: String, text: String) -> EditOutcome {
        let outcome = (try? store.commitEdit(id: id, base: base, text: text)) ?? .saved
        if case .conflicted = outcome {
            sync.post("A sync changed this note while you were typing. Your text was saved as a “Conflicted copy”.", showsConflicts: true)
        }
        sync.noteChanged()
        return outcome
    }

    /// Replaces a note's body outright (no merge). For callers that are not an editor.
    func edit(_ id: String, _ body: String) {
        _ = try? store.updateBody(id: id, body)
        sync.noteChanged()
    }

    func togglePin(_ id: String) {
        guard let note = note(id) else { return }
        try? store.setPinned(id: id, !note.pinned)
        sync.noteChanged()
    }

    func trash(_ id: String) { try? store.trash(id: id); sync.noteChanged() }
    func restore(_ id: String) { try? store.restore(id: id); sync.noteChanged() }
    func deleteForever(_ id: String) { try? store.deleteForever(id: id); sync.noteChanged() }
    func emptyTrash() { try? store.emptyTrash(); sync.noteChanged() }

    /// Shows the conflicted copies: switches to Notes and searches for them.
    func showConflictedCopies() {
        selectSidebar(.all)
        setSearch("Conflicted copy")
    }

    // MARK: Observation

    private func startSidebarObservers() {
        let store = self.store
        sideTasks.append(Task { [weak self] in
            do { for try await c in store.observeCounts().values(in: store.dbWriter) { self?.counts = c } } catch {}
        })
        sideTasks.append(Task { [weak self] in
            do { for try await t in store.observeTagTree().values(in: store.dbWriter) { self?.tagTree = t } } catch {}
        })
    }

    private func restartListObservation() {
        listTask?.cancel()
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let observation = store.observeNotes(
            in: (sidebar ?? .all).filter, search: trimmed.isEmpty ? nil : trimmed, sort: sort)
        let store = self.store
        listTask = Task { [weak self] in
            do {
                for try await notes in observation.values(in: store.dbWriter) {
                    self?.apply(notes)
                }
            } catch {}
        }
    }

    private func apply(_ notes: [Note]) {
        self.notes = notes
        let ids = Set(notes.map(\.id))
        if let pending = pendingSelectionID, ids.contains(pending) {
            pendingSelectionID = nil
            selectedNoteID = pending
            return
        }
        if let selected = selectedNoteID, ids.contains(selected) { return }
        selectedNoteID = notes.first?.id
    }
}
