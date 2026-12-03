package app.shuin.editor

// This editor's styling of one line, decoded from the shared core's LineSyntax by LineSyntaxDecoder.

enum class FenceRole { NONE, OPEN, CODE, CLOSE }

enum class RunKind {
    HIDE, DIM, SECONDARY, BOLD, ITALIC, STRIKE, CODE, MARK, LINK,
    TAG, TAG_HASH, TAG_CLOSE, TAG_GAP, ORDERED_MARKER,
}

class Run(val kind: RunKind, val start: Int, val end: Int)

enum class ListKind { BULLET, TASK, ORDERED }

enum class CodePosition { FIRST, MIDDLE, LAST }

sealed interface Block {
    data object Body : Block
    data object Title : Block
    data class Heading(val level: Int) : Block
    data class ListItem(val kind: ListKind, val level: Int, val checked: Boolean, val boxIndex: Int) : Block
    data class Quote(val depth: Int, val endsQuote: Boolean) : Block
    data object Rule : Block
    data class Code(val position: CodePosition, val collapsed: Boolean) : Block
}

// `prefixEnd` > 0: list syntax that stays hidden even at the caret, so the caret must not enter it.
class LineStyle(val block: Block, val runs: List<Run>, val prefixEnd: Int)
