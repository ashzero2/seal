import Foundation

/// `spec/RULES.md` section 7: file names for "Export all notes".
public enum ExportNames {
    private static let reserved: Set<Unicode.Scalar> = ["/", "\\", ":", "*", "?", "\"", "<", ">", "|"]
    private static let maxLength = 80

    public static func fileNames(forTitles titles: [String]) -> [String] {
        var used = Set<String>()
        return titles.map { title in
            let base = baseName(title)
            var name = base
            var number = 2
            while used.contains(name.lowercased()) {
                name = "\(base) \(number)"
                number += 1
            }
            used.insert(name.lowercased())
            return name + ".md"
        }
    }

    private static func baseName(_ title: String) -> String {
        let replaced = title.unicodeScalars.map { s -> Unicode.Scalar in
            reserved.contains(s) || s.value < 0x20 || s.value == 0x7F ? "-" : s
        }
        var text = String(String.UnicodeScalarView(replaced))
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
        text = trimmed(text)
        text = trimmed(String(String.UnicodeScalarView(text.unicodeScalars.prefix(maxLength))))
        return text.isEmpty ? "Untitled" : text
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet(charactersIn: " ."))
    }
}
