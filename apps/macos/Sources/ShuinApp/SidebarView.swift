import ShuinStore
import SwiftUI

/// Custom rows, not a system `List`: selection is a neutral fill, not accent blue.
struct SidebarView: View {
    @Environment(\.shuinColors) private var palette
    @Environment(AppModel.self) private var model
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 1) {
                ForEach(model.sidebarRows) { row in
                    if row.startsSection { Color.clear.frame(height: Space.l) }
                    SidebarRowView(row: row, focus: $focused)
                }
            }
            .padding(.horizontal, Space.s)
            .padding(.bottom, Space.l)
        }
        .safeAreaInset(edge: .top, spacing: 0) { SidebarHeader() }
        .background(palette.sidebar)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(.upArrow) {
            model.selectAdjacentSidebarRow(-1); return .handled
        }
        .onKeyPress(.downArrow) {
            model.selectAdjacentSidebarRow(1); return .handled
        }
        .accessibilityLabel("Sidebar")
        .sheet(
            item: Binding(get: { model.editingTag }, set: { if $0 == nil { model.editingTag = nil } })
        ) { _ in
            Themed { TagEditSheet() }.environment(model)
        }
        .confirmationDialog(
            "Delete #\(model.tagToDelete?.path ?? "")?",
            isPresented: Binding(get: { model.tagToDelete != nil }, set: { if !$0 { model.tagToDelete = nil } }),
            titleVisibility: .visible
        ) {
            Button("Delete Tag", role: .destructive) { model.confirmDeleteTag() }
        } message: {
            Text(deleteMessage)
        }
    }

    private var deleteMessage: String {
        let n = model.tagToDelete?.noteCount ?? 0
        let notes = n == 1 ? "1 note" : "\(n) notes"
        return "The tag and its subtags are removed from \(notes). The notes themselves stay."
    }
}

struct SidebarRowView: View {
    @Environment(AppModel.self) private var model
    let row: SidebarRow
    var focus: FocusState<Bool>.Binding

    private var selected: Bool { model.sidebar == row.item }
    private let indent: CGFloat = 18

    var body: some View {
        HStack(spacing: Space.xs) {
            Color.clear.frame(width: CGFloat(row.depth) * indent, height: 1)
            disclosure
            Image(systemName: row.symbol)
                .font(.system(size: TypeScale.sidebar))
                .foregroundStyle(.secondary)
                .frame(width: 20)
            Text(row.title)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: Space.xs)
            if let count = row.count {
                Text("\(count)").font(.caption).monospacedDigit().foregroundStyle(.tertiary)
            }
        }
        .font(.system(size: TypeScale.sidebar))
        .padding(.horizontal, Space.s)
        .frame(height: TypeScale.sidebarRow)
        .background(selected ? Color.selectionFill : .clear, in: RoundedRectangle(cornerRadius: Radius.row))
        .contentShape(Rectangle())
        .onTapGesture {
            focus.wrappedValue = true
            model.selectSidebar(row.item)
        }
        .contextMenu {
            if let path = row.tagPath {
                Button("Edit Tag…") { model.editTag(path) }
                Divider()
                Button("Delete Tag…", role: .destructive) { model.askDeleteTag(path) }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(row.hasChildren ? (row.isExpanded ? "expanded" : "collapsed") : "")
    }

    @ViewBuilder
    private var disclosure: some View {
        if row.hasChildren {
            Button {
                withAnimation(.snappy(duration: 0.16)) { model.toggleGroup(row) }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(row.isExpanded ? 90 : 0))
                    .frame(width: 14, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(row.isExpanded ? "Collapse \(row.title)" : "Expand \(row.title)")
        } else {
            Color.clear.frame(width: 14, height: 1)
        }
    }
}

struct SidebarHeader: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.xs) {
            Spacer()
            SyncMenu()
            Menu {
                Toggle("Show Note Counts", isOn: Binding(get: { model.showCounts }, set: { model.showCounts = $0 }))
                Divider()
                Button("Expand All Tags") { model.expandAllTags() }
                Button("Collapse All Tags") { model.collapseAllTags() }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, height: 30)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Sidebar options")
            .accessibilityLabel("Sidebar options")
        }
        .padding(.leading, model.trafficLightsWidth)
        .padding(.trailing, Space.m)
        .frame(height: Chrome.headerHeight, alignment: .center)
        .background(WindowDragArea())
    }
}
