import CJNI
import Foundation
import ShuinCore

/// `command`: 0 bold, 1 italic, 2 strikethrough, 3 highlight, 4 code, 5 link, 6 heading (`level`),
/// 7 bullet list, 8 numbered list, 9 todo list, 10 quote, 11 indent, 12 outdent.
/// Returns null for no edit, else "rangeStart,rangeLength,selectionStart,selectionLength\n" followed by
/// the replacement; all offsets are UTF-16, as Kotlin strings index.
@_cdecl("Java_app_shuin_core_ShuinCore_format")
public func format(
    _ env: Env, _ this: jobject?, _ text: jstring?, _ command: jint, _ level: jint, _ selectionStart: jint,
    _ selectionLength: jint
) -> jstring? {
    guard let command = formatCommand(Int(command), level: Int(level)),
        let edit = TextFormat.edit(
            for: command, in: swiftString(env, text),
            selection: NSRange(location: Int(selectionStart), length: Int(selectionLength)))
    else { return nil }
    let header = "\(edit.range.location),\(edit.range.length),\(edit.selection.location),\(edit.selection.length)"
    return javaString(env, header + "\n" + edit.replacement)
}

private func formatCommand(_ code: Int, level: Int) -> FormatCommand? {
    switch code {
    case 0: .bold
    case 1: .italic
    case 2: .strikethrough
    case 3: .highlight
    case 4: .code
    case 5: .link
    case 6: .heading(level)
    case 7: .bulletList
    case 8: .numberedList
    case 9: .todoList
    case 10: .quote
    case 11: .indent
    case 12: .outdent
    default: nil
    }
}
