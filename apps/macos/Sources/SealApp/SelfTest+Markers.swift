import AppKit
import Foundation
import SealEditor

// Self-test for hidden Markdown markers: hidden (clear, zero-width) away from the selection,
// visible while the selection touches the span (or, for headings, the line).

extension SelfTest {
    static func markerHiding() {
        step("markdown markers hide away from the caret")
        func hidden(_ s: NSAttributedString, _ i: Int) -> Bool {
            (s.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor) == NSColor.clear
        }
        func style(_ text: String, reveal: NSRange? = nil, title: Bool = false) -> NSAttributedString {
            MarkdownStyler.style(paragraph: text, fence: .none, isTitle: title, reveal: reveal)
        }

        // "a **b** c": markers at 2,3 and 5,6.
        let away = style("a **b** c")
        expect(
            hidden(away, 2) && hidden(away, 6) && !hidden(away, 4),
            "bold markers hidden, text shown when the caret is elsewhere")
        let inside = style("a **b** c", reveal: NSRange(location: 4, length: 0))
        expect(!hidden(inside, 2) && !hidden(inside, 6), "caret inside the span reveals its markers")
        let after = style("a **b** c", reveal: NSRange(location: 7, length: 0))
        expect(!hidden(after, 6), "caret just after the closing marker still reveals it")
        let elsewhere = style("a **b** c", reveal: NSRange(location: 9, length: 0))
        expect(hidden(elsewhere, 2), "caret elsewhere on the same line keeps other spans hidden")

        // Highlight and inline code use the same rule.
        expect(hidden(style("==x=="), 0) && hidden(style("`x`"), 0), "highlight and code markers hide")

        // Hidden markers take no width: the line is as wide as its visible text.
        let plain = NSAttributedString(string: "a b c", attributes: [.font: NSFont.systemFont(ofSize: 17)]).size().width
        let styled = away.size().width
        expect(abs(styled - plain) < 3, "hidden markers are zero-width: \(styled) vs \(plain)")

        // Headings: the "# " shows only while the caret is on that line.
        let heading = style("## Plan")
        expect(hidden(heading, 0) && hidden(heading, 2) && !hidden(heading, 3), "heading marker hidden off the line")
        expect(
            !hidden(style("## Plan", reveal: NSRange(location: 6, length: 0)), 0), "heading marker shows on its line")

        // Links show only their label.
        let link = style("see [docs](https://x.io) now")
        expect(
            hidden(link, 4) && !hidden(link, 5) && hidden(link, 9) && hidden(link, 23),
            "link syntax hidden, label shown")
        expect(
            !hidden(style("see [docs](https://x.io) now", reveal: NSRange(location: 6, length: 0)), 4),
            "caret in the link reveals it")

        // A multi-word tag's closing "#" is syntax: hidden unless the caret is on the tag.
        let tag = style("x #getting started# y")
        expect(hidden(tag, 18) && !hidden(tag, 2), "closing # of a multi-word tag hidden, leading # kept")
        expect(
            !hidden(style("x #getting started# y", reveal: NSRange(location: 10, length: 0)), 18),
            "caret on the tag shows its closing #")
    }

