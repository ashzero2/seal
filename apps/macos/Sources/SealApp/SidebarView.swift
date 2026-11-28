import SealStore
import SwiftUI

/// Notes (with its smart views), Trash, then the nested tag tree. Custom rows rather than a
/// system `List` so selection is a quiet neutral fill (not accent blue) and matches the note list.
struct SidebarView: View {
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
        .background(Color.sidebarBackground)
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

/// Top of the sidebar: room for the window controls on the left, sync and options on the right.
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
        .padding(.leading, Chrome.trafficLightsWidth)  // the window buttons sit here
        .padding(.trailing, Space.m)
        .frame(height: Chrome.headerHeight, alignment: .center)
        .background(WindowDragArea())
    }
}
