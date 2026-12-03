import AppKit

public final class EditorTextView: NSTextView {
    weak var controller: EditorController?

    private static let listRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-*+]|([0-9]+)\.)([ \t]+)(\[[ xX]\](?:[ \t]+|$))?"#)
    private static let checkboxRegex = try! NSRegularExpression(
        pattern: #"^[ \t]*(?:[-*+]|[0-9]+\.)[ \t]+(\[[ xX]\])(?=[ \t]|$)"#)
    private static let quoteRegex = try! NSRegularExpression(pattern: #"^[ \t]*(?:>[ \t]?)+"#)

    // MARK: Layout

    /// Pads with lineFragmentPadding: changing textContainerInset here feeds back into the frame width.
    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard let container = textContainer else { return }
        let padding = max(48, ((newSize.width - Theme.columnWidth) / 2).rounded())
        if abs(container.lineFragmentPadding - padding) > 0.5 {
            container.lineFragmentPadding = padding
        }
    }

    // MARK: Placeholder

    public var placeholder = "Start with a title. Add #tags anywhere."

    public override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard string.isEmpty, let container = textContainer else { return }
        let origin = NSPoint(
            x: textContainerOrigin.x + container.lineFragmentPadding, y: textContainerOrigin.y)
        placeholder.draw(at: origin, withAttributes: [.font: Theme.font(), .foregroundColor: Theme.dim])
    }

    public override func didChangeText() {
        super.didChangeText()
        if string.count <= 1 { needsDisplay = true }
    }

    // MARK: Focus

    /// Fires on focus gain and loss; the app shows its format bar only while focused.
    public var onFocusChange: ((Bool) -> Void)?

    public override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocusChange?(true) }
        return ok
    }

    public override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok { onFocusChange?(false) }
        return ok
    }

    // MARK: Tab / Shift-Tab

    public override func insertTab(_ sender: Any?) {
        if !inCode, currentLine().list != nil, controller?.apply(.indent) == true { return }
        super.insertTab(sender)
    }

    public override func insertBacktab(_ sender: Any?) {
        if controller?.apply(.outdent) == true { return }
        super.insertBacktab(sender)
    }

    private var inCode: Bool { controller?.isCode(at: selectedRange().location) == true }

    private struct CurrentLine {
        var range: NSRange  // without the line break
        var text: String
        var list: NSTextCheckingResult?
        var quote: NSTextCheckingResult?
        var prefixEnd: Int { range.location + (list ?? quote).map(\.range.upperBound)! }
        var isEmptyItem: Bool { prefixEnd == range.upperBound }
    }

    private func currentLine(at location: Int? = nil) -> CurrentLine {
        let ns = string as NSString
        let para = ns.paragraphRange(
            for: NSRange(location: min(location ?? selectedRange().location, ns.length), length: 0))
        var len = para.length
        while len > 0, [10, 13].contains(ns.character(at: para.location + len - 1)) { len -= 1 }
        let range = NSRange(location: para.location, length: len)
        let text = ns.substring(with: range)
        let whole = NSRange(location: 0, length: len)
        let list = Self.listRegex.firstMatch(in: text, range: whole)
        let quote = list == nil ? Self.quoteRegex.firstMatch(in: text, range: whole) : nil
        return CurrentLine(range: range, text: text, list: list, quote: quote)
    }

    private func replace(_ range: NSRange, with text: String, select: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        replaceCharacters(in: range, with: text)
        didChangeText()
        if let select { setSelectedRange(select) }
    }

    // MARK: Return key

    public override func insertNewline(_ sender: Any?) {
        if inCode {
            let line = currentLine()
            let indent = line.text.prefix(while: { $0 == " " || $0 == "\t" })
            insertText("\n" + indent, replacementRange: selectedRange())
            return
        }
        if !continueBlock() { super.insertNewline(sender) }
    }

    private func continueBlock() -> Bool {
        let sel = selectedRange()
        let line = currentLine(at: sel.location)
        guard line.list != nil || line.quote != nil,
            sel.location >= line.prefixEnd, sel.upperBound <= line.range.upperBound
        else { return false }
        let ns = line.text as NSString

        if let m = line.quote {
            if line.isEmptyItem {
                replace(
                    NSRange(location: line.range.location, length: m.range.length), with: "",
                    select: NSRange(location: line.range.location, length: 0))
            } else {
                insertText("\n" + ns.substring(with: m.range), replacementRange: sel)
            }
            return true
        }

        let m = line.list!
        let indent = ns.substring(with: m.range(at: 1))
        let number = m.range(at: 3).location != NSNotFound ? Int(ns.substring(with: m.range(at: 3))) : nil

        if line.isEmptyItem {
            if indent.isEmpty {
                replace(line.range, with: "", select: NSRange(location: line.range.location, length: 0))
            } else {
                let outdented =
                    indent.hasSuffix("\t") ? String(indent.dropLast()) : String(indent.dropLast(min(2, indent.count)))
                let rest = ns.substring(from: m.range(at: 1).upperBound)
                replace(
                    line.range, with: outdented + rest,
                    select: NSRange(location: line.range.location + (outdented + rest).utf16.count, length: 0))
            }
            return true
        }

        var next = indent
        next += number.map { "\($0 + 1)." } ?? ns.substring(with: m.range(at: 2))
        next += ns.substring(with: m.range(at: 4))
        if m.range(at: 5).location != NSNotFound { next += "[ ] " }
        undoManager?.beginUndoGrouping()
        insertText("\n" + next, replacementRange: sel)
        if let number { renumberList(after: selectedRange().location, indent: indent, startingAt: number + 2) }
        undoManager?.endUndoGrouping()
        return true
    }

    private func renumberList(after location: Int, indent: String, startingAt first: Int) {
        let ns = string as NSString
        var cursor = ns.lineRange(for: NSRange(location: location, length: 0)).upperBound
        var expected = first
        var edits: [(NSRange, String)] = []
        while cursor < ns.length {
            let lineRange = ns.lineRange(for: NSRange(location: cursor, length: 0))
            let text = ns.substring(with: lineRange)
            guard
                let m = Self.listRegex.firstMatch(
                    in: text, range: NSRange(location: 0, length: (text as NSString).length))
            else { break }
            let lineIndent = (text as NSString).substring(with: m.range(at: 1))
            if lineIndent.count < indent.count { break }
            if lineIndent == indent {
                guard m.range(at: 3).location != NSNotFound else { break }
                let numberRange = NSRange(
                    location: lineRange.location + m.range(at: 3).location, length: m.range(at: 3).length)
                if ns.substring(with: numberRange) != "\(expected)" { edits.append((numberRange, "\(expected)")) }
                expected += 1
            }
            cursor = lineRange.upperBound
        }
        let caret = selectedRange()
        for (range, text) in edits.reversed() { replace(range, with: text) }
        setSelectedRange(caret)
    }

    // MARK: Backspace

    public override func deleteBackward(_ sender: Any?) {
        let sel = selectedRange()
        if sel.length == 0, !inCode {
            let line = currentLine(at: sel.location)
            if line.list != nil || line.quote != nil, sel.location == line.prefixEnd, sel.location > line.range.location
            {
                let prefix = NSRange(location: line.range.location, length: line.prefixEnd - line.range.location)
                replace(prefix, with: "", select: NSRange(location: line.range.location, length: 0))
                return
            }
        }
        super.deleteBackward(sender)
    }

    // MARK: Checkbox click

    public override func mouseDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty
        let point = convert(event.locationInWindow, from: nil)
        if plain, event.clickCount == 1, toggleCheckbox(at: point) { return }
        // Links live only in the styled paragraphs, not the text storage, so NSTextView's own
        // link handling never sees them.
        if plain, event.clickCount == 1, let url = link(at: point) {
            _ = controller?.textView(self, clickedOnLink: url, at: characterIndexForInsertion(at: point))
            return
        }
        super.mouseDown(with: event)
    }

    func link(at point: NSPoint) -> URL? {
        guard let tlm = textLayoutManager, let content = tlm.textContentManager, let window else { return nil }
        let length = (string as NSString).length
        let index = characterIndexForInsertion(at: point)
        for i in [index, index - 1] where i >= 0 && i < length {
            guard let location = content.location(content.documentRange.location, offsetBy: i),
                let fragment = tlm.textLayoutFragment(for: location),
                let paragraph = fragment.textElement as? NSTextParagraph
            else { continue }
            let start = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
            let local = i - start
            guard local >= 0, local < paragraph.attributedString.length,
                let url = paragraph.attributedString.attribute(.link, at: local, effectiveRange: nil) as? URL
            else { continue }
            let screen = firstRect(forCharacterRange: NSRange(location: i, length: 1), actualRange: nil)
            let rect = convert(window.convertFromScreen(screen), from: nil)
            if rect.insetBy(dx: -2, dy: -2).contains(point) { return url }
        }
        return nil
    }

    private func toggleCheckbox(at point: NSPoint) -> Bool {
        let ns = string as NSString
        guard ns.length > 0 else { return false }
        let index = characterIndexForInsertion(at: point)
        let para = ns.paragraphRange(for: NSRange(location: min(index, ns.length - 1), length: 0))
        var lineLen = para.length
        while lineLen > 0, [10, 13].contains(ns.character(at: para.location + lineLen - 1)) { lineLen -= 1 }
        let line = ns.substring(with: NSRange(location: para.location, length: lineLen))
        guard let m = Self.checkboxRegex.firstMatch(in: line, range: NSRange(location: 0, length: lineLen)) else {
            return false
        }
        let box = NSRange(location: para.location + m.range(at: 1).location, length: 3)
        // The insertion index maps trailing whitespace to a short line's end, so hit-test the painted rect.
        guard controller?.isCode(at: para.location) != true,
            let layout = textLayoutManager,
            let content = layout.textContentManager,
            let location = content.location(content.documentRange.location, offsetBy: para.location),
            let fragment = layout.textLayoutFragment(for: location) as? DecorationLayoutFragment,
            let rect = fragment.checkboxRect(at: m.range(at: 1).location),
            rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).contains(point)
        else { return false }
        toggleCheckbox(boxAt: box.location)
        return true
    }

    func toggleCheckbox(boxAt location: Int) {
        let ns = string as NSString
        let mark = NSRange(location: location + 1, length: 1)
        guard mark.upperBound <= ns.length else { return }
        replace(mark, with: ns.substring(with: mark) == " " ? "x" : " ")
    }

    // MARK: Accessibility

    public override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + checkboxElements()
    }

    func checkboxElements() -> [NSAccessibilityElement] {
        guard let tlm = textLayoutManager, let content = tlm.textContentManager, let window else { return [] }
        let ns = string as NSString
        var out: [NSAccessibilityElement] = []
        let start = tlm.textViewportLayoutController.viewportRange?.location ?? content.documentRange.location
        let end = tlm.textViewportLayoutController.viewportRange?.endLocation ?? content.documentRange.endLocation
        tlm.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            guard fragment.rangeInElement.location.compare(end) == .orderedAscending else { return false }
            let offset = content.offset(from: content.documentRange.location, to: fragment.rangeInElement.location)
            let line = currentLine(at: offset)
            guard
                let m = Self.checkboxRegex.firstMatch(
                    in: line.text, range: NSRange(location: 0, length: (line.text as NSString).length)),
                controller?.isCode(at: offset) != true,
                let rect = (fragment as? DecorationLayoutFragment)?.checkboxRect(at: m.range(at: 1).location)
            else { return true }
            let box = line.range.location + m.range(at: 1).location
            let checked = ns.substring(with: NSRange(location: box + 1, length: 1)).lowercased() == "x"
            let label = (line.text as NSString).substring(from: min(m.range.upperBound, (line.text as NSString).length))
                .trimmingCharacters(in: .whitespaces)
            let inView = rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            let onScreen = window.convertToScreen(convert(inView, to: nil))
            out.append(
                CheckboxAccessibilityElement(textView: self, box: box, checked: checked, label: label, frame: onScreen))
            return true
        }
        return out
    }
}

final class CheckboxAccessibilityElement: NSAccessibilityElement {
    private weak var textView: EditorTextView?
    private let box: Int
    private let checked: Bool

    init(textView: EditorTextView, box: Int, checked: Bool, label: String, frame: NSRect) {
        self.textView = textView
        self.box = box
        self.checked = checked
        super.init()
        setAccessibilityRole(.checkBox)
        setAccessibilityLabel(label.isEmpty ? "Task" : label)
        setAccessibilityFrame(frame)
        setAccessibilityParent(textView)
    }

    override func accessibilityValue() -> Any? { checked ? 1 : 0 }

    override func accessibilityPerformPress() -> Bool {
        textView?.toggleCheckbox(boxAt: box)
        return true
    }
}
