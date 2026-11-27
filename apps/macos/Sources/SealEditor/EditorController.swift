import AppKit
import SealCore

/// Owns the scroll view + text view and wires TextKit 2 delegates.
///
/// Styling is display-only: the text storage stays plain markdown and NSTextContentStorage asks us
/// for a styled NSTextParagraph per paragraph, lazily and only for what is laid out.
public final class EditorController: NSObject, NSTextContentStorageDelegate, NSTextLayoutManagerDelegate, NSTextViewDelegate {
    public let scrollView = NSScrollView()
    public let textView: EditorTextView

    /// Called after every *user* edit with the full new text. Not called by `load`.
    public var onTextChange: ((String) -> Void)?
    private var isLoading = false

    /// UTF-16 offsets of every fence-marker line. A paragraph is inside a fence when an odd number
    /// of markers precede it. Rebuilt after each edit (a cheap linear scan).
    private var fenceStarts: [Int] = []
    private var fenceInvalidationPending = false
    private var editObserver: NSObjectProtocol?

    public override init() {
        textView = EditorTextView(usingTextLayoutManager: true)
        super.init()
        textView.controller = self
        textView.delegate = self

        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainerInset = NSSize(width: 0, height: 36)
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 700)

        textView.isRichText = false
        textView.font = Theme.font()
        textView.textColor = .labelColor
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = Theme.accent
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        // macOS edits text on its own unless told not to: spelling auto-correction, word
        // completion, smart insert/delete (adds and eats spaces around words) and inline predictions
        // (grey suggested text). Any of these rewrites markdown behind the styler's back, e.g. inside
        // "- [ ]". Spelling is still underlined, just never changed without asking.
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.isGrammarCheckingEnabled = false
        if #available(macOS 14.0, *) { textView.inlinePredictionType = .no }

        // Same initial size as the text view: the .width autoresizing mask applies the scroll view's
        // size *delta*, so a zero-size scroll view would add the full window width to the text view.
        scrollView.frame = textView.frame
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        textView.onFocusChange = { [weak self] focused in
            self?.scheduleRevealUpdate()
            self?.onFocusChange?(focused)
        }
        textView.textContentStorage?.delegate = self
        textView.textLayoutManager?.delegate = self

