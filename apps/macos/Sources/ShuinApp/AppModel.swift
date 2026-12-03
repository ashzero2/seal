import AppKit
import Foundation
import GRDB
import Observation
import ShuinCore
import ShuinEditor
import ShuinStore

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

struct SidebarRow: Identifiable, Equatable {
    /// Stable across refreshes; also the key for expand/collapse state.
    let id: String
    let item: SidebarItem
    let title: String
    let symbol: String
    let depth: Int
    let hasChildren: Bool
    let isExpanded: Bool
    let count: Int?
    var startsSection = false
    /// As spelled in notes, for tag rows only.
    var tagPath: String?
}

// The editor's view of a save. `failed` means the store refused the write; the text stays on
// screen and the next keystroke retries from the same base.
enum EditorSaveResult {
    case saved
    case merged(body: String)
    case conflicted(body: String, copyID: String)
    case missing
    case failed
}

// Lists are driven by GRDB observations, so every write (sync included) updates the UI.
@MainActor @Observable
final class AppModel {
    let store: NoteStore

    private(set) var sidebar: SidebarItem? = .all
    private(set) var search = ""
    private(set) var sort: NoteSort = .updatedDescending

    private(set) var notes: [Note] = []
    private(set) var counts = SidebarCounts()
    private(set) var tagTree: [TagNode] = []

    var selectedNoteID: String? {
        didSet { if oldValue != selectedNoteID, oldValue != nil { showList() } }
    }
    var focusRequest: String?

    @ObservationIgnored weak var activeEditor: EditorController?
    private(set) var editorFocused = false
    var showingInfo = false
    var sidebarCollapsed = false
    var listCollapsed = false
    var trafficLightsWidth: CGFloat = 84
    var isFocusMode: Bool { listCollapsed && sidebarCollapsed }

    var listPreviewLines = UserDefaults.standard.object(forKey: "listPreviewLines") as? Int ?? 2 {
        didSet { UserDefaults.standard.set(listPreviewLines, forKey: "listPreviewLines") }
    }
    var listShowsDate = UserDefaults.standard.object(forKey: "listShowsDate") as? Bool ?? true {
        didSet { UserDefaults.standard.set(listShowsDate, forKey: "listShowsDate") }
    }
    var listCompact = UserDefaults.standard.bool(forKey: "listCompact") {
        didSet { UserDefaults.standard.set(listCompact, forKey: "listCompact") }
    }

    var showsFormatBar = UserDefaults.standard.bool(forKey: Keys.formatBar) {
        didSet { UserDefaults.standard.set(showsFormatBar, forKey: Keys.formatBar) }
    }
    var editorSettings = EditorSettings.saved() {
        didSet {
            editorSettings.save()
            activeEditor?.apply(settings: editorSettings)
        }
    }
    var appearance = Appearance.saved() {
        didSet { appearance.save(); appearance.apply() }
    }
    var trashRetention = TrashRetention.saved() {
        didSet { trashRetention.save(); purgeOldTrash() }
    }
    var titleScrolledAway = false
    var exportMessage: String?

    private enum Keys {
        static let formatBar = "showsFormatBar"
    }

    /// Returns how many notes were written.
    func exportNotes(to destination: URL) throws -> Int {
        let notes = try store.exportNotes()
        try NotesExport.write(notes, toZip: destination)
        return notes.count
    }

    func purgeOldTrash(now: Date = Date()) {
        guard let days = trashRetention.days else { return }
        if (try? store.purgeTrash(trashedBefore: now.addingTimeInterval(-Double(days) * 86_400))) ?? 0 > 0 {
            sync.noteChanged()
        }
    }

    @ObservationIgnored let defaults: UserDefaults
    /// Per device, like Appearance (ADR-008).
    var themeID: String {
        didSet { if themeID != oldValue { applyTheme() } }
    }
    var customAccent: ThemeColor? {
        didSet { if customAccent != oldValue { applyTheme() } }
    }
    var colors: ShuinColors

    var tagIcons: TagIconChoices
    var editingTag: TagDraft?
    var tagToDelete: TagDeletion?

    var isSearching = false
    var showCounts = false
    /// Absent = the default (Notes and top-level tags open).
    private(set) var toggledGroups: [String: Bool] = [:]

