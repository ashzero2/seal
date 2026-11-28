import AppKit
import Foundation
import GRDB
import Observation
import SealCore
import SealEditor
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
        case .all: "doc.text"
        case .untagged: "tag.slash"
        case .todo: "checkmark.square"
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

/// One visible row of the sidebar, already flattened from the Notes group and the tag tree.
struct SidebarRow: Identifiable, Equatable {
    /// Stable across refreshes; also the key for expand/collapse state.
    let id: String
    let item: SidebarItem
    let title: String
    let symbol: String
    let depth: Int
    let hasChildren: Bool
    let isExpanded: Bool
    /// Shown only when the user turns on counts.
    let count: Int?
    /// First row of the Tags section: drawn with extra space above it.
    var startsSection = false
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

    /// The editor that formatting commands go to (set by the editor view).
    @ObservationIgnored weak var activeEditor: EditorController?
    /// True while the editor has keyboard focus; the format bar is shown only then.
    private(set) var editorFocused = false
    /// The note-info popover is open.
    var showingInfo = false
    /// Mirrors the window's sidebar split item. When it is hidden the note list becomes the
    /// leftmost column and its header makes room for the window buttons.
    var sidebarCollapsed = false
    /// Mirrors the note list's split item (hidden in focus mode).
    var listCollapsed = false
    /// Focus mode: only the editor shows, so its header makes room for the window buttons.
    var isFocusMode: Bool { listCollapsed && sidebarCollapsed }

