import AppKit

extension NSAttributedString.Key {
    /// Marks a tag run so the layout fragment can draw a pill behind it.
    static let sealTag = NSAttributedString.Key("seal.tag")
}

enum Theme {
    static let bodySize: CGFloat = 16
    static let headingSizes: [CGFloat] = [28, 23, 20, 18, 16, 16]
    static let columnWidth: CGFloat = 720

    static func font(size: CGFloat = bodySize, bold: Bool = false, italic: Bool = false, mono: Bool = false) -> NSFont {
        var f: NSFont = mono
            ? .monospacedSystemFont(ofSize: size * 0.9, weight: bold ? .semibold : .regular)
            : .systemFont(ofSize: size, weight: bold ? .bold : .regular)
        if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        return f
    }

    static var dim: NSColor { .tertiaryLabelColor }
    static var accent: NSColor { .controlAccentColor }
    static var codeBackground: NSColor { NSColor.secondaryLabelColor.withAlphaComponent(0.14) }
    static var highlightBackground: NSColor { NSColor.systemYellow.withAlphaComponent(0.4) }
    static var tagBackground: NSColor { NSColor.controlAccentColor.withAlphaComponent(0.16) }

    static func paragraphStyle(headIndent: CGFloat = 0, spacingBefore: CGFloat = 0) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = 4
        p.paragraphSpacing = 3
        p.paragraphSpacingBefore = spacingBefore
        p.firstLineHeadIndent = 0
        p.headIndent = headIndent
        return p
    }

    static func baseAttributes() -> [NSAttributedString.Key: Any] {
        [
            .font: font(),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraphStyle(),
        ]
    }
}
