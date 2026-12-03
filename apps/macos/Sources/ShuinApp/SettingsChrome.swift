import AppKit
import ShuinEditor
import SwiftUI

// Settings is the reference page for the design system: paper tones, hairline sections, one row
// grammar. Keep these components free of app state so other screens can reuse them.

enum SettingsMetrics {
    static let width: CGFloat = 560
    static let height: CGFloat = 620
    static let inset: CGFloat = 28
    static let rowHeight: CGFloat = 44
    static let sectionGap: CGFloat = 24
}

enum SettingsPalette {
    /// Shuin red: tags, caret, new note and destructive actions (ADR-006).
    static let accent = Color(nsColor: NSColor.shuin(light: 0xB4412C, dark: 0xE0705A))
}

struct SettingsDivider: View {
    @Environment(\.shuinColors) private var palette
    var body: some View {
        Rectangle()
            .fill(palette.divider)
            .frame(height: 1)
    }
}

struct SettingsPane<Content: View>: View {
    @Environment(\.shuinColors) private var palette
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: SettingsMetrics.sectionGap) {
                content
            }
            .padding(.horizontal, SettingsMetrics.inset)
            .padding(.top, 22)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(palette.list)
        .background(SettingsFocusClearing().frame(width: 0, height: 0))
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.6)
                .foregroundStyle(.secondary)
                .padding(.bottom, 7)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

struct SettingsRow<Trailing: View>: View {
    let title: String
    var detail: String?
    var showsDivider = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13.5))
                        .foregroundStyle(.primary)
                    if let detail {
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 8)
                trailing
            }
            .padding(.vertical, 8)
            .frame(minHeight: SettingsMetrics.rowHeight)
            if showsDivider { SettingsDivider() }
        }
    }
}

struct SettingsValueRow: View {
    let title: String
    let value: String
    var detail: String?
    var showsDivider = true

    var body: some View {
        SettingsRow(title: title, detail: detail, showsDivider: showsDivider) {
            Text(value)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 300, alignment: .trailing)
        }
    }
}

struct SettingsToggleRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool
    var showsDivider = true

    var body: some View {
        SettingsRow(title: title, detail: detail, showsDivider: showsDivider) {
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .tint(Color.primary)
                .accessibilityLabel(title)
        }
    }
}

struct SettingsFooter: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .lineSpacing(2)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct SettingsChoice<Value: Hashable>: Identifiable {
    let value: Value
    let label: String
    var id: Value { value }
}

struct SettingsSegmented<Value: Hashable>: View {
    @Environment(\.shuinColors) private var palette
    let options: [SettingsChoice<Value>]
    @Binding var selection: Value

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options) { option in
                Button {
                    selection = option.value
                } label: {
                    Text(option.label)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(option.value == selection ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 22)
                        .background(
                            option.value == selection ? palette.editor : Color.clear,
                            in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
        .padding(2)
        .frame(width: 210)
        .background(Color.controlFill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .strokeBorder(Color.hairline, lineWidth: 1)
        }
    }
}

struct SettingsButton: View {
    let title: String
    var destructive = false
    let action: () -> Void

    init(_ title: String, destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(destructive ? SettingsPalette.accent : Color.primary)
                .padding(.horizontal, 12)
                .frame(height: 26)
                .background(
                    destructive ? Color.clear : Color.controlFill,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(HoverHighlight(cornerRadius: 6))
    }
}

struct SettingsStepperButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 22, height: 22)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(QuietButtonStyle(shape: Circle()))
        .help(help)
        .accessibilityLabel(help)
    }
}

struct SettingsWell<Content: View>: View {
    @Environment(\.shuinColors) private var palette
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .background(palette.editor)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(palette.divider, lineWidth: 1)
            }
    }
}

// MARK: - Window chrome

/// Dims the controls a Settings window should not have.
struct SettingsWindowStyler: NSViewRepresentable {
    final class StylerView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // HIG: a Settings window is not a document, so dim zoom and minimize.
            DispatchQueue.main.async {
                window.standardWindowButton(.zoomButton)?.isEnabled = false
                window.standardWindowButton(.miniaturizeButton)?.isEnabled = false
            }
        }
    }

    func makeNSView(context: Context) -> NSView { StylerView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// SwiftUI focuses the first menu when a pane appears; a settings page should open quiet.
struct SettingsFocusClearing: NSViewRepresentable {
    final class ClearingView: NSView {
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                self?.clear()
            }
            clear()
        }

        private func clear() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                self?.window?.makeFirstResponder(nil)
            }
        }

        deinit {
            if let observer { NotificationCenter.default.removeObserver(observer) }
        }
    }

    func makeNSView(context: Context) -> NSView { ClearingView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}
