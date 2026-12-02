import AppKit
import SealEditor
import SwiftUI

// MARK: - Theme

struct SettingsThemePicker: View {
    @Binding var appearance: Appearance

    var body: some View {
        HStack(spacing: 10) {
            ForEach(Appearance.allCases) { option in
                let selected = appearance == option
                Button {
                    appearance = option
                } label: {
                    VStack(spacing: 7) {
                        ThemeThumbnail(appearance: option)
                            .frame(height: 76)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .strokeBorder(
                                        selected ? Color.primary.opacity(0.55) : Color(nsColor: .sealDivider),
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

private struct ThemeThumbnail: View {
    let appearance: Appearance

    var body: some View {
        switch appearance {
        case .system:
            GeometryReader { geo in
                ZStack {
                    MiniWindow(dark: false)
                    MiniWindow(dark: true)
                        .mask(alignment: .trailing) {
                            Rectangle().frame(width: geo.size.width / 2)
                        }
                }
            }
        case .light:
            MiniWindow(dark: false)
        case .dark:
            MiniWindow(dark: true)
        }
    }
}

private struct MiniWindow: View {
    let dark: Bool

    private var sidebar: Color { paper(dark ? 0x201E1B : 0xEFEBE4) }
    private var list: Color { paper(dark ? 0x1D1C19 : 0xF5F2EC) }
    private var editor: Color { paper(dark ? 0x1A1917 : 0xFAF8F4) }
    private var ink: Color { paper(dark ? 0xECE8E1 : 0x1D1B18) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                bar(18, height: 3, opacity: 0.55)
                bar(22, height: 2)
                bar(16, height: 2)
            }
            .padding(.horizontal, 7)
            .padding(.top, 12)
            .frame(width: 42, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(sidebar)

            VStack(alignment: .leading, spacing: 6) {
                bar(26, height: 3, opacity: 0.55)
                bar(34, height: 2)
                bar(28, height: 2)
                bar(31, height: 2)
            }
            .padding(.horizontal, 8)
            .padding(.top, 12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(list)

            VStack(alignment: .leading, spacing: 6) {
                bar(38, height: 5, opacity: 0.75)
                bar(52, height: 2)
                bar(44, height: 2)
                bar(30, height: 2)
            }
            .padding(.horizontal, 8)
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

    private func paper(_ hex: UInt32) -> Color {
        Color(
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

    final class Coordinator {
        var controller: EditorController?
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
            .background(Color.sidebarBackground)

            Rectangle().fill(Color(nsColor: .sealDivider)).frame(width: 1)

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
            .background(Color.listBackground)

            Rectangle().fill(Color(nsColor: .sealDivider)).frame(width: 1)

            VStack(alignment: .leading, spacing: 7) {
                Text("A quiet place for notes")
                    .font(.system(size: 13, weight: .semibold))
                RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.22)).frame(height: 2)
                RoundedRectangle(cornerRadius: 1).fill(Color.primary.opacity(0.22)).frame(width: 150, height: 2)
                Text("#writing")
                    .font(.system(size: 8, weight: .medium))
                    .foregroundStyle(SettingsPalette.accent)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(SettingsPalette.accent.opacity(0.1), in: Capsule())
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 13)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color.editorBackground)
        }
        .frame(height: 180)
        .accessibilityHidden(true)
    }
}
