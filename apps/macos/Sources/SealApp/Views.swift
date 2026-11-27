import SealStore
import SwiftUI

// MARK: Root

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationSplitView {
            SidebarView()
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
        } content: {
            NoteListView()
                .navigationSplitViewColumnWidth(min: 280, ideal: 340, max: 480)
        } detail: {
            EditorPane()
        }
        .searchable(
            text: Binding(get: { model.search }, set: { model.setSearch($0) }),
            placement: .toolbar, prompt: "Search")
        .sheet(isPresented: Binding(
            get: { model.sync.showingSignIn },
            set: { if !$0 { model.sync.cancelSignIn() } })
        ) {
            SignInSheet()
        }
    }
}

// MARK: Sync UI

/// Toolbar button: its icon shows the sync state; clicking syncs (or opens sign-in).
struct SyncMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sync = model.sync
        Menu {
            Text(sync.statusText)
            Divider()
            if let account = sync.credentials {
                Button("Sync Now") { sync.syncNow() }
                Button("Sign Out of \(account.server.host ?? "server")…") { Task { await sync.signOut() } }
            } else {
                Button("Sign In…") { sync.presentSignIn() }
            }
        } label: {
            switch sync.phase {
            case .syncing: ProgressView().controlSize(.small)
            case .signedOut: Image(systemName: "icloud.slash")
            case .failed: Image(systemName: "exclamationmark.icloud")
            case .idle: Image(systemName: "checkmark.icloud")
            }
        } primaryAction: {
            if sync.credentials == nil { sync.presentSignIn() } else { sync.syncNow() }
        }
        .help(sync.statusText)
    }
}

struct SignInSheet: View {
    @Environment(AppModel.self) private var model

    private func field(_ keyPath: ReferenceWritableKeyPath<SignInForm, String>) -> Binding<String> {
        let form = model.sync.form
        return Binding(get: { form[keyPath: keyPath] }, set: { form[keyPath: keyPath] = $0 })
    }

    var body: some View {
        let sync = model.sync
        VStack(alignment: .leading, spacing: 14) {
            Text("Sync with your Seal server").font(.title2.bold())
            Text("Your notes stay on this Mac. Syncing copies them to a server you run.")
                .foregroundStyle(.secondary)

            Picker("", selection: Binding(get: { sync.form.mode }, set: { sync.form.mode = $0 })) {
                ForEach(SignInForm.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            TextField("Server", text: field(\.server), prompt: Text("https://notes.example.com"))
                .autocorrectionDisabled()
            TextField("Username", text: field(\.username))
                .autocorrectionDisabled()
            SecureField("Password", text: field(\.password))

            if let error = sync.formError {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if sync.isSubmitting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { sync.cancelSignIn() }.keyboardShortcut(.cancelAction)
                Button(sync.form.mode.rawValue) { Task { await sync.submit() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(sync.isSubmitting)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

/// Messages from sync that the user should see (conflicted copies, notes the server refused).
struct NoticeBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            ForEach(model.sync.notices) { notice in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Text(notice.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if notice.showsConflicts {
                        Button("Show") { model.showConflictedCopies(); model.sync.dismiss(notice) }
                    }
                    Button { model.sync.dismiss(notice) } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, model.sync.notices.isEmpty ? 0 : 8)
    }
}

// MARK: Sidebar

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(selection: Binding(get: { model.sidebar }, set: { model.selectSidebar($0) })) {
            Section {
                row(.all, model.counts.all)
                row(.untagged, model.counts.untagged)
                row(.todo, model.counts.todo)
                row(.today, model.counts.today)
                row(.pinned, model.counts.pinned)
                row(.trash, model.counts.trash)
            }
            if !model.tagTree.isEmpty {
                Section("Tags") {
                    OutlineGroup(model.tagTree, children: \.optionalChildren) { node in
                        Label(node.name, systemImage: "number")
                            .badge(node.count)
                            .tag(SidebarItem.tag(node.id))
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private func row(_ item: SidebarItem, _ count: Int) -> some View {
        Label(item.title, systemImage: item.symbol)
            .badge(item == .trash || item == .all ? 0 : count)  // totals are noise for All/Trash
            .tag(item)
    }
}

// MARK: Note list

struct NoteListView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List(model.notes, selection: Binding(get: { model.selectedNoteID }, set: { model.selectedNoteID = $0 })) { note in
            NoteRow(note: note)
                .contextMenu { contextMenu(for: note) }
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
        .overlay {
            if model.notes.isEmpty {
                ContentUnavailableView(
                    model.search.isEmpty ? "No Notes" : "No Results",
                    systemImage: model.search.isEmpty ? "note.text" : "magnifyingglass")
            }
        }
        .safeAreaInset(edge: .bottom) { NoticeBanner() }
        .navigationTitle(model.title)
        .navigationSubtitle("\(model.notes.count) note\(model.notes.count == 1 ? "" : "s")")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { model.newNote() } label: { Label("New Note", systemImage: "square.and.pencil") }
                    .help("New Note (⌘N)")
            }
            ToolbarItem { SyncMenu() }
            ToolbarItem {
                Menu {
                    Picker("Sort By", selection: Binding(get: { model.sort }, set: { model.setSort($0) })) {
                        Text("Date Modified").tag(NoteSort.updatedDescending)
                        Text("Date Created").tag(NoteSort.createdDescending)
                        Text("Title").tag(NoteSort.titleAscending)
                    }
                } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
            }
            if model.isTrash {
                ToolbarItem {
                    Button("Empty Trash", role: .destructive) { model.emptyTrash() }
                        .disabled(model.notes.isEmpty)
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for note: Note) -> some View {
        if note.trashed {
            Button("Restore") { model.restore(note.id) }
            Button("Delete Permanently", role: .destructive) { model.deleteForever(note.id) }
        } else {
            Button(note.pinned ? "Unpin" : "Pin") { model.togglePin(note.id) }
            Divider()
            Button("Move to Trash", role: .destructive) { model.trash(note.id) }
        }
    }
}

struct NoteRow: View {
    let note: Note

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if note.pinned {
                    Image(systemName: "pin.fill").font(.caption2).foregroundStyle(.secondary)
                }
                Text(note.title.isEmpty ? "Untitled" : note.title)
                    .font(.headline)
                    .lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(Self.shortDate(note.updatedAt)).monospacedDigit()
                Text(note.preview).lineLimit(2)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .frame(height: 58, alignment: .topLeading)  // fixed-height rows keep the list cheap
        .padding(.vertical, 2)
    }

    static func shortDate(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return date.formatted(date: .omitted, time: .shortened) }
        if cal.isDateInYesterday(date) { return "Yesterday" }
        if cal.isDate(date, equalTo: Date(), toGranularity: .year) { return date.formatted(.dateTime.day().month(.abbreviated)) }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }
}

// MARK: Editor

struct EditorPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // The editor stays mounted (it keeps its text system alive); the placeholder covers it.
        NoteEditorView()
            .ignoresSafeArea(.container, edges: .top)  // let text scroll under the toolbar
            .overlay {
                if model.selectedNoteID == nil {
                    ContentUnavailableView("No Note Selected", systemImage: "note.text",
                                           description: Text("Pick a note, or press ⌘N to write a new one."))
                        .background(.background)
                }
            }
    }
}
