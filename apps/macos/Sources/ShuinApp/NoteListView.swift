import ShuinStore
import SwiftUI

/// Custom rows, not a system `List`: the selection must be a neutral fill, not accent blue.
struct NoteListView: View {
    @Environment(\.shuinColors) private var palette
    @Environment(AppModel.self) private var model
    @FocusState private var listFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            NoteListHeader()
            if model.isSearching { NoteSearchField() }
            list
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { NoticeBanner() }
        .background(palette.list)
        .confirmationDialog(
            model.dangerAction == .emptyTrash ? "Empty Trash?" : "Delete this note permanently?",
            isPresented: Binding(
                get: { model.dangerAction != nil },
                set: { if !$0 { model.dangerAction = nil } }),
            titleVisibility: .visible
        ) {
            if model.dangerAction == .emptyTrash {
                Button("Empty Trash", role: .destructive) { model.confirmDanger() }
            } else {
                Button("Delete Permanently", role: .destructive) { model.confirmDanger() }
            }
        } message: {
            Text("A note that has never synced is gone for good.")
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                // Re-render once a minute so "5 minutes ago" does not go stale.
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.notes.enumerated()), id: \.element.id) { index, note in
                            let selected = note.id == model.selectedNoteID
                            let nextSelected =
                                index + 1 < model.notes.count && model.notes[index + 1].id == model.selectedNoteID
                            NoteRowView(
                                note: note, selected: selected, now: context.date,
                                showsSeparator: index + 1 < model.notes.count && !selected && !nextSelected,
                                style: NoteRowStyle(
                                    previewLines: model.listPreviewLines, showsDate: model.listShowsDate,
                                    compact: model.listCompact)
                            )
                            .id(note.id)
                            .onTapGesture {
                                listFocused = true
                                model.selectedNoteID = note.id
                            }
                            .contextMenu { NoteContextMenu(note: note) }
                        }
                    }
                    .padding(.horizontal, Space.s)
                    .padding(.bottom, Space.l)
                }
            }
            .onChange(of: model.selectedNoteID) { _, id in
                if let id { proxy.scrollTo(id) }
            }
        }
        .overlay { if model.notes.isEmpty { EmptyListState() } }
        .focusable()
        .focusEffectDisabled()
        .focused($listFocused)
        .onKeyPress(.upArrow) {
            model.selectAdjacentNote(-1); return .handled
        }
        .onKeyPress(.downArrow) {
            model.selectAdjacentNote(1); return .handled
        }
        .onKeyPress(.return) {
            guard let id = model.selectedNoteID else { return .ignored }
            model.focusRequest = id
            return .handled
        }
        .accessibilityLabel("Notes")
    }
}

// MARK: Header

struct NoteListHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.s) {
            Menu {
                Picker("Sort By", selection: Binding(get: { model.sort }, set: { model.setSort($0) })) {
                    Text("Date Modified").tag(NoteSort.updatedDescending)
                    Text("Date Created").tag(NoteSort.createdDescending)
                    Text("Title").tag(NoteSort.titleAscending)
                }
                .pickerStyle(.inline)
                Divider()
                Picker(
                    "Preview", selection: Binding(get: { model.listPreviewLines }, set: { model.listPreviewLines = $0 })
                ) {
                    Text("Title Only").tag(0)
                    Text("1 Line").tag(1)
                    Text("2 Lines").tag(2)
                    Text("3 Lines").tag(3)
                }
                Toggle("Show Date", isOn: Binding(get: { model.listShowsDate }, set: { model.listShowsDate = $0 }))
                Toggle("Compact Rows", isOn: Binding(get: { model.listCompact }, set: { model.listCompact = $0 }))
                if model.isTrash {
                    Divider()
                    Button("Empty Trash…", role: .destructive) { model.askEmptyTrash() }
                        .disabled(model.notes.isEmpty)
                }
            } label: {
                // A Menu flattens its label to image + title, so no chevron here: the system indicator adds it.
                Text(model.title)
                    .font(.system(size: TypeScale.listHeader, weight: .bold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 170, alignment: .leading)  // long tag paths truncate, not push the buttons
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .fixedSize()  // hug the title so the "⌄" sits next to it, not at the far edge
            .help("Sort and view options")

            Spacer(minLength: Space.s)

            HeaderIconButton(systemName: "square.and.pencil", help: "New Note (⌘N)") { model.newNote() }
            HeaderIconButton(systemName: "magnifyingglass", help: "Search (⇧⌘F)", active: model.isSearching) {
                if model.isSearching { model.closeSearch() } else { model.openSearch() }
            }
        }
        // With the sidebar hidden this is the leftmost column, so it makes room for the window buttons.
        .padding(.leading, model.sidebarCollapsed ? model.trafficLightsWidth : Space.m)
        .padding(.trailing, Space.m)
        .frame(height: Chrome.headerHeight)
        .background(WindowDragArea())
        .animation(.snappy(duration: 0.2), value: model.sidebarCollapsed)
    }
}