    /// The live path: a real editor in a window restyles paragraphs as the caret moves and as it
    /// gains or loses focus.
    static func markerRevealLive() async {
        step("markers reveal as the caret moves (live editor)")
        let c = EditorController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false  // we hold it; the default double-frees on close
        window.contentView = c.scrollView
        c.scrollView.frame = window.contentView!.bounds
        let other = NSView()
        c.scrollView.superview?.addSubview(other)
        c.load("Title\na **b** c\nplain")
        c.textView.layoutSubtreeIfNeeded()

        func firstMarkerHidden(line: Int) -> Bool? {
            guard let storage = c.textView.textContentStorage else { return nil }
            var result: Bool?
            var index = 0
            storage.enumerateTextElements(from: storage.documentRange.location) { element in
                defer { index += 1 }
                guard index == line, let p = element as? NSTextParagraph else { return index < line }
                result =
                    (p.attributedString.attribute(.foregroundColor, at: 2, effectiveRange: nil) as? NSColor) == .clear
                return false
            }
            return result
        }
        func turn() async { try? await Task.sleep(nanoseconds: 120_000_000) }

        window.makeFirstResponder(c.textView)
        c.textView.setSelectedRange(NSRange(location: 6 + 4, length: 0))  // inside "b"
        await turn()
        expect(firstMarkerHidden(line: 1) == false, "focused caret inside **b** reveals the markers")
        c.textView.setSelectedRange(NSRange(location: 6 + 10 + 2, length: 0))  // on "plain"
        await turn()
        expect(firstMarkerHidden(line: 1) == true, "moving to another line hides them again")
        c.textView.setSelectedRange(NSRange(location: 6 + 4, length: 0))
        await turn()
        window.makeFirstResponder(nil)
        await turn()
        expect(firstMarkerHidden(line: 1) == true, "losing focus hides them")

        // Typing at the end of a note: the caret sits on the empty last line, *after* the line
        // above's break, so that line's markers must stay hidden (it used to count as touched).
        c.load("Title\na **b** c\n")
        window.makeFirstResponder(c.textView)
        c.textView.setSelectedRange(NSRange(location: (c.textView.string as NSString).length, length: 0))
        await turn()
        let ns = c.textView.string as NSString
        c.textView.textStorage?.edited(
            .editedAttributes, range: NSRange(location: 0, length: ns.length), changeInLength: 0)
        await turn()
        expect(firstMarkerHidden(line: 1) == true, "caret on the empty last line leaves the line above hidden")
        window.close()
    }

    /// Settings apply live, the BIU toggle is remembered, and the title moves into the top row
    /// once it scrolls away. Restores whatever the user had set.
    static func editorChrome(_ model: AppModel) async {
        step("editor settings, format bar toggle, title on scroll")
        let savedSettings = model.editorSettings, savedBar = model.showsFormatBar
        defer { model.editorSettings = savedSettings; model.showsFormatBar = savedBar }

        guard let editor = model.activeEditor else { expect(false, "editor is mounted"); return }
        model.editorSettings = EditorSettings(font: .serif, size: 20, lineWidth: 640)
        let font = editor.textView.font
        expect(font?.pointSize == 20, "text size applies to the open editor: \(String(describing: font?.pointSize))")
        expect(
            font?.fontDescriptor.symbolicTraits.contains(.monoSpace) == false
                && font?.familyName != NSFont.systemFont(ofSize: 20).familyName,
            "New York replaces the system font: \(String(describing: font?.familyName))")
        expect(UserDefaults.standard.double(forKey: "editorFontSize") == 20, "settings are remembered")
        model.editorSettings = EditorSettings()

        model.showsFormatBar = !savedBar
        expect(UserDefaults.standard.bool(forKey: "showsFormatBar") == !savedBar, "format bar toggle is remembered")

        // A long note: scrolling past the first line shows the title in the top row.
        model.selectSidebar(.all)
        model.newNote()
        await settle()
        guard let id = model.selectedNoteID else { expect(false, "long note created"); return }
        model.edit(id, "# Scroll title\n" + (1...120).map { "Line \($0)" }.joined(separator: "\n"))
        await settle()
        editor.textView.layoutSubtreeIfNeeded()
        let clip = editor.scrollView.contentView
        clip.scroll(to: NSPoint(x: 0, y: 0))
        await settle()
        expect(!model.titleScrolledAway, "at the top the title is in the text, not the top row")
        clip.scroll(to: NSPoint(x: 0, y: 300))
        editor.scrollView.reflectScrolledClipView(clip)
        await settle()
        expect(model.titleScrolledAway, "scrolled down, the top row shows the title (offset \(clip.bounds.origin.y))")
        model.deleteForever(id)
        await settle()
    }
}
