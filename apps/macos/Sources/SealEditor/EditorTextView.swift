import AppKit

/// NSTextView (TextKit 2) with the markdown-specific behaviour that plain NSTextView lacks:
/// list continuation on Return, click-to-toggle checkboxes, and a centred readable column.
public final class EditorTextView: NSTextView {
    weak var controller: EditorController?

    private static let listRegex = try! NSRegularExpression(
        pattern: #"^([ \t]*)([-*+]|([0-9]+)\.)([ \t]+)(\[[ xX]\][ \t]+)?"#)
    private static let checkboxRegex = try! NSRegularExpression(
        pattern: #"^[ \t]*(?:[-*+]|[0-9]+\.)[ \t]+(\[[ xX]\])"#)

    // MARK: Layout

    /// Centres a readable column. Uses lineFragmentPadding rather than textContainerInset: changing
    /// the inset from inside setFrameSize feeds back into the frame width (it ballooned to 1900pt).
    public override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        guard let container = textContainer else { return }
        let padding = max(32, ((newSize.width - Theme.columnWidth) / 2).rounded())
        if abs(container.lineFragmentPadding - padding) > 0.5 {
            container.lineFragmentPadding = padding
        }
    }

    // MARK: Focus

    /// Called when the editor gains or loses keyboard focus (the app shows its format bar only
    /// while the editor has focus).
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

    /// Tab in a list item nests it one level deeper; elsewhere it inserts a tab as usual.
    public override func insertTab(_ sender: Any?) {
        if currentLineIsListItem(), controller?.apply(.indent) == true { return }
        super.insertTab(sender)
    }

    /// Shift-Tab takes a list item (or any indented line) out one level.
    public override func insertBacktab(_ sender: Any?) {
        if controller?.apply(.outdent) == true { return }
        super.insertBacktab(sender)
    }

    private func currentLineIsListItem() -> Bool {
        let ns = string as NSString
        let para = ns.paragraphRange(for: NSRange(location: min(selectedRange().location, ns.length), length: 0))
        let line = ns.substring(with: para)
        return Self.listRegex.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    // MARK: Return key

    public override func insertNewline(_ sender: Any?) {
        if !continueList() { super.insertNewline(sender) }
    }

    /// Return in a list item starts the next item; Return on an empty item ends the list.
    private func continueList() -> Bool {
        guard selectedRange().length == 0 else { return false }
        let ns = string as NSString
        let caret = selectedRange().location
        let para = ns.paragraphRange(for: NSRange(location: caret, length: 0))
        var lineLen = para.length
        while lineLen > 0, [10, 13].contains(ns.character(at: para.location + lineLen - 1)) { lineLen -= 1 }
        let line = ns.substring(with: NSRange(location: para.location, length: lineLen))
        guard let m = Self.listRegex.firstMatch(in: line, range: NSRange(location: 0, length: lineLen)) else { return false }
        let prefixEnd = para.location + m.range.upperBound
        guard caret >= prefixEnd else { return false }

        if prefixEnd == para.location + lineLen {  // empty item: end the list
            let r = NSRange(location: para.location, length: lineLen)
            if shouldChangeText(in: r, replacementString: "") {
                replaceCharacters(in: r, with: "")
                didChangeText()
            }
            setSelectedRange(NSRange(location: para.location, length: 0))
            return true
        }

        let nsLine = line as NSString
        var next = nsLine.substring(with: m.range(at: 1))
        if m.range(at: 3).location != NSNotFound, let n = Int(nsLine.substring(with: m.range(at: 3))) {
            next += "\(n + 1)."
        } else {
            next += nsLine.substring(with: m.range(at: 2))
        }
        next += nsLine.substring(with: m.range(at: 4))
        if m.range(at: 5).location != NSNotFound { next += "[ ] " }
        insertText("\n" + next, replacementRange: selectedRange())
        return true
    }

    // MARK: Checkbox click

    public override func mouseDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .shift, .option, .control]).isEmpty
        if plain, event.clickCount == 1, toggleCheckbox(at: convert(event.locationInWindow, from: nil)) { return }
        super.mouseDown(with: event)
    }

    private func toggleCheckbox(at point: NSPoint) -> Bool {
        let ns = string as NSString
        guard ns.length > 0 else { return false }
        let index = characterIndexForInsertion(at: point)
        let para = ns.paragraphRange(for: NSRange(location: min(index, ns.length - 1), length: 0))
        var lineLen = para.length
        while lineLen > 0, [10, 13].contains(ns.character(at: para.location + lineLen - 1)) { lineLen -= 1 }
        let line = ns.substring(with: NSRange(location: para.location, length: lineLen))
        guard let m = Self.checkboxRegex.firstMatch(in: line, range: NSRange(location: 0, length: lineLen)) else { return false }
        let box = NSRange(location: para.location + m.range(at: 1).location, length: 3)
        // The drawn box covers the three characters "[ ]", so a click anywhere across them,
        // including either edge, toggles it. Clicks to the left or right place the caret.
        guard index >= box.location, index <= box.location + 3 else { return false }
        let mark = NSRange(location: box.location + 1, length: 1)
        let replacement = ns.substring(with: mark) == " " ? "x" : " "
        if shouldChangeText(in: mark, replacementString: replacement) {
            replaceCharacters(in: mark, with: replacement)
            didChangeText()
        }
        return true
    }
}
