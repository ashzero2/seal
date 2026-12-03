import ShuinCore
import ShuinStore
import SwiftUI

struct EditorChrome: View {
    @Environment(\.shuinColors) private var palette
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.m) {
                if model.selectedNoteID != nil, model.titleScrolledAway, let note = model.selectedNote {
                    Text(note.title.isEmpty ? "Untitled" : note.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .allowsHitTesting(false)  // the row behind it still drags the window
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                if model.selectedNoteID != nil { TopCapsule() }
            }
            .padding(.leading, model.isFocusMode ? model.trafficLightsWidth : Space.xl)  // leftmost in focus mode
            .padding(.trailing, Space.m)
            .animation(.easeOut(duration: 0.15), value: model.titleScrolledAway)
            .frame(height: Chrome.headerHeight)
            .background(WindowDragArea())
            // Solid band with a short fade: scrolled text must not collide with the capsule.
            .background(alignment: .top) {
                VStack(spacing: 0) {
                    palette.editor.frame(height: Chrome.headerHeight - 6)
                    LinearGradient(
                        colors: [palette.editor, palette.editor.opacity(0)], startPoint: .top, endPoint: .bottom
                    )
                    .frame(height: 18)
                }
                .allowsHitTesting(false)
            }
            Spacer()
            if model.selectedNoteID != nil && model.showsFormatBar {
                FormatBar()
                    .padding(.bottom, Space.l)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
        }
        .animation(.easeOut(duration: 0.16), value: model.showsFormatBar)
    }
}

// MARK: Top capsule

private struct TopCapsule: View {
    @Environment(\.shuinColors) private var palette
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            Button {
                model.showsFormatBar.toggle()
            } label: {
                Image(systemName: "bold.italic.underline")
                    .font(.system(size: 14))
                    .foregroundStyle(
                        model.showsFormatBar ? AnyShapeStyle(palette.accent) : AnyShapeStyle(.secondary)
                    )
                    .frame(width: 36, height: 32)
                    .contentShape(Rectangle())
                    .background(HoverHighlight())
            }
            .buttonStyle(.plain)
            .help(model.showsFormatBar ? "Hide Format Bar" : "Show Format Bar")
            .accessibilityLabel("Format bar")
            .accessibilityValue(model.showsFormatBar ? "shown" : "hidden")

            Button {
                model.showingInfo.toggle()
            } label: {
                Image(systemName: "info.circle").font(.system(size: 14)).frame(width: 32, height: 32)
                    .background(HoverHighlight())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Note info")
            .accessibilityLabel("Note info")
            .popover(
                isPresented: Binding(get: { model.showingInfo }, set: { model.showingInfo = $0 }), arrowEdge: .bottom
            ) {
                NoteInfoView()
            }

            Menu {
                if let id = model.selectedNoteID, let note = model.selectedNote {
                    Button(note.pinned ? "Unpin" : "Pin") { model.togglePin(id) }
                    Button("Copy as Markdown") { model.copyMarkdown(id) }
                    Divider()
                    Button("Move to Trash", role: .destructive) { model.trash(id) }
                }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 14))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 32, height: 32)
            .help("More")
            .accessibilityLabel("More")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, Space.s)
        .frame(height: 34)
        .background(Color.controlFill, in: Capsule())
    }
}

// MARK: Format bar

private struct FormatBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                Button("Title") { model.format(.heading(1)) }
                Button("Heading") { model.format(.heading(2)) }
                Button("Subheading") { model.format(.heading(3)) }
                Button("Body") { model.format(.heading(0)) }
            } label: {
                Text("H").font(.system(size: 15, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .frame(width: 48, height: 34)
            .help("Heading")
            .accessibilityLabel("Heading")

            divider
            barButton("checkmark.square", "Checklist (⇧⌘9)") { model.format(.todoList) }
            Menu {
                Button("Bulleted List") { model.format(.bulletList) }
                Button("Numbered List") { model.format(.numberedList) }
                Button("Checklist") { model.format(.todoList) }
                Divider()
                Button("Quote") { model.format(.quote) }
            } label: {
                Image(systemName: "list.bullet").font(.system(size: 14))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .frame(width: 48, height: 34)
            .help("Lists")
            .accessibilityLabel("Lists")

            divider
            barButton("bold", "Bold (⌘B)") { model.format(.bold) }
            barButton("italic", "Italic (⌘I)") { model.format(.italic) }
            barButton("highlighter", "Highlight (⇧⌘H)") { model.format(.highlight) }
            divider
            barButton("link", "Link (⌘K)") { model.format(.link) }
            barButton("chevron.left.forwardslash.chevron.right", "Code (⇧⌘E)") { model.format(.code) }
        }
        .foregroundStyle(.primary.opacity(0.8))
        .padding(.horizontal, Space.s)
        .frame(height: 42)
        .glass(Capsule())
    }

    private var divider: some View {
        Rectangle().fill(Color.hairline).frame(width: 1, height: 18).padding(.horizontal, 2)
    }

    private func barButton(_ symbol: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 14)).frame(width: 34, height: 34)
                .background(HoverHighlight())
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}

// MARK: Note info

/// Pure, so SelfTest checks it without UI.
struct NoteStats: Equatable {
    let words: Int
    let characters: Int
    /// At ~200 words a minute, rounded up, never less than one minute for a non-empty note.
    let readingMinutes: Int

    init(of body: String) {
        words = body.split(whereSeparator: \.isWhitespace).count
        characters = body.reduce(0) { $0 + ($1.isNewline ? 0 : 1) }
        readingMinutes = words == 0 ? 0 : max(1, Int((Double(words) / 200).rounded(.up)))
    }
}

struct NoteInfoView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let note = model.selectedNote {
            let stats = NoteStats(of: note.body)
            VStack(alignment: .leading, spacing: Space.m) {
                Grid(alignment: .leading, horizontalSpacing: Space.l, verticalSpacing: 6) {
                    row("Words", "\(stats.words)")
                    row("Characters", "\(stats.characters)")
                    row("Reading time", stats.readingMinutes == 0 ? "—" : "\(stats.readingMinutes) min")
                }
                Divider()
                Grid(alignment: .leading, horizontalSpacing: Space.l, verticalSpacing: 6) {
                    row("Created", note.createdAt.formatted(date: .abbreviated, time: .shortened))
                    row("Modified", note.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    row("Sync", syncText(note))
                }
            }
            .font(.system(size: 12))
            .padding(Space.l)
            .frame(width: 250)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        GridRow {
            Text(title).foregroundStyle(.secondary)
            Text(value).gridColumnAlignment(.trailing).monospacedDigit()
        }
    }

    private func syncText(_ note: Note) -> String {
        if model.sync.credentials == nil { return "Not syncing" }
        return note.dirty ? "Waiting to sync" : "Up to date"
    }
}