        if let storage = textView.textStorage {
            editObserver = NotificationCenter.default.addObserver(
                forName: NSTextStorage.didProcessEditingNotification, object: storage, queue: nil
            ) { [weak self] note in
                guard let storage = note.object as? NSTextStorage,
                      storage.editedMask.contains(.editedCharacters) else { return }
                self?.storageDidEdit(storage)
            }
        }
    }

    /// Replaces the document (e.g. when another note is selected). Resets selection, scroll and
    /// undo history, and does not call `onTextChange`.
    public func load(_ text: String) {
        isLoading = true
        defer { isLoading = false }
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.scrollToBeginningOfDocument(nil)
        textView.undoManager?.removeAllActions()
        fenceStarts = Self.fenceLineStarts(in: textView.string as NSString, region: NSRange(location: 0, length: (textView.string as NSString).length))
        titleStart = Self.firstNonBlankLineStart(in: textView.string as NSString)
    }

    /// Replaces the document with text that changed outside the editor (a sync merged a remote edit)
    /// while keeping the caret, selection and scroll position. Only the differing middle is
    /// replaced, so anything the user is looking at stays put. Does not call `onTextChange`.
    ///
    /// The undo history is cleared: its recorded ranges refer to text that no longer exists.
    public func adoptExternalText(_ text: String) {
        guard let storage = textView.textStorage else { return }
        let old = storage.string as NSString
        let new = text as NSString
        if old.isEqual(to: text) { return }

        // Common prefix / suffix in UTF-16 units, never splitting a surrogate pair.
        func isHigh(_ u: unichar) -> Bool { (0xD800...0xDBFF).contains(u) }
        func isLow(_ u: unichar) -> Bool { (0xDC00...0xDFFF).contains(u) }
        var prefix = 0
        let limit = min(old.length, new.length)
        while prefix < limit, old.character(at: prefix) == new.character(at: prefix) { prefix += 1 }
        if prefix > 0, isHigh(old.character(at: prefix - 1)) { prefix -= 1 }
        var suffix = 0
        while suffix < limit - prefix, old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix) { suffix += 1 }
        if suffix > 0, isLow(old.character(at: old.length - suffix)) { suffix -= 1 }

        let removed = NSRange(location: prefix, length: old.length - prefix - suffix)
        let inserted = new.substring(with: NSRange(location: prefix, length: new.length - prefix - suffix))
        let insertedLength = (inserted as NSString).length

        // Map the selection through the edit.
        func mapped(_ location: Int) -> Int {
            if location <= removed.location { return location }
            if location >= removed.location + removed.length { return location + insertedLength - removed.length }
            return removed.location + insertedLength  // inside the replaced text: end of the new text
        }
        let selection = textView.selectedRange()
        let start = mapped(selection.location)
        let end = mapped(selection.location + selection.length)

        isLoading = true
        defer { isLoading = false }
        storage.replaceCharacters(in: removed, with: inserted)  // directly on storage: no undo entry
        textView.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
        textView.undoManager?.removeAllActions()
    }

    /// Applies a formatting command (bold, list, heading...) to the selection as an ordinary,
    /// undoable edit. Returns false if there was nothing to do.
    @discardableResult
    public func apply(_ command: FormatCommand) -> Bool {
        let tv = textView
        guard tv.isEditable,
              let edit = TextFormat.edit(for: command, in: tv.string, selection: tv.selectedRange())
        else { return false }
        guard tv.shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return false }
        tv.replaceCharacters(in: edit.range, with: edit.replacement)
        tv.setSelectedRange(edit.selection)
        tv.didChangeText()  // -> textDidChange -> onTextChange -> store
        return true
    }

    /// Called when the editor gains (true) or loses (false) keyboard focus.
    public var onFocusChange: ((Bool) -> Void)?

    /// The current editor settings (font, size, line width), shared by every editor.
    public static var settings: EditorSettings { Theme.settings }

    /// Changes font, size or line width and restyles the whole note in place.
    public func apply(settings: EditorSettings) {
        guard settings != Theme.settings || textView.font != Theme.font() else { return }
        Theme.settings = settings
        styleCache.removeAll()
        textView.font = Theme.font()
        textView.typingAttributes = Theme.baseAttributes()
        textView.setFrameSize(textView.frame.size)  // re-centre the column for the new width
        guard let storage = textView.textStorage, storage.length > 0 else { return }
        storage.beginEditing()
        storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
        storage.endEditing()
    }

    // MARK: Marker reveal

    /// Markdown markers show only around the selection, and only while the editor has focus.
    /// This is the paragraph (and the paragraph-local selection) last styled with markers showing;
    /// when the selection moves, that paragraph and the new one are restyled.
    private var revealed: (paragraph: NSRange, local: NSRange)?
    private var revealUpdatePending = false

    private var isFocused: Bool { textView.window?.firstResponder === textView }

    /// The selection relative to `paragraph` if it touches it (and the editor has focus).
    private func revealRange(for paragraph: NSRange, in ns: NSString) -> NSRange? {
        guard isFocused else { return nil }
        let sel = textView.selectedRange()
        // A paragraph owns its own line break, so a caret just after it belongs to the next line,
        // even at the very end of the text ("```\n" with the caret on the empty last line). Only a
        // paragraph with no line break (the last one) reaches its own end.
        let endsWithBreak = paragraph.length > 0 && [10, 13].contains(ns.character(at: paragraph.upperBound - 1))
        let end = endsWithBreak ? paragraph.upperBound - 1 : paragraph.upperBound
        guard sel.location <= end, sel.upperBound >= paragraph.location else { return nil }
        let lo = max(sel.location, paragraph.location), hi = min(sel.upperBound, end)
        return NSRange(location: lo - paragraph.location, length: max(0, hi - lo))
    }

    func scheduleRevealUpdate() {
        guard !revealUpdatePending else { return }
        revealUpdatePending = true
        // After the current edit or event: never restyle inside processEditing.
        DispatchQueue.main.async { [weak self] in self?.updateReveal() }
    }

    private func updateReveal() {
        revealUpdatePending = false
        guard let storage = textView.textStorage, !textView.hasMarkedText() else { return }
        let ns = storage.string as NSString
        let sel = textView.selectedRange()
        let caretParagraph = ns.paragraphRange(for: NSRange(location: min(sel.location, ns.length), length: min(sel.length, ns.length - min(sel.location, ns.length))))
        let next: (paragraph: NSRange, local: NSRange)? = revealRange(for: caretParagraph, in: ns).map { (caretParagraph, $0) }
        if let a = revealed, let b = next, NSEqualRanges(a.paragraph, b.paragraph), NSEqualRanges(a.local, b.local) { return }
        if revealed == nil && next == nil { return }

        var dirty: [NSRange] = []
        if let old = revealed?.paragraph, old.location < ns.length || ns.length == 0 {
            // The old range may be stale after edits; restyle whatever paragraph is there now.
            dirty.append(ns.paragraphRange(for: NSRange(location: min(old.location, ns.length), length: 0)))
        }
        if let new = next?.paragraph { dirty.append(new) }
        revealed = next
        guard !dirty.isEmpty else { return }
        storage.beginEditing()
        for r in dirty where r.upperBound <= storage.length {
            storage.edited(.editedAttributes, range: r, changeInLength: 0)
        }
        storage.endEditing()
    }

    public func textViewDidChangeSelection(_ notification: Notification) {
        scheduleRevealUpdate()
    }

    public func focus() {
        textView.window?.makeFirstResponder(textView)
    }

    public func textDidChange(_ notification: Notification) {
        guard !isLoading else { return }
        onTextChange?(textView.string)
    }

    // MARK: Fence tracking

    /// Incremental: only the edited paragraphs are rescanned; markers after them are shifted by the
    /// length delta. Later paragraphs only need restyling if the *parity* of markers in the edited
    /// region changed (a fence opened or closed).
    private func storageDidEdit(_ storage: NSTextStorage) {
        let t0 = Profile.now()
        defer { Profile.fenceNs += Profile.now() - t0; Profile.fenceCalls += 1 }

        let ns = storage.string as NSString
        let delta = storage.changeInLength
        let region = ns.paragraphRange(for: storage.editedRange)
        let oldEnd = region.upperBound - delta

        let lo = Self.lowerBound(fenceStarts, region.location)
        let hi = max(lo, Self.lowerBound(fenceStarts, oldEnd))
        let added = Self.fenceLineStarts(in: ns, region: region)
        let removedCount = hi - lo

        var updated = Array(fenceStarts[..<lo])
        updated.append(contentsOf: added)
        updated.append(contentsOf: fenceStarts[hi...].map { $0 + delta })
        fenceStarts = updated

        // The title line can move (text typed above it, the first line deleted). Only an edit in
        // the first few paragraphs can change it, so this is a short scan.
        let newTitle = Self.firstNonBlankLineStart(in: ns)
        let titleMoved = newTitle != titleStart
        titleStart = newTitle

        if (removedCount - added.count) % 2 != 0 || titleMoved {
            // Styling of later paragraphs flips (a fence opened/closed) or the title changed.
            // Done after the edit completes (see flushFenceInvalidation), never inside processEditing.
            fenceInvalidationPending = true
            DispatchQueue.main.async { [weak self] in self?.flushFenceInvalidation() }
        }
    }

    /// Debug check used by the bench: incremental state must equal a full rescan.
    public func fenceStateIsConsistent() -> Bool {
        let ns = textView.string as NSString
        return fenceStarts == Self.fenceLineStarts(in: ns, region: NSRange(location: 0, length: ns.length))
    }

    private static func lowerBound(_ a: [Int], _ value: Int) -> Int {
        var lo = 0, hi = a.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if a[mid] < value { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    func flushFenceInvalidation() {
        guard fenceInvalidationPending, let storage = textView.textStorage else { return }
        fenceInvalidationPending = false
        storage.beginEditing()
        storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
        storage.endEditing()
    }

    /// UTF-16 offsets of fence-marker lines whose line start lies in `region` (whole lines only).
    private static func fenceLineStarts(in ns: NSString, region: NSRange) -> [Int] {
        guard region.length > 0 else { return [] }
        let u = Array(ns.substring(with: region).utf16)
        var starts: [Int] = []
        var i = 0
        while i < u.count {
            var j = i
            while j < u.count, u[j] == 0x20 || u[j] == 0x09 { j += 1 }
            if j + 2 < u.count {
                let c = u[j]
                if (c == 0x60 || c == 0x7E), u[j + 1] == c, u[j + 2] == c { starts.append(region.location + i) }
            }
            while j < u.count, u[j] != 0x0A { j += 1 }
            i = j + 1
        }
        return starts
    }

    private func isInsideFence(at offset: Int) -> Bool {
        // Markers strictly before `offset`; odd means we are inside a fence.
        Self.lowerBound(fenceStarts, offset) % 2 == 1
    }

    // MARK: NSTextContentStorageDelegate

    private struct StyleKey: Hashable {
        let text: String
        let inFence: Bool
        let isTitle: Bool
        /// Paragraph-local selection while markers are revealed here (location, length), else nil.
        let reveal: [Int]?
    }
    /// TextKit re-requests every non-blank paragraph after an edit point (their offsets shifted),
    /// but their text is unchanged, so styled results are memoized by content.
    private var styleCache: [StyleKey: NSAttributedString] = [:]

    /// UTF-16 offset of the first non-blank line: the note's title, styled large whatever it says.
    private var titleStart: Int?

    /// Start of the first line that has anything but whitespace on it.
    private static func firstNonBlankLineStart(in ns: NSString) -> Int? {
        var lineStart = 0
        var i = 0
        let n = ns.length
        while i < n {
            let c = ns.character(at: i)
            if c == 0x0A { lineStart = i + 1 }
            else if c != 0x20 && c != 0x09 && c != 0x0D { return lineStart }
            i += 1
        }
        return nil
    }

    public func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard let storage = textContentStorage.textStorage else { return nil }
        if Profile.logging { Profile.requested.append(range) }
        let t0 = Profile.now()
        defer { Profile.styleNs += Profile.now() - t0; Profile.styleCalls += 1 }

        let text = (storage.string as NSString).substring(with: range)
        let reveal = revealRange(for: range, in: storage.string as NSString)
        let key = StyleKey(text: text, inFence: isInsideFence(at: range.location), isTitle: range.location == titleStart,
                           reveal: reveal.map { [$0.location, $0.length] })
        if let hit = styleCache[key] { return NSTextParagraph(attributedString: hit) }
        let styled = MarkdownStyler.style(paragraph: key.text, inFence: key.inFence, isTitle: key.isTitle, reveal: reveal)
        if styleCache.count > 4096 { styleCache.removeAll(keepingCapacity: true) }
        styleCache[key] = styled
        return NSTextParagraph(attributedString: styled)
    }

    // MARK: NSTextLayoutManagerDelegate

    public func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        DecorationLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }
}
