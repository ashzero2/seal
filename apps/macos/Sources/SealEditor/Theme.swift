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
    static let sealRule = NSAttributedString.Key("seal.rule")
    static let sealImage = NSAttributedString.Key("seal.image")
    static let sealTableRow = NSAttributedString.Key("seal.tableRow")
    /// On a fenced-code line: its position in the block, so the block is drawn as one rounded rectangle.
    static let sealCodeBlock = NSAttributedString.Key("seal.codeBlock")
    /// Inline `code` and ==marked== runs: drawn as rounded backgrounds by the layout fragment.
    static let sealInlineCode = NSAttributedString.Key("seal.inlineCode")
    static let sealMark = NSAttributedString.Key("seal.mark")
}

/// A line's role in a fenced code block, as decided by the shared fence rule (`SealCore.Fence`).
public enum FenceLine: Int, Hashable, Sendable {
    case none, open, code, close
}

/// Where a line sits in a fenced code block.
enum CodeBlockPosition: Int {
    case first = 1  // the opening ``` line
    case middle = 2  // code
    case last = 3  // the closing ``` line
}

/// The editor's typeface choice (Settings › Editor).
public enum EditorFont: Hashable, Sendable {
    case system
    case serif  // New York
    case monospaced  // SF Mono
    case family(String)
}

/// What the user can change about the editor. Apply with `EditorController.apply(settings:)`.
public struct EditorSettings: Equatable, Sendable {
    public var font: EditorFont = .system
    public var size: CGFloat = 17
    /// Width of the text column; wider windows centre it.
    public var lineWidth: CGFloat = 720
    public init() {}
    public init(font: EditorFont, size: CGFloat, lineWidth: CGFloat) {
        self.font = font; self.size = size; self.lineWidth = lineWidth
    }
}

enum Theme {
    /// Current settings. Main thread only (styling runs on the main thread with the text system).
    nonisolated(unsafe) static var settings = EditorSettings()

    // Type scale, derived from the body size so headings keep their proportions at any size.
    // Body is a notch larger than UI text: this is a reading and writing surface.
    static var bodySize: CGFloat { settings.size }
    static var titleSize: CGFloat { (settings.size * 1.75).rounded() }
    static var headingSizes: [CGFloat] { [26, 22, 19, 17, 17, 17].map { ($0 * settings.size / 17).rounded() } }

    // Vertical rhythm. Every markdown line is its own paragraph, so `paragraphGap` is the space
    // between consecutive lines of prose and between list items alike (Bear spaces them evenly).
    // Lines that belong to one block (a quote, code) close the gap and use `blockLineSpacing`
    // instead, so the block reads as one piece at the same pitch.
    static let lineSpacing: CGFloat = 5
    static let paragraphGap: CGFloat = 7
    static var blockLineSpacing: CGFloat { lineSpacing + paragraphGap }
    /// Space above a heading: more for the big ones, so sections separate.
    static func headingSpaceBefore(level: Int) -> CGFloat { level <= 2 ? 22 : 14 }
    static var columnWidth: CGFloat { settings.lineWidth }

    // Lists: each nesting level indents by `listIndent`; item text starts `listOffset` after the
    // indent, so bullets, numbers and checkboxes all line their text up.
    static let listIndent: CGFloat = 24
    static let listOffset: CGFloat = 26
    /// Deeper list levels still indent (bullet shapes cycle); capped so the text keeps some room.
    static let maxListLevel = 8
    /// Each quote level's indent; its bar sits at the start of it.
    static let quoteIndent: CGFloat = 20
    /// Table cells: inner padding and the extra spacing between rows.
    static let tableCellPad: CGFloat = 8
    static let tableRowSpacing: CGFloat = 10
    static let checkboxSize: CGFloat = 16
    static let bulletSize: CGFloat = 6

    static func font(size: CGFloat = bodySize, bold: Bool = false, italic: Bool = false, mono: Bool = false) -> NSFont {
        var f: NSFont
        if mono {
            // Code is always SF Mono, a touch smaller so it sits level with the text around it.
            f = .monospacedSystemFont(ofSize: size * 0.88, weight: bold ? .semibold : .regular)
        } else {
            f = textFont(size: size, bold: bold)
        }
        if italic { f = NSFontManager.shared.convert(f, toHaveTrait: .italicFontMask) }
        return f
    }

    private static func textFont(size: CGFloat, bold: Bool) -> NSFont {
        let weight: NSFont.Weight = bold ? .bold : .regular
        switch settings.font {
        case .system:
            return .systemFont(ofSize: size, weight: weight)
        case .serif:
            let base = NSFont.systemFont(ofSize: size, weight: weight)
            if let d = base.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: d, size: size) { return f }
            return base
        case .monospaced:
            return .monospacedSystemFont(ofSize: size * 0.92, weight: bold ? .semibold : .regular)
        case .family(let name):
            let fm = NSFontManager.shared
            guard let f = fm.font(withFamily: name, traits: [], weight: 5, size: size) else {
                return .systemFont(ofSize: size, weight: weight)
            }
            return bold ? fm.convert(f, toHaveTrait: .boldFontMask) : f
        }
    }

    static var dim: NSColor { .tertiaryLabelColor }
    static var accent: NSColor { .controlAccentColor }
    /// Drawn as a rounded run behind ==marked== text (see `.sealMark`). Amber rather than pure
    /// yellow: yellow over a dark page turns olive.
    static var highlightBackground: NSColor {
        NSColor(name: nil) { a in
            a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 0.30)
                : NSColor(srgbRed: 1.0, green: 0.84, blue: 0.20, alpha: 0.50)
        }
    }
    /// A translucent version of the label colour that is resolved when it is *drawn*, using the
    /// appearance of the view being drawn. (`NSColor.labelColor.withAlphaComponent(_:)` resolves
    /// immediately against whatever appearance is current when it is called, which bakes dark-mode
    /// white into text styled for a light-mode window.)
    static func translucentLabel(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { _ in NSColor.labelColor.withAlphaComponent(alpha) }
    }

    /// Tag capsule, code block and inline-code fills: neutral, so they work on any background.
    static var capsuleFill: NSColor { translucentLabel(0.10) }
    static var codeBlockFill: NSColor { translucentLabel(0.06) }
    static var inlineCodeFill: NSColor { translucentLabel(0.09) }

    static func paragraphStyle(
        first: CGFloat = 0, head: CGFloat = 0, before: CGFloat = 0, after: CGFloat = Theme.paragraphGap,
        lineSpacing: CGFloat = Theme.lineSpacing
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
