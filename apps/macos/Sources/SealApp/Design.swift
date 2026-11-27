import SwiftUI

// Design tokens. One place for spacing, radii and the two neutral fills, so the sidebar, the note
// list and the editor chrome stay consistent. Everything is semantic (`Color.primary` opacities,
// system fonts) so light mode, dark mode, Increase Contrast and Reduce Transparency just work.

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
}

enum Radius {
    static let row: CGFloat = 8
    static let field: CGFloat = 10
}

extension Color {
    /// Selected row, in the sidebar and the note list. Neutral on purpose: accent blue is reserved
    /// for things you can act on (checkboxes, links, tags), never for "where am I".
    static var selectionFill: Color { Color.primary.opacity(0.11) }
    /// Row separators.
    static var hairline: Color { Color.primary.opacity(0.09) }
    /// Text fields and other recessed surfaces.
    static var fieldFill: Color { Color.primary.opacity(0.07) }
}

extension View {
    /// Liquid Glass on macOS 26; a material with a hairline edge before that.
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

/// A round glass icon button: the header actions (new note, search).
struct GlassIconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 14))
                .frame(width: 34, height: 34)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glass(Circle())
        .help(help)
        .accessibilityLabel(help)
    }
}
