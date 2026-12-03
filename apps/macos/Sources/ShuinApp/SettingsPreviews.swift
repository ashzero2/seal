import AppKit
import ShuinCore
import ShuinEditor
import SwiftUI

// MARK: - Theme

struct SettingsThemePicker: View {
    @Environment(\.shuinColors) private var palette
    @Binding var appearance: Appearance
    let theme: ShuinTheme

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Appearance.allCases) { option in
                let selected = appearance == option
                Button {
                    appearance = option
                } label: {
                    VStack(spacing: 7) {
                        ThemeThumbnail(appearance: option, theme: theme)
                            .frame(height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.primary.opacity(0.55) : palette.divider,
                                        lineWidth: selected ? 1.5 : 1)
                            }
                        Text(option.label)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.primary : Color.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(option.label) appearance")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 3)
    }
}

/// Every theme as a light/dark split thumbnail; the selected one is outlined.
struct SettingsThemeGrid: View {
    @Environment(\.shuinColors) private var palette
    @Binding var selection: String

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 4)

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(Themes.all) { theme in
                let selected = selection == theme.id
                Button {
                    selection = theme.id
                } label: {
                    VStack(spacing: 6) {
                        ThemeThumbnail(appearance: .system, theme: theme, scale: 0.62)
                            .frame(height: 54)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.primary.opacity(0.55) : palette.divider,
                                        lineWidth: selected ? 1.5 : 1)
                            }
                        Text(theme.name)
                            .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color.primary : Color.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(theme.name) theme")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(.top, 2)
        .padding(.bottom, 6)
    }
}

private struct ThemeThumbnail: View {
    let appearance: Appearance
    let theme: ShuinTheme
    /// The bars have fixed widths, so a narrow thumbnail needs them smaller.
    var scale: CGFloat = 1

    var body: some View {
        switch appearance {
        case .system:
            ZStack {
                MiniWindow(theme: theme, dark: false, scale: scale)
                MiniWindow(theme: theme, dark: true, scale: scale)
                    .mask {
                        HStack(spacing: 0) {
                            Color.clear; Color.black
                        }
                    }
            }
        case .light:
            MiniWindow(theme: theme, dark: false, scale: scale)
        case .dark:
            MiniWindow(theme: theme, dark: true, scale: scale)
        }
    }
}

private struct MiniWindow: View {
    let theme: ShuinTheme
    let dark: Bool
    let scale: CGFloat

    private var sidebar: Color { paper(theme.sidebar) }
    private var list: Color { paper(theme.list) }
    private var editor: Color { paper(theme.editor) }
    private var ink: Color { paper(theme.text ?? ThemeColor(0x1D1D1F, 0xECECEE)) }
    // The system accent stands in when the theme has none, as it does in the window.
    private var accent: Color { theme.accent.map(paper) ?? Color(nsColor: .controlAccentColor) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                bar(18 * scale, height: 3, opacity: 0.55)
                bar(22 * scale, height: 2)
                bar(16 * scale, height: 2)
            }
            .padding(.horizontal, 7 * scale)
            .padding(.top, 12)
            .frame(width: 42 * scale, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(sidebar)

            VStack(alignment: .leading, spacing: 6) {
                bar(26 * scale, height: 3, opacity: 0.55)
                bar(34 * scale, height: 2)
                bar(28 * scale, height: 2)
                bar(31 * scale, height: 2)
            }
            .padding(.horizontal, 8 * scale)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(list)

            VStack(alignment: .leading, spacing: 6) {
                bar(38 * scale, height: 5, opacity: 0.75)
                bar(52 * scale, height: 2)
                RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(accent).frame(width: 14 * scale, height: 3)
                bar(30 * scale, height: 2)
            }
            .padding(.horizontal, 8 * scale)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(editor)
        }
    }

    private func bar(_ width: CGFloat, height: CGFloat, opacity: Double = 0.28) -> some View {
        RoundedRectangle(cornerRadius: 1, style: .continuous)
            .fill(ink.opacity(opacity))
            .frame(width: width, height: height)
    }

    private func paper(_ color: ThemeColor) -> Color {
        let hex = dark ? color.dark : color.light
        return Color(
            .sRGB,
            red: Double((hex >> 16) & 0xff) / 255,
            green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255,
            opacity: 1)
    }
}

// MARK: - Type specimen
/// The real editor, made read-only: the preview cannot drift from what typing looks like.
struct SettingsTypeSpecimen: NSViewRepresentable {
    let settings: EditorSettings
    let theme: ShuinTheme
    let accent: ThemeColor?

    final class Coordinator {
        var controller: EditorController?
        var applied: (theme: String, accent: ThemeColor?)?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let controller = EditorController()
        controller.textView.isEditable = false
        controller.textView.isSelectable = false
        controller.textView.drawsBackground = false
        controller.textView.textContainerInset = NSSize(width: 0, height: 15)
        controller.scrollView.hasVerticalScroller = false
        controller.scrollView.drawsBackground = false
        controller.load(Self.sample)
        controller.apply(settings: settings)
        context.coordinator.controller = controller
        return controller.scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let controller = context.coordinator.controller else { return }
        controller.apply(settings: settings)
        if context.coordinator.applied?.theme != theme.id || context.coordinator.applied?.accent != accent {
            context.coordinator.applied = (theme.id, accent)
            controller.apply(theme: theme, accent: accent)
        }
    }

    private static let sample = """
        A quiet place for notes
        Markdown, kept plain. #writing
        - [ ] Read this afternoon
        """
}

// MARK: - App chrome preview

/// A miniature of the three-column window in the current theme; no controls, just the look.
struct SettingsWindowPreview: View {
    @Environment(\.shuinColors) private var palette
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Notes")
                    .font(.system(size: 10, weight: .semibold))
                ForEach(["All Notes", "Untagged", "Today", "Pinned"], id: \.self) { title in
                    Text(title)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.top, 12)
            .frame(width: 104, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(palette.sidebar)

            Rectangle().fill(palette.divider).frame(width: 1)

            VStack(alignment: .leading, spacing: 10) {
                Text("All Notes")
                    .font(.system(size: 11, weight: .bold))
                ForEach(0..<3, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.primary.opacity(index == 0 ? 0.55 : 0.4))
                            .frame(width: index == 0 ? 74 : 62, height: 3)
                        RoundedRectangle(cornerRadius: 1)
                            .fill(Color.primary.opacity(0.16))
                            .frame(width: index == 1 ? 88 : 70, height: 2)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .frame(width: 152, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(palette.list)

            Rectangle().fill(palette.divider).frame(width: 1)

            VStack(alignment: .leading, spacing: 7) {
                Text("A quiet place for notes")
                    .font(.system(size: 13, weight: .semibold))
                RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.22)).frame(height: 2)
                RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.22)).frame(width: 150, height: 2)
                Text("#writing")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(palette.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(palette.accent.opacity(0.1), in: Capsule())
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(palette.editor)
        }
        .frame(height: 180)
        .accessibilityHidden(true)
    }
}
