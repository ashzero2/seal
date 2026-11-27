import AppKit
import SwiftUI

// Design tokens: spacing, radii, type sizes and colours, in one place so the sidebar, the note
// list and the editor chrome stay consistent. Light and dark mode come from dynamic colours.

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

/// UI type sizes. The editor's own scale lives in SealEditor's `Theme`.
enum TypeScale {
    static let sidebar: CGFloat = 14
    static let sidebarRow: CGFloat = 32
    static let listHeader: CGFloat = 18
    static let noteTitle: CGFloat = 15
    static let notePreview: CGFloat = 13.5
    static let noteDate: CGFloat = 12
}

// MARK: Colours

extension NSColor {
    /// A colour with separate light and dark values (Increase Contrast falls back to these too).
    static func seal(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                           green: CGFloat((hex >> 8) & 0xff) / 255,
                           blue: CGFloat(hex & 0xff) / 255, alpha: 1)
        }
    }

    // The column ramp: each column a step darker (in dark mode) or lighter (in light mode) than
    // the one to its left, so the editor reads as the page and the rest as furniture.
    static let sealSidebar = seal(light: 0xEEEEEF, dark: 0x2A2A2C)
    static let sealList = seal(light: 0xF7F7F7, dark: 0x242425)
    static let sealEditor = seal(light: 0xFFFFFF, dark: 0x1E1E1E)
    /// The lines between columns.
    static let sealDivider = seal(light: 0xDEDEE0, dark: 0x141415)
}

extension Color {
    static let sidebarBackground = Color(nsColor: .sealSidebar)
    static let listBackground = Color(nsColor: .sealList)
    static let editorBackground = Color(nsColor: .sealEditor)

    /// Selected row, in the sidebar and the note list. Neutral on purpose: accent blue is reserved
    /// for things you can act on (checkboxes, links, tags), never for "where am I".
    static var selectionFill: Color { Color.primary.opacity(0.09) }
    /// Row separators.
    static var hairline: Color { Color.primary.opacity(0.07) }
    /// Text fields and other recessed surfaces.
    static var fieldFill: Color { Color.primary.opacity(0.07) }
    /// Resting fill of the round header buttons and the editor capsule.
    static var controlFill: Color { Color.primary.opacity(0.06) }
    static var controlHoverFill: Color { Color.primary.opacity(0.13) }
}

// MARK: Glass

extension View {
    /// Liquid Glass on macOS 26; a material with a hairline edge before that. Used only for things
    /// that float over text (the format bar), never for the fixed chrome.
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

// MARK: Controls

/// The quiet button look shared by the header actions: a faint fill that firms up while pressed.
/// `fill` false keeps the resting state clear (sidebar header icons). No hover state: `@State`
/// is a macro whose plugin ships only with full Xcode.
struct QuietButtonStyle<S: Shape>: ButtonStyle {
    let shape: S
    var fill = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Color.controlHoverFill : (fill ? Color.controlFill : .clear), in: shape)
            .contentShape(shape)
    }
}

/// A round header button (new note, search).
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
