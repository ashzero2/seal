import AppKit

extension NSAttributedString.Key {
    /// Marks a tag run so the layout fragment can draw a capsule behind it.
    static let sealTag = NSAttributedString.Key("seal.tag")
    /// On a (hidden) unordered-list marker: the nesting level (0, 1, 2). Drawn as a dot, ring or diamond.
    static let sealBullet = NSAttributedString.Key("seal.bullet")
    /// On the `[ ]` / `[x]` of a task item: whether it is checked. Drawn as a rounded box.
    static let sealCheckbox = NSAttributedString.Key("seal.checkbox")
    /// On a block-quote line: draws the quote bar.
    static let sealQuote = NSAttributedString.Key("seal.quote")
    /// On a fenced-code line: its position in the block, so the block is drawn as one rounded rectangle.
    static let sealCodeBlock = NSAttributedString.Key("seal.codeBlock")
}

/// Where a line sits in a fenced code block.
enum CodeBlockPosition: Int {
    case first = 1   // the opening ``` line
    case middle = 2  // code
    case last = 3    // the closing ``` line
}

enum Theme {
    // Type scale. Body is a notch larger than UI text: this is a reading and writing surface.
    static let bodySize: CGFloat = 17
    static let titleSize: CGFloat = 34
    static let headingSizes: [CGFloat] = [30, 24, 20, 18, 17, 17]
    static let lineSpacing: CGFloat = 6
    static let columnWidth: CGFloat = 720

    // Lists: each nesting level indents by `listIndent`; item text starts `listOffset` after the
    // indent, so bullets, numbers and checkboxes all line their text up.
    static let listIndent: CGFloat = 24
    static let listOffset: CGFloat = 26
    static let checkboxSize: CGFloat = 16
    static let bulletSize: CGFloat = 6

    static func font(size: CGFloat = bodySize, bold: Bool = false, italic: Bool = false, mono: Bool = false) -> NSFont {
        var f: NSFont = mono
            ? .monospacedSystemFont(ofSize: size * 0.88, weight: bold ? .semibold : .regular)
            : .systemFont(ofSize: size, weight: bold ? .bold : .regular)
        if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        return f
    }

    static var dim: NSColor { .tertiaryLabelColor }
    static var accent: NSColor { .controlAccentColor }
    static var highlightBackground: NSColor { NSColor.systemYellow.withAlphaComponent(0.4) }
    /// A translucent version of the label colour that is resolved when it is *drawn*, using the
    /// appearance of the view being drawn. (`NSColor.labelColor.withAlphaComponent(_:)` resolves
    /// immediately against whatever appearance is current when it is called, which bakes dark-mode
    /// white into text styled for a light-mode window.)
    static func translucentLabel(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { _ in NSColor.labelColor.withAlphaComponent(alpha) }
    }

    /// Tag capsule, code block and inline-code fills: neutral, so they work on any background.
    static var capsuleFill: NSColor { translucentLabel(0.10) }
    static var codeBlockFill: NSColor { translucentLabel(0.07) }

    static func paragraphStyle(
        first: CGFloat = 0, head: CGFloat = 0, before: CGFloat = 0, after: CGFloat = 3, lineSpacing: CGFloat = Theme.lineSpacing
    ) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = lineSpacing
        p.paragraphSpacing = after
        p.paragraphSpacingBefore = before
        p.firstLineHeadIndent = first
        p.headIndent = head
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