struct NoteSearchField: View {
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search", text: Binding(get: { model.search }, set: { model.setSearch($0) }))
                .textFieldStyle(.plain)
                .focused($focused)
                .onExitCommand { model.closeSearch() }
                .onSubmit { if let id = model.selectedNoteID { model.focusRequest = id } }
            if !model.search.isEmpty {
                Button {
                    model.setSearch("")
                } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(Color.fieldFill, in: RoundedRectangle(cornerRadius: Radius.field))
        .padding(.horizontal, Space.m)
        .padding(.bottom, Space.s)
        .onAppear { focused = true }
    }
}

// MARK: Rows

struct NoteRowStyle: Equatable {
    var previewLines = 2
    var showsDate = true
    var compact = false
}

struct NoteRowView: View {
    let note: Note
    let selected: Bool
    let now: Date
    let showsSeparator: Bool
    var style = NoteRowStyle()

    var body: some View {
        VStack(alignment: .leading, spacing: style.compact ? 2 : 4) {
            HStack(spacing: 4) {
                Text(note.title.isEmpty ? "Untitled" : note.title)
                    .font(.system(size: TypeScale.noteTitle, weight: .semibold))
                    .lineLimit(1)
                // With no date line, the pin moves up next to the title.
                if note.pinned && !style.showsDate { pin }
            }
            if style.previewLines > 0 {
                // Reserve the lines so every row is the same height and the list does not jump.
                Text(note.preview.isEmpty ? " " : note.preview)
                    .font(.system(size: TypeScale.notePreview))
                    .foregroundStyle(.secondary)
                    .lineLimit(style.previewLines, reservesSpace: true)
            }
            if style.showsDate {
                HStack(spacing: 4) {
                    Text(RelativeDate.string(for: note.updatedAt, now: now))
                    if note.pinned { pin }
                }
                .font(.system(size: TypeScale.noteDate))
                .foregroundStyle(.tertiary)
                .padding(.top, 1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.m)
        .padding(.vertical, style.compact ? 7 : 12)
        .background(selected ? Color.selectionFill : .clear, in: RoundedRectangle(cornerRadius: Radius.card))
        .overlay(alignment: .bottom) {
            if showsSeparator {
                Rectangle().fill(Color.hairline).frame(height: 1).padding(.horizontal, Space.m)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            "\(note.title.isEmpty ? "Untitled" : note.title). \(note.preview). \(RelativeDate.string(for: note.updatedAt, now: now))\(note.pinned ? ". Pinned" : "")"
        )
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    private var pin: some View {
        Image(systemName: "pin.fill").imageScale(.small).foregroundStyle(.tertiary)
    }
}

struct NoteContextMenu: View {
    @Environment(AppModel.self) private var model
    let note: Note

    var body: some View {
        if note.trashed {
            Button("Restore") { model.restore(note.id) }
            Button("Delete Permanently", role: .destructive) { model.askDeleteForever(note.id) }
        } else {
            Button(note.pinned ? "Unpin" : "Pin") { model.togglePin(note.id) }
            Divider()
            Button("Move to Trash", role: .destructive) { model.trash(note.id) }
        }
    }
}

struct EmptyListState: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: Space.xs) {
            Image(systemName: model.search.isEmpty ? "note.text" : "magnifyingglass")
                .font(.system(size: 28, weight: .light))
                .foregroundStyle(.tertiary)
                .padding(.bottom, Space.xs)
            Text(headline).font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
            if let detail { Text(detail).font(.system(size: 12)).foregroundStyle(.tertiary) }
        }
        .multilineTextAlignment(.center)
        .padding(Space.xl)
        .allowsHitTesting(false)
    }

    private var headline: String {
        if !model.search.isEmpty { return "No results for “\(model.search)”" }
        switch model.sidebar {
        case .trash?: return "Trash is empty"
        case .todo?: return "Nothing to do"
        case .pinned?: return "No pinned notes"
        case .today?: return "Nothing today"
        default: return "No notes"
        }
    }

    private var detail: String? {
        guard model.search.isEmpty else { return "Try a different word, or check the spelling." }
        switch model.sidebar {
        case .todo?: return "Unchecked tasks (- [ ]) show up here."
        case .pinned?: return "Right-click a note and choose Pin."
        case .trash?: return nil
        default: return "Press ⌘N to write one."
        }
    }
}