    @ObservationIgnored private var listTask: Task<Void, Never>?
    @ObservationIgnored private var sideTasks: [Task<Void, Never>] = []
    @ObservationIgnored private var pendingSelectionID: String?
    /// What the current view's query returned; `notes` may also hold the open note after it stops matching.
    @ObservationIgnored private var listed: [Note] = []
    /// False until a new view or search has listed once: that first result may drop the open note.
    @ObservationIgnored private var listedOnce = false
    @ObservationIgnored private var saveFailureShown = false
    @ObservationIgnored private var missingNoticeFor: String?

    let sync: SyncController

    init(store: NoteStore, credentials: CredentialStore, defaults: UserDefaults = .standard) {
        self.store = store
        self.defaults = defaults
        self.tagIcons = TagIconChoices(defaults: defaults)
        let saved = Self.savedTheme(defaults)
        themeID = saved.id
        customAccent = saved.accent
        AppTheme.apply(Themes.theme(id: saved.id), accent: saved.accent)
        colors = ShuinColors(AppTheme.surfaces)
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
                        id: id, item: .tag(node.id), title: node.name,
                        symbol: tagIcons.icon(for: node.path)?.symbol ?? "number", depth: depth,
                        hasChildren: !node.children.isEmpty, isExpanded: open, count: count(node.count),
                        startsSection: first, tagPath: node.path))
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

    /// Expanded and collapsed tags keep their state through a rename.
    func moveGroups(_ tag: String, to path: String) {
        let moving = toggledGroups.compactMap { key, open in
            key.hasPrefix("tag:")
                ? TagEdit.renamedPath(String(key.dropFirst(4)), tag: tag, to: path.lowercased()).map { (key, $0, open) }
                : nil
        }
        for (key, _, _) in moving { toggledGroups[key] = nil }
        for (_, moved, open) in moving { toggledGroups["tag:" + moved] = open }
    }

    /// Like `selectSidebar`, but the open note stays open (a renamed tag is the same view).
    func retargetSidebar(_ item: SidebarItem) {
        sidebar = item
        pendingSelectionID = selectedNoteID
        restartListObservation()
    }

    // MARK: Keyboard navigation

    @discardableResult
    func selectAdjacentNote(_ offset: Int) -> String? {
        guard !notes.isEmpty else { return nil }
        let current = notes.firstIndex { $0.id == selectedNoteID } ?? (offset > 0 ? -1 : notes.count)
        let next = min(max(current + offset, 0), notes.count - 1)
        selectedNoteID = notes[next].id
        return selectedNoteID
    }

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
        // An empty note shows in any view while it is open (showList), so only Trash needs leaving.
        if sidebar == .trash || sidebar == nil { selectSidebar(.all) }
        setSearch("")
        guard let note = try? store.createNote(body: "") else { return }
        // Selected in `apply`: selecting a row not yet listed makes SwiftUI's NSTableView re-enter its delegate.
        pendingSelectionID = note.id
        focusRequest = note.id
        sync.noteChanged()
    }

    /// If a sync changed the note since `base`, the store merges, and the editor must adopt the returned text.
    func commitEdit(_ id: String, base: String, text: String) -> EditorSaveResult {
        do {
            let outcome = try store.commitEdit(id: id, base: base, text: text)
            saveFailureShown = false
            sync.noteChanged()
            switch outcome {
            case .saved: return .saved
            case .merged(let body): return .merged(body: body)
            case .conflicted(let body, let copyID):
                sync.post(
                    "A sync changed this note while you were typing. Your text was saved as a “Conflicted copy”.",
                    showsConflicts: true)
                return .conflicted(body: body, copyID: copyID)
            case .missing: return .missing
            }
        } catch {
            // Never pretend a failed write succeeded: the editor keeps the text, but it is not stored.
            if !saveFailureShown {
                saveFailureShown = true
                sync.post(
                    "Shuin couldn't save this note (\(error.localizedDescription)). Your text is still on screen; "
                        + "copy it somewhere safe if this keeps happening.")
            }
            return .failed
        }
    }

    /// The open note became a tombstone while it was being edited.
    func noteMissingWhileEditing(_ id: String) {
        guard missingNoticeFor != id else { return }
        missingNoticeFor = id
        sync.post("This note was deleted, so editing stopped. Its text is still on screen.")
    }

    /// No merge: for callers that are not an editor.
    func edit(_ id: String, _ body: String) {
        do {
            _ = try store.updateBody(id: id, body)
        } catch {
            sync.post("Shuin couldn't save this note (\(error.localizedDescription)).")
        }
        sync.noteChanged()
    }

    func togglePin(_ id: String) {
        guard let note = note(id) else { return }
        try? store.setPinned(id: id, !note.pinned)
        sync.noteChanged()
    }

    /// Deleting without a confirmation lost never-synced notes for good.
    enum DangerAction: Equatable { case emptyTrash, deleteForever(String) }
    var dangerAction: DangerAction?

    func askEmptyTrash() { dangerAction = .emptyTrash }
    func askDeleteForever(_ id: String) { dangerAction = .deleteForever(id) }

    func confirmDanger() {
        guard let action = dangerAction else { return }
        dangerAction = nil
        switch action {
        case .emptyTrash: emptyTrash()
        case .deleteForever(let id): deleteForever(id)
        }
    }

    func trash(_ id: String) { try? store.trash(id: id); sync.noteChanged() }
    func restore(_ id: String) { try? store.restore(id: id); sync.noteChanged() }
    func deleteForever(_ id: String) { try? store.deleteForever(id: id); sync.noteChanged() }
    func emptyTrash() { try? store.emptyTrash(); sync.noteChanged() }

    // MARK: Editor commands

    func setEditorFocused(_ focused: Bool) {
        if editorFocused != focused { editorFocused = focused }
    }

    func format(_ command: FormatCommand) { activeEditor?.apply(command) }

    func copyMarkdown(_ id: String) {
        guard let body = note(id)?.body else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(body, forType: .string)
    }

    func showConflictedCopies() {
        selectSidebar(.all)
        setSearch("Conflicted copy")
    }

    // MARK: Observation

    private func startSidebarObservers() {
        let store = self.store
        sideTasks.append(
            Task { [weak self] in
                do {
                    for try await c in store.observeCounts().values(in: store.dbWriter) { self?.counts = c }
                } catch {
                    NSLog("Shuin: counts observation stopped: %@", String(describing: error))
                }
            })
        sideTasks.append(
            Task { [weak self] in
                do {
                    for try await t in store.observeTagTree().values(in: store.dbWriter) { self?.tagTree = t }
                } catch {
                    NSLog("Shuin: tag tree observation stopped: %@", String(describing: error))
                }
            })
    }

    private func restartListObservation() {
        listTask?.cancel()
        listedOnce = false
        let trimmed = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let observation = store.observeNotes(
            in: (sidebar ?? .all).filter, search: trimmed.isEmpty ? nil : trimmed, sort: sort)
        let store = self.store
        listTask = Task { [weak self] in
            do {
                for try await notes in observation.values(in: store.dbWriter) {
                    self?.apply(notes)
                }
            } catch {
                NSLog("Shuin: note list observation stopped: %@", String(describing: error))
            }
        }
    }

    private func apply(_ notes: [Note]) {
        listed = notes
        showList()
        listedOnce = true
        let ids = Set(self.notes.map(\.id))
        if let pending = pendingSelectionID, ids.contains(pending) {
            pendingSelectionID = nil
            selectedNoteID = pending
            return
        }
        if let selected = selectedNoteID, ids.contains(selected) { return }
        selectedNoteID = self.notes.first?.id
    }

    // Editing a note's tags must not yank it out from under the caret: like Bear, the open note keeps its
    // row until you leave it, even when it no longer matches the view.
    private func showList() {
        var shown = listed
        let open = pendingSelectionID ?? (listedOnce ? selectedNoteID : nil)
        if let open, !shown.contains(where: { $0.id == open }),
            let note = try? store.note(id: open), !note.deleted, note.trashed == (sidebar == .trash)
        {
            let index = notes.firstIndex(where: { $0.id == open }) ?? 0
            shown.insert(note, at: min(index, shown.count))
        }
        notes = shown
    }
}
