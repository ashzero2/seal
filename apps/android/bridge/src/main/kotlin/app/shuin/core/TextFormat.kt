package app.shuin.core

/** Editor commands from RULES.md section 6; [level] is only read by [Heading] (0 removes the marker). */
sealed class FormatCommand(internal val code: Int, internal val level: Int = 0) {
    data object Bold : FormatCommand(0)
    data object Italic : FormatCommand(1)
    data object Strikethrough : FormatCommand(2)
    data object Highlight : FormatCommand(3)
    data object Code : FormatCommand(4)
    data object Link : FormatCommand(5)
    data class Heading(val depth: Int) : FormatCommand(6, depth)
    data object BulletList : FormatCommand(7)
    data object NumberedList : FormatCommand(8)
    data object TodoList : FormatCommand(9)
    data object Quote : FormatCommand(10)
    data object Indent : FormatCommand(11)
    data object Outdent : FormatCommand(12)
}

/** Replace `[rangeStart, rangeEnd)` with [replacement], then select `[selectionStart, selectionEnd)`. UTF-16. */
data class TextEdit(
    val rangeStart: Int,
    val rangeEnd: Int,
    val replacement: String,
    val selectionStart: Int,
    val selectionEnd: Int,
)

object TextFormat {
    fun edit(command: FormatCommand, text: String, selectionStart: Int, selectionEnd: Int): TextEdit? {
        val start = minOf(selectionStart, selectionEnd)
        val length = maxOf(selectionStart, selectionEnd) - start
        val encoded = ShuinCore.format(text, command.code, command.level, start, length) ?: return null
        val newline = encoded.indexOf('\n')
        val (rangeStart, rangeLength, selStart, selLength) = encoded.substring(0, newline).split(',').map(String::toInt)
        return TextEdit(rangeStart, rangeStart + rangeLength, encoded.substring(newline + 1), selStart, selStart + selLength)
    }
}
