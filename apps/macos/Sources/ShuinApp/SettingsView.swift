import SwiftUI

/// Shuin → Settings (Cmd-,). Changes apply as they are made, per the macOS convention.
struct SettingsView: View {
    @Environment(\.shuinColors) private var palette
    @AppStorage("settingsTab") private var tab = SettingsTab.appearance

    var body: some View {
        VStack(spacing: 0) {
            SettingsTabBar(selection: $tab)
            Group {
                switch tab {
                case .appearance: AppearanceSettings(tab: $tab)
                case .editor: EditorSettingsPane()
                case .sync: SyncSettings()
                case .data: DataSettings()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: SettingsMetrics.width, height: SettingsMetrics.height)
        .background(palette.list)
        .background(SettingsWindowStyler().frame(width: 0, height: 0))
        .navigationTitle(tab.title)
    }
}

enum SettingsTab: String, CaseIterable {
    case appearance, editor, sync, data

    var title: String {
        switch self {
        case .appearance: "Appearance"
        case .editor: "Editor"
        case .sync: "Sync"
        case .data: "Data"
        }
    }

    var symbol: String {
        switch self {
        case .appearance: "circle.lefthalf.filled"
        case .editor: "textformat"
        case .sync: "arrow.triangle.2.circlepath"
        case .data: "externaldrive"
        }
    }
}

private struct SettingsTabBar: View {
    @Environment(\.shuinColors) private var palette
    @Binding var selection: SettingsTab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(SettingsTab.allCases, id: \.self) { item in
                SettingsTabButton(item: item, selected: item == selection) { selection = item }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .frame(height: 50)
        .background(palette.sidebar)
        .overlay(alignment: .bottom) { SettingsDivider() }
    }
}

private struct SettingsTabButton: View {
    let item: SettingsTab
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: item.symbol)
                    .font(.system(size: 12.5, weight: .medium))
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .padding(.horizontal, 11)
            .frame(height: 29)
            .background(selected ? Color.selectionFill : Color.clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .background(HoverHighlight(cornerRadius: 15))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
