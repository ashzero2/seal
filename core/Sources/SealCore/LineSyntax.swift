/// A line's role in a fenced code block, from the fence rule (`spec/RULES.md` section 1).
public enum FenceLine: Int, Hashable, Sendable {
    case none, open, code, close
}

/// What one markdown line is and where its syntax sits. `MarkdownSyntax` decides it; each platform's
/// editor only draws it (hiding or dimming the syntax, never changing the text). Offsets are UTF-16
/// code units into the line, the indices of NSString and Java/Kotlin strings.
/// `revealed` means the caret or selection touches it, so its syntax is shown (dimmed), not hidden.
public struct LineSyntax: Equatable, Sendable {
    public var block: Block
    /// In the order a renderer must apply them: later ones may restyle text earlier ones touched.
    public var inlines: [Inline]

    public enum CodePosition: Int, Sendable { case first = 1, middle, last }
    public enum TableRowKind: Int, Hashable, Sendable { case header, delimiter, body }
    public enum ListMarker: Equatable, Sendable {
        case bullet
        case ordered
        case task(checked: Bool)
    }

    public enum TablePipe: Equatable, Sendable {
        case leading(at: Int)
        /// Ends the cell that starts at `cellStart`.
        case separator(at: Int, cellStart: Int)
        /// The last pipe; everything after it is whitespace.
        case closing(at: Int)
    }

    public struct ListItem: Equatable, Sendable {
        public var marker: ListMarker
        /// Nesting depth from the indent, two columns per level (a tab counts four), capped at 8.
        public var level: Int
        public var indent: Range<Int>
        /// `-`, `*`, `+` or `12.`
        public var markerRange: Range<Int>
        /// Whitespace between the marker and the box or text.
        public var afterMarker: Range<Int>
        /// `[ ]` or `[x]` plus its trailing whitespace.
        public var box: Range<Int>?
        public var contentStart: Int

        public init(
            marker: ListMarker, level: Int, indent: Range<Int>, markerRange: Range<Int>, afterMarker: Range<Int>,
            box: Range<Int>?, contentStart: Int
        ) {
            self.marker = marker; self.level = level; self.indent = indent; self.markerRange = markerRange
            self.afterMarker = afterMarker; self.box = box; self.contentStart = contentStart
        }
    }

    public enum Block: Equatable, Sendable {
        case paragraph
        /// The note's first line when it is not a heading.
        case title
        /// `hashes` is the `#` run; `marker` also covers the spaces after it.
        case heading(level: Int, hashes: Range<Int>, marker: Range<Int>, revealed: Bool)
        case quote(depth: Int, prefix: Range<Int>, revealed: Bool)
        case listItem(ListItem)
        case rule(revealed: Bool)
        case code(position: CodePosition, isFence: Bool, revealed: Bool)
        case tableRow(kind: TableRowKind, pipes: [TablePipe], revealed: Bool)
    }

    public enum Inline: Equatable, Sendable {
        /// A backslash at `at` escapes the character after it.
        case escape(at: Int, revealed: Bool)
        /// `range` includes the backtick runs, each `markerLength` long.
        case code(Range<Int>, markerLength: Int, revealed: Bool)
        case image(Range<Int>, alt: Range<Int>, url: String, revealed: Bool)
        case link(Range<Int>, label: Range<Int>, url: String, revealed: Bool)
        /// `<https://…>`: the angle brackets are the syntax.
        case autolink(Range<Int>, url: String, revealed: Bool)
        case bareURL(Range<Int>, url: String)
        /// `~~text~~`: two-character markers each side.
        case strike(Range<Int>, revealed: Bool)
        /// `==text==`: two-character markers each side.
        case highlight(Range<Int>, revealed: Bool)
        case emphasis(open: Range<Int>, close: Range<Int>, strong: Bool, revealed: Bool)
        /// From the `#`; `closingHash` when a multi-word tag ends in `#`.
        case tag(Range<Int>, closingHash: Bool, revealed: Bool)
    }

    public init(block: Block, inlines: [Inline] = []) {
        self.block = block
        self.inlines = inlines
    }
}
