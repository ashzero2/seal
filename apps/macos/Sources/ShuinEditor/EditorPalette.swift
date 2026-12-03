import AppKit
import ShuinCore

/// The editor's colours for one theme (ADR-008). A colour the theme leaves nil is AppKit's own.
struct EditorPalette {
    let text: NSColor
    let secondary: NSColor
    let dim: NSColor
    let accent: NSColor
    let link: NSColor
    let selection: NSColor
    let marker: NSColor
    let tagText: NSColor
    let tagFill: NSColor
    let tagIcon: NSColor
    let imageFill: NSColor

    init(theme: ShuinTheme, accent override: ThemeColor?) {
        let accentHex = override ?? theme.accent
        text = theme.text.map { .themed($0) } ?? .labelColor
        secondary = theme.secondaryText.map { .themed($0) } ?? .secondaryLabelColor
        dim = theme.tertiaryText.map { .themed($0) } ?? .tertiaryLabelColor
        accent = accentHex.map { .themed($0) } ?? .controlAccentColor
        link = override.map { .themed($0) } ?? theme.link.map { .themed($0) } ?? .linkColor
        selection = accentHex.map { .themed($0, alpha: 0.24, 0.30) } ?? .selectedTextBackgroundColor
        marker = theme.tintsListMarkers ? accent : secondary
        if theme.tintsTags {
            let hex = accentHex ?? ThemeColor(0x0A63D8, 0x3D8EF7)
            tagText = .themed(hex)
            tagFill = .themed(hex, alpha: 0.10, 0.18)
            tagIcon = .themed(hex, alpha: 0.7, 0.7)
        } else {
            tagText = text
            tagFill = Theme.translucentLabel(0.17)
            tagIcon = secondary
        }
        imageFill = accentHex.map { .themed($0, alpha: 0.16, 0.16) } ?? Theme.translucentAccent(0.16)
    }
}

extension NSColor {
    /// Resolved at draw time, so it follows the window's appearance.
    public static func themed(_ color: ThemeColor, alpha light: CGFloat = 1, _ dark: CGFloat = 1) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? color.dark : color.light
            return NSColor(
                srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
                blue: CGFloat(hex & 0xff) / 255, alpha: isDark ? dark : light)
        }
    }
}
