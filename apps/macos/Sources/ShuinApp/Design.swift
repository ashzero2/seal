import AppKit
import ShuinCore
import ShuinEditor
import SwiftUI

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

enum Radius {
    static let row: CGFloat = 8
    static let card: CGFloat = 10
    static let field: CGFloat = 8
}

enum TypeScale {
    static let sidebar: CGFloat = 14
    static let sidebarRow: CGFloat = 32
    static let listHeader: CGFloat = 18
    static let noteTitle: CGFloat = 15
    static let notePreview: CGFloat = 13.5
    static let noteDate: CGFloat = 12
}

extension NSColor {
    static func shuin(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
    }

    static var shuinSidebar: NSColor { AppTheme.surfaces.sidebar }
    static var shuinList: NSColor { AppTheme.surfaces.list }
    static var shuinEditor: NSColor { AppTheme.surfaces.editor }
    static var shuinDivider: NSColor { AppTheme.surfaces.divider }
}

/// The current theme's surfaces (ADR-008). Main thread only; `AppModel.applyTheme` replaces them and
/// posts `shuinThemeChanged` for AppKit views, while SwiftUI reads them from `\.shuinColors`.
enum AppTheme {
    struct Surfaces {
        let key: String
        let sidebar, list, editor, divider, accent: NSColor

        init(theme: ShuinTheme, accent: ThemeColor?) {
            key = theme.id + (accent.map { ":\($0.light)" } ?? "")
            sidebar = .themed(theme.sidebar)
            list = .themed(theme.list)
            editor = .themed(theme.editor)
            divider = .themed(theme.divider)
            self.accent = (accent ?? theme.accent).map { .themed($0) } ?? .controlAccentColor
        }
    }

    nonisolated(unsafe) private(set) static var surfaces = Surfaces(theme: Themes.standard, accent: nil)

    static func apply(_ theme: ShuinTheme, accent: ThemeColor?) {
        surfaces = Surfaces(theme: theme, accent: accent)
        NotificationCenter.default.post(name: .shuinThemeChanged, object: nil)
    }
}

extension Notification.Name {
    static let shuinThemeChanged = Notification.Name("shuin.themeChanged")
}

/// SwiftUI's view of `AppTheme`: an environment value, so every view that reads it redraws on a change.
struct ShuinColors: Equatable {
    let key: String
    let sidebar, list, editor, divider, accent: Color

    init(_ s: AppTheme.Surfaces) {
        key = s.key
        sidebar = Color(nsColor: s.sidebar)
        list = Color(nsColor: s.list)
        editor = Color(nsColor: s.editor)
        divider = Color(nsColor: s.divider)
        accent = Color(nsColor: s.accent)
    }

    static func == (a: ShuinColors, b: ShuinColors) -> Bool { a.key == b.key }
}

private struct ShuinColorsKey: EnvironmentKey {
    static let defaultValue = ShuinColors(AppTheme.Surfaces(theme: Themes.standard, accent: nil))
}

extension EnvironmentValues {
    var shuinColors: ShuinColors {
        get { self[ShuinColorsKey.self] }
        set { self[ShuinColorsKey.self] = newValue }
    }
}

/// Wrap each window's root view: reading `model.colors` here is what makes a theme change redraw it.
struct Themed<Content: View>: View {
    @Environment(AppModel.self) private var model
    let content: Content

    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        content.environment(\.shuinColors, model.colors)
    }
}

extension Color {
    /// Neutral on purpose: accent blue is reserved for things you can act on, never for "where am I".
    static var selectionFill: Color { Color.primary.opacity(0.09) }
    static var hairline: Color { Color.primary.opacity(0.07) }
    static var fieldFill: Color { Color.primary.opacity(0.07) }
    static var controlFill: Color { Color.primary.opacity(0.06) }
    static var controlHoverFill: Color { Color.primary.opacity(0.13) }
}

extension View {
    /// Only for things that float over text, never for the fixed chrome.
    @ViewBuilder
    func glass<S: InsettableShape>(_ shape: S, interactive: Bool = true) -> some View {
        if #available(macOS 26.0, *) {
            if interactive {
                self.glassEffect(.regular.interactive(), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self.background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(Color.hairline))
        }
    }
}

struct QuietButtonStyle<S: Shape>: ButtonStyle {
    let shape: S
    var fill = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                configuration.isPressed ? Color.controlHoverFill : (fill ? Color.controlFill : .clear), in: shape
            )
            .background(HoverHighlight())
            .contentShape(shape)
    }
}

/// AppKit hover tracking, because `@State` needs the Xcode-only macro plugin.
struct HoverHighlight: NSViewRepresentable {
    var cornerRadius: CGFloat? = nil

    final class HoverView: NSView {
        var cornerRadius: CGFloat?
        private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }  // clicks go to the button

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(
                NSTrackingArea(
                    rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                    owner: self, userInfo: nil))
        }

        override func mouseEntered(with event: NSEvent) { hovering = true }
        override func mouseExited(with event: NSEvent) { hovering = false }
        override func viewDidMoveToWindow() { if window == nil { hovering = false } }

        override func draw(_ dirtyRect: NSRect) {
            guard hovering else { return }
            let r = cornerRadius ?? min(bounds.width, bounds.height) / 2
            // Resolved while drawing, so it follows light/dark mode.
            NSColor.labelColor.withAlphaComponent(0.07).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: r, yRadius: r).fill()
        }
    }

    func makeNSView(context: Context) -> HoverView {
        let v = HoverView()
        v.cornerRadius = cornerRadius
        return v
    }

    func updateNSView(_ nsView: HoverView, context: Context) {
        nsView.cornerRadius = cornerRadius
        nsView.needsDisplay = true
    }
}

struct HeaderIconButton: View {
    let systemName: String
    let help: String
    var active = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14, weight: .medium))
                .frame(width: 32, height: 32)
                .foregroundStyle(active ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
        }
        .buttonStyle(QuietButtonStyle(shape: Circle()))
        .help(help)
        .accessibilityLabel(help)
    }
}