    // Note list display options (the "Notes ⌄" menu). Remembered.
    /// Lines of preview under each title: 0 (title only) to 3.
    var listPreviewLines = UserDefaults.standard.object(forKey: "listPreviewLines") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(listPreviewLines, forKey: "listPreviewLines") }
    }
    var listShowsDate = UserDefaults.standard.object(forKey: "listShowsDate") as? Bool ?? true {
        didSet { UserDefaults.standard.set(listShowsDate, forKey: "listShowsDate") }
    }
    /// Tighter rows: less padding, for long lists.
    var listCompact = UserDefaults.standard.bool(forKey: "listCompact") {
        didSet { UserDefaults.standard.set(listCompact, forKey: "listCompact") }
    }

    /// The floating format bar, shown and hidden with the capsule's BIU button. Remembered.
    var showsFormatBar = UserDefaults.standard.bool(forKey: Keys.formatBar) {
        didSet { UserDefaults.standard.set(showsFormatBar, forKey: Keys.formatBar) }
    }
    /// Editor font, size and line width (Settings › Editor). Remembered; applied live.
    var editorSettings = AppModel.loadEditorSettings() {
        didSet {
            AppModel.save(editorSettings)
            activeEditor?.apply(settings: editorSettings)
        }
    }
    /// The note's first line has scrolled up out of view, so the top bar shows the title instead.
    var titleScrolledAway = false

    private enum Keys {
        static let formatBar = "showsFormatBar"
        static let font = "editorFont", size = "editorFontSize", width = "editorLineWidth"
    }

    private static func loadEditorSettings() -> EditorSettings {
        let d = UserDefaults.standard
        var s = EditorSettings()
        switch d.string(forKey: Keys.font) ?? "system" {
        case "serif": s.font = .serif
        case "mono": s.font = .monospaced
        case let v where v.hasPrefix("family:"): s.font = .family(String(v.dropFirst("family:".count)))
        default: s.font = .system
        }
        if d.object(forKey: Keys.size) != nil { s.size = min(28, max(12, CGFloat(d.double(forKey: Keys.size)))) }
        if d.object(forKey: Keys.width) != nil {
            s.lineWidth = min(1200, max(480, CGFloat(d.double(forKey: Keys.width))))
        }
        return s
    }

    private static func save(_ s: EditorSettings) {
        let d = UserDefaults.standard
        let font: String
        switch s.font {
        case .system: font = "system"
        case .serif: font = "serif"
        case .monospaced: font = "mono"
        case .family(let name): font = "family:" + name
        }
        d.set(font, forKey: Keys.font)
        d.set(Double(s.size), forKey: Keys.size)
        d.set(Double(s.lineWidth), forKey: Keys.width)
    }

    /// The note list's search field is open.
    var isSearching = false
    /// Sidebar option: show note counts next to each row.
    var showCounts = false
    /// Expand/collapse choices by row id. Absent = the default (Notes and top-level tags open).
    private(set) var toggledGroups: [String: Bool] = [:]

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

    // MARK: Sidebar rows

    private func isExpanded(_ id: String, default value: Bool) -> Bool { toggledGroups[id] ?? value }

    /// The sidebar, flattened: Notes (with its smart views), Trash, then the tag tree. Collapsed
    /// groups contribute no children.
    var sidebarRows: [SidebarRow] {
        func count(_ n: Int) -> Int? { showCounts ? n : nil }
        var rows: [SidebarRow] = []

        let notesOpen = isExpanded("notes", default: true)
        rows.append(
            SidebarRow(
                id: "notes", item: .all, title: "Notes", symbol: "doc.text", depth: 0,
                hasChildren: true, isExpanded: notesOpen, count: count(counts.all)))
        if notesOpen {
            for (item, n) in [
                (SidebarItem.untagged, counts.untagged), (.todo, counts.todo), (.today, counts.today),
                (.pinned, counts.pinned),
            ] {
                rows.append(
                    SidebarRow(
                        id: item.title, item: item, title: item.title, symbol: item.symbol, depth: 1,
                        hasChildren: false, isExpanded: false, count: count(n)))
            }
        }
        rows.append(
            SidebarRow(
                id: "trash", item: .trash, title: "Trash", symbol: "trash", depth: 0,
                hasChildren: false, isExpanded: false, count: count(counts.trash)))

        var first = true
        func walk(_ nodes: [TagNode], depth: Int) {
            for node in nodes {
                let id = "tag:" + node.id
                let open = isExpanded(id, default: depth == 0)
                rows.append(
                    SidebarRow(
                        id: id, item: .tag(node.id), title: node.name, symbol: "number", depth: depth,
                        hasChildren: !node.children.isEmpty, isExpanded: open, count: count(node.count),
                        startsSection: first))
                first = false
                if open { walk(node.children, depth: depth + 1) }
            }
        }
        walk(tagTree, depth: 0)
        return rows
    }

    func toggleGroup(_ row: SidebarRow) {
        toggledGroups[row.id] = !row.isExpanded
    }

    func collapseAllTags() {
        func mark(_ nodes: [TagNode]) {
            for n in nodes { toggledGroups["tag:" + n.id] = false; mark(n.children) }
        }
        mark(tagTree)
    }

    func expandAllTags() {
        func mark(_ nodes: [TagNode]) {
            for n in nodes { toggledGroups["tag:" + n.id] = true; mark(n.children) }
        }
        mark(tagTree)
    }

    // MARK: Keyboard navigation

    /// Moves the note selection by `offset` rows (clamped). Returns the newly selected id.
    @discardableResult
    func selectAdjacentNote(_ offset: Int) -> String? {
        guard !notes.isEmpty else { return nil }
        let current = notes.firstIndex { $0.id == selectedNoteID } ?? (offset > 0 ? -1 : notes.count)
        let next = min(max(current + offset, 0), notes.count - 1)
        selectedNoteID = notes[next].id
        return selectedNoteID
    }

    /// Moves the sidebar selection through the *visible* rows.
    func selectAdjacentSidebarRow(_ offset: Int) {
        let rows = sidebarRows
        guard !rows.isEmpty else { return }
        let current = rows.firstIndex { $0.item == sidebar } ?? (offset > 0 ? -1 : rows.count)
        selectSidebar(rows[min(max(current + offset, 0), rows.count - 1)].item)
    }

    func openSearch() { isSearching = true }

    func closeSearch() {
        isSearching = false
        setSearch("")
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
            sync.post(
                "A sync changed this note while you were typing. Your text was saved as a “Conflicted copy”.",
                showsConflicts: true)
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

    // MARK: Editor commands

    func setEditorFocused(_ focused: Bool) {
        if editorFocused != focused { editorFocused = focused }
    }

    /// Applies a formatting command (bold, list, heading...) in the editor.
    func format(_ command: FormatCommand) { activeEditor?.apply(command) }

    func copyMarkdown(_ id: String) {
        guard let body = note(id)?.body else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(body, forType: .string)
    }

    /// Shows the conflicted copies: switches to Notes and searches for them.
    func showConflictedCopies() {
        selectSidebar(.all)
        setSearch("Conflicted copy")
    }

    // MARK: Observation

    private func startSidebarObservers() {
        let store = self.store
        sideTasks.append(
            Task { [weak self] in
                do { for try await c in store.observeCounts().values(in: store.dbWriter) { self?.counts = c } } catch {}
            })
        sideTasks.append(
            Task { [weak self] in
                do { for try await t in store.observeTagTree().values(in: store.dbWriter) { self?.tagTree = t } } catch
                {}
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
