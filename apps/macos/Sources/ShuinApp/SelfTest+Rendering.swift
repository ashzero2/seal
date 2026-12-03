import AppKit
import Foundation
import ShuinEditor

extension SelfTest {
    static func markdownRendering() {
        step("markdown rendering: emphasis, escapes, links, blocks")
        func style(_ text: String, table: TableRowContext? = nil) -> NSAttributedString {
            MarkdownStyler.style(paragraph: text, fence: .none, table: table)
        }
        func hidden(_ s: NSAttributedString, _ i: Int) -> Bool {
            (s.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor) == NSColor.clear
        }
        func traits(_ s: NSAttributedString, _ i: Int) -> NSFontTraitMask {
            guard let f = s.attribute(.font, at: i, effectiveRange: nil) as? NSFont else { return [] }
            return NSFontManager.shared.traits(of: f)
        }
        func allHidden(_ s: NSAttributedString, _ r: Range<Int>) -> Bool { r.allSatisfy { hidden(s, $0) } }

        let both = style("x ***both*** y")
        expect(allHidden(both, 2..<5) && allHidden(both, 9..<12), "***both*** hides all six stars")
        expect(
            traits(both, 6).contains(.boldFontMask) && traits(both, 6).contains(.italicFontMask),
            "***both*** is bold and italic")

        let nested = style("**bold *it***")
        expect(
            allHidden(nested, 0..<2) && hidden(nested, 7) && allHidden(nested, 10..<13),
            "**bold *it*** hides every marker")
        expect(
            traits(nested, 8).contains(.italicFontMask) && traits(nested, 8).contains(.boldFontMask),
            "nested italic inside bold")

        let snake = style("snake_case_name")
        expect(!hidden(snake, 5) && !traits(snake, 6).contains(.italicFontMask), "intraword underscores stay literal")
        let math = style("2 * 3 * 4")
        expect(!hidden(math, 2) && !hidden(math, 6), "spaced stars are not emphasis")

        let escaped = style(#"a \*literal\* b"#)
        expect(
            hidden(escaped, 2) && !hidden(escaped, 3) && hidden(escaped, 11) && !hidden(escaped, 12),
            "escapes hide the backslash and keep the star")
        expect(!traits(escaped, 6).contains(.italicFontMask), "escaped stars do not italicise")

        let parens = style("see [Swift](https://en.wikipedia.org/wiki/Swift_(language)) now")
        let close = ("see [Swift](https://en.wikipedia.org/wiki/Swift_(language))" as NSString).length - 1
        expect(hidden(parens, close) && !hidden(parens, close + 1), "a URL with parentheses is one link")
        expect(parens.attribute(.link, at: 5, effectiveRange: nil) is URL, "link labels carry a clickable URL")
        expect(!traits(parens, 50).contains(.italicFontMask), "underscores in a URL are not emphasis")

        let auto = style("go <https://x.io> and https://y.io/a_b.")
        expect(
            hidden(auto, 3) && auto.attribute(.link, at: 5, effectiveRange: nil) != nil,
            "autolinks hide brackets and link")
        expect(auto.attribute(.link, at: 26, effectiveRange: nil) != nil, "bare URLs are links")
        expect(
            auto.attribute(
                .link, at: ("go <https://x.io> and https://y.io/a_b." as NSString).length - 1, effectiveRange: nil)
                == nil,
            "trailing punctuation is not part of a bare URL")

        let image = style("![cat](https://x.io/c.png)")
        expect(
            hidden(image, 0) && !hidden(image, 2)
                && image.attribute(.shuinImageForTest, at: 2, effectiveRange: nil) != nil,
            "images show their alt text in a capsule")

        let rule = style("---")
        expect(
            allHidden(rule, 0..<3) && rule.attribute(.shuinRuleForTest, at: 0, effectiveRange: nil) != nil,
            "--- is a rule")
        expect(
            rule.attribute(.shuinRuleForTest, at: 0, effectiveRange: nil) != nil
                && style("- - -").attribute(.shuinRuleForTest, at: 0, effectiveRange: nil) != nil,
            "spaced rules count too")

        let quote = style(">> deep")
        expect(
            quote.attribute(.shuinQuoteForTest, at: 3, effectiveRange: nil) as? Int == 2 && allHidden(quote, 0..<3),
            "nested quotes keep their depth")

        let notTask = style("- [ ]task")
        expect(
            notTask.attribute(.shuinCheckboxForTest, at: 2, effectiveRange: nil) == nil, "- [ ]task is not a checkbox")
        expect(
            style("- [ ]").attribute(.shuinCheckboxForTest, at: 2, effectiveRange: nil) != nil,
            "- [ ] at end of line is a checkbox")

        let editor = EditorController()
        editor.apply(settings: EditorSettings(font: .monospaced, size: 17, lineWidth: 680))
        let tagged = style("text #tag")
        let bodyFont = tagged.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let tagFont = tagged.attribute(.font, at: 6, effectiveRange: nil) as? NSFont
        expect(bodyFont?.familyName == tagFont?.familyName, "tags use the selected editor font")

        // A wrapped item's second line starts at the paragraph's headIndent, so the first line's text must too.
        for font in [EditorFont.sourceSans, .monospaced] {
            editor.apply(settings: EditorSettings(font: font, size: 17, lineWidth: 680))
            for (line, start) in [("- [ ] task", 6), ("- [x] done", 6), ("- bullet", 2), ("12. twelfth", 4)] {
                let s = style(line)
                let prefix = s.attributedSubstring(from: NSRange(location: 0, length: start)).size().width
                let head =
                    (s.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.headIndent ?? -1
                expect(
                    abs(prefix - head) < 0.5,
                    "\(font) \"\(line)\": text starts at \(prefix), wrapped lines at \(head)")
            }
        }
        editor.apply(settings: EditorSettings())

        func indent(_ s: NSAttributedString) -> CGFloat {
            (s.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.firstLineHeadIndent ?? -1
        }
        expect(indent(style("        - deep")) > indent(style("    - mid")), "list levels past the third still indent")

        let row = style("| a | bb |", table: TableRowContext(kind: .body, columns: 2, columnWidth: 120))
        expect(hidden(row, 0) && hidden(row, 4) && hidden(row, 9), "table pipes are hidden")
        let cellStart = row.attributedSubstring(from: NSRange(location: 0, length: 6)).size().width
        expect(abs(cellStart - 120 - 8) < 6, "the second cell starts one column over: \(cellStart)")
        decorationGeometry()
    }

    /// Capsules are drawn from glyph positions; after a kerned character the caret offset is off by half the kern.
    static func decorationGeometry() {
        let editor = EditorController()
        editor.textView.setFrameSize(NSSize(width: 800, height: 400))
        editor.load("x #beta")
        guard let tlm = editor.textView.textLayoutManager else { expect(false, "editor has TextKit 2"); return }
        tlm.ensureLayout(for: tlm.documentRange)
        var checked = false
        tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { f in
            guard let line = f.textLineFragments.first else { return true }
            let text = line.attributedString
            var drawn: CGFloat = 0
            for i in 0..<4 {  // x, space, #, b
                let x = GlyphGeometry.x(line, line.characterRange.location + i)
                expect(abs(x - drawn) < 0.75, "glyph \(i) of \"x #beta\" is drawn at \(drawn), placed at \(x)")
                let font = text.attribute(.font, at: i, effectiveRange: nil) as? NSFont ?? .systemFont(ofSize: 17)
                let kern = text.attribute(.kern, at: i, effectiveRange: nil) as? CGFloat ?? 0
                drawn +=
                    (text.string as NSString).substring(with: NSRange(location: i, length: 1))
                    .size(withAttributes: [.font: font]).width + kern
            }
            checked = true
            return false
        }
        expect(checked, "\"x #beta\" was laid out")

        func spaceBefore(_ s: NSAttributedString) -> CGFloat {
            (s.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle)?.paragraphSpacingBefore
                ?? -1
        }
        let afterText = MarkdownStyler.style(paragraph: "## Plan", fence: .none, followsBlank: false)
        let afterBlank = MarkdownStyler.style(paragraph: "## Plan", fence: .none, followsBlank: true)
        expect(spaceBefore(afterText) > 0, "a heading right after text keeps its top spacing")
        expect(spaceBefore(afterBlank) == 0, "a blank line above a heading replaces its top spacing")

        // Live: the editor must tell the styler what is above, and restyle when that changes.
        func headingSpacing(_ body: String) -> CGFloat {
            editor.load(body)
            var found: CGFloat = -1
            tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { f in
                guard let p = f.textElement as? NSTextParagraph, p.attributedString.string.hasPrefix("## ") else {
                    return true
                }
                found = spaceBefore(p.attributedString)
                return false
            }
            return found
        }
        expect(headingSpacing("Title\nText\n\n## Plan") == 0, "live: heading after a blank line has no extra gap")
        expect(headingSpacing("Title\nText\n## Plan") > 0, "live: heading right after text keeps its gap")
        editor.load("Title\nText\n\n## Plan")
        if let storage = editor.textView.textStorage {
            storage.replaceCharacters(in: NSRange(location: 11, length: 0), with: "x")  // type into the blank line
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        var restyled: CGFloat = -1
        tlm.enumerateTextLayoutFragments(from: tlm.documentRange.location, options: [.ensuresLayout]) { f in
            guard let p = f.textElement as? NSTextParagraph, p.attributedString.string.hasPrefix("## ") else {
                return true
            }
            restyled = spaceBefore(p.attributedString)
            return false
        }
        expect(restyled > 0, "typing into the blank line above a heading gives it its gap back: \(restyled)")
    }
}

extension NSAttributedString.Key {
    static let shuinImageForTest = NSAttributedString.Key("shuin.image")
    static let shuinRuleForTest = NSAttributedString.Key("shuin.rule")
    static let shuinQuoteForTest = NSAttributedString.Key("shuin.quote")
    static let shuinCheckboxForTest = NSAttributedString.Key("shuin.checkbox")
}
