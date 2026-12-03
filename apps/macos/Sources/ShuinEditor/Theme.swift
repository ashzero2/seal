import AppKit
import ShuinCore

extension NSAttributedString.Key {
    static let shuinTag = NSAttributedString.Key("shuin.tag")
    /// On a (hidden) unordered-list marker: the nesting level (0, 1, 2). Drawn as a dot, ring or diamond.
    static let shuinBullet = NSAttributedString.Key("shuin.bullet")
    /// On the `[ ]` / `[x]` of a task item: whether it is checked. Drawn as a rounded box.
    static let shuinCheckbox = NSAttributedString.Key("shuin.checkbox")
    static let shuinQuote = NSAttributedString.Key("shuin.quote")
    static let shuinRule = NSAttributedString.Key("shuin.rule")
    static let shuinImage = NSAttributedString.Key("shuin.image")
    static let shuinTableRow = NSAttributedString.Key("shuin.tableRow")
    /// On a fenced-code line: its position in the block, so the block is drawn as one rounded rectangle.
    static let shuinCodeBlock = NSAttributedString.Key("shuin.codeBlock")
    /// Inline `code` and ==marked== runs: drawn as rounded backgrounds by the layout fragment.
    static let shuinInlineCode = NSAttributedString.Key("shuin.inlineCode")
    static let shuinMark = NSAttributedString.Key("shuin.mark")
}

enum CodeBlockPosition: Int {
    case first = 1
    case middle = 2
    case last = 3
}

public enum EditorFont: Hashable, Sendable {
    case sourceSans  // bundled, as on Android
    case system
    case serif  // New York
    case monospaced  // SF Mono
    case family(String)
}

public enum LineSpacing: String, CaseIterable, Sendable {
    case tight, normal, relaxed
}

/// Apply with `EditorController.apply(settings:)`.
public struct EditorSettings: Equatable, Sendable {
    public var font: EditorFont = .sourceSans
    public var size: CGFloat = 17
    /// Width of the text column; wider windows centre it.
    public var lineWidth: CGFloat = 680
    public var lineSpacing: LineSpacing = .normal
    public var checksSpelling = true
    /// Curly quotes and dashes while typing; off by default because they rewrite what you type.
    public var smartPunctuation = false
    /// A tag's icon in place of its `#` in the capsule, when it has one (`EditorController.tagSymbol`).
    public var showsTagIcons = true
    public init() {}
    public init(font: EditorFont, size: CGFloat, lineWidth: CGFloat) {
        self.font = font; self.size = size; self.lineWidth = lineWidth
    }
}

public enum BundledFonts {
    /// Registers Source Sans 3 for this process; safe to call repeatedly.
    public static func register() { _ = registered }

    private static let registered: Void = {
        for url in Bundle.module.urls(forResourcesWithExtension: "ttf", subdirectory: "Fonts") ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    static let sourceSans = "Source Sans 3"
}

enum Theme {
    /// Main thread only: styling runs with the text system.
    nonisolated(unsafe) static var settings = EditorSettings()

    // Derived from the body size so headings keep their proportions at any size.
    static var bodySize: CGFloat { settings.size }
    static var titleSize: CGFloat { (settings.size * 1.85).rounded() }
    static var headingSizes: [CGFloat] { [26, 22, 19, 17, 17, 17].map { ($0 * settings.size / 17).rounded() } }

    // Each markdown line is a paragraph: `paragraphGap` spaces prose and list items alike, while
    // lines of one block (quote, code) use `blockLineSpacing` so the block reads as one piece.
    static var lineSpacing: CGFloat {
        switch settings.lineSpacing {
        case .tight: 2
        case .normal: 4
        case .relaxed: 8
        }
    }
    static let paragraphGap: CGFloat = 5
    static var blockLineSpacing: CGFloat { lineSpacing + paragraphGap }
    static func headingSpaceBefore(level: Int) -> CGFloat { level <= 2 ? 22 : 14 }
    static var columnWidth: CGFloat { settings.lineWidth }

    // Item text starts at `listOffset` so bullets, numbers and checkboxes line their text up.
    static let listIndent: CGFloat = 24
    static let listOffset: CGFloat = 30
    /// Deeper list levels still indent (bullet shapes cycle); capped so the text keeps some room.
    static let maxListLevel = 8
    static let quoteIndent: CGFloat = 20
    static let tableCellPad: CGFloat = 8
    static let tableRowSpacing: CGFloat = 10
    static let checkboxSize: CGFloat = 17
    static let bulletSize: CGFloat = 5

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
        case .sourceSans:
            BundledFonts.register()
            let fm = NSFontManager.shared
            // Semibold, not bold: Source Sans's bold reads heavier than SF's at heading sizes.
            guard let f = fm.font(withFamily: BundledFonts.sourceSans, traits: [], weight: bold ? 8 : 5, size: size)
            else { return .systemFont(ofSize: size, weight: weight) }
            return f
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

    /// Main thread only, like `settings`; set by `EditorController.apply(theme:accent:)`.
    nonisolated(unsafe) static var palette = EditorPalette(theme: Themes.standard, accent: nil)

    static var text: NSColor { palette.text }
    static var secondary: NSColor { palette.secondary }
    static var dim: NSColor { palette.dim }
    static var accent: NSColor { palette.accent }
    /// Amber rather than yellow: yellow over a dark page turns olive.
    static var highlightBackground: NSColor {
        NSColor(name: nil) { a in
            a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 0.30)
                : NSColor(srgbRed: 1.0, green: 0.84, blue: 0.20, alpha: 0.50)
        }
    }
    /// Resolved at draw time: `labelColor.withAlphaComponent` alone would bake in the current
    /// appearance, so dark-mode white leaks into light-mode text.
    static func translucentLabel(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { _ in NSColor.labelColor.withAlphaComponent(alpha) }
    }

    static func translucentAccent(_ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { _ in NSColor.controlAccentColor.withAlphaComponent(alpha) }
    }

    /// Code block and inline-code fills: neutral, so they work on any background.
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
            .foregroundColor: Theme.text,
            .paragraphStyle: paragraphStyle(),
        ]
    }
}
