import AppKit
import ShuinCore

/// Styling is display-only: storage stays plain markdown, and TextKit asks for styled paragraphs lazily.
public final class EditorController: NSObject, NSTextContentStorageDelegate, NSTextLayoutManagerDelegate,
    NSTextViewDelegate
{
    public let scrollView = NSScrollView()
    public let textView: EditorTextView

    /// Called after every *user* edit with the full new text. Not called by `load`.
    public var onTextChange: ((String) -> Void)?
    private var isLoading = false

    /// UTF-16 offsets of fence-marker lines; a paragraph is inside a fence after an odd number of them.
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
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        applyColors()
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        // Auto-correction, completion, smart insert/delete and inline predictions would rewrite markdown
        // behind the styler's back (e.g. inside "- [ ]"); spelling stays underlined but is never changed.
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.isGrammarCheckingEnabled = false
        if #available(macOS 14.0, *) { textView.inlinePredictionType = .no }

        // Start at the text view's size: .width autoresizing applies a size delta, so zero would inflate it.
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
                    storage.editedMask.contains(.editedCharacters)
                else { return }
                self?.storageDidEdit(storage)
            }
        }
    }

    private struct DocumentState {
        var text: String
        var selection: NSRange
        var scrollY: CGFloat
    }
    private var documents: [String: DocumentState] = [:]
    private var undoManagers: [String: UndoManager] = [:]
    private var documentOrder: [String] = []
    private var currentDocument: String?
    private let anonymousUndo = UndoManager()

    public func load(_ text: String, documentID: String? = nil) {
        if let id = currentDocument {
            documents[id] = DocumentState(
                text: textView.string, selection: textView.selectedRange(),
                scrollY: scrollView.contentView.bounds.origin.y)
        }
        currentDocument = documentID
        if let id = documentID {
            documentOrder.removeAll { $0 == id }
            documentOrder.append(id)
            while documentOrder.count > 50 {
                let old = documentOrder.removeFirst()
                documents[old] = nil
                undoManagers[old] = nil
            }
        }

        isLoading = true
        defer { isLoading = false }
        textView.string = text
        textView.needsDisplay = true  // the empty-note placeholder; setting `string` skips didChangeText
        let saved = documentID.flatMap { documents[$0] }
        if let saved, saved.text == text {
            let len = (text as NSString).length
            textView.setSelectedRange(
                NSRange(
                    location: min(saved.selection.location, len),
                    length: min(saved.selection.length, len - min(saved.selection.location, len))))
            DispatchQueue.main.async { [weak self] in
                guard let self, self.currentDocument == documentID else { return }
                if let tlm = self.textView.textLayoutManager { tlm.ensureLayout(for: tlm.documentRange) }
                self.scrollView.contentView.scroll(to: NSPoint(x: 0, y: saved.scrollY))
                self.scrollView.reflectScrolledClipView(self.scrollView.contentView)
            }
        } else {
            textView.setSelectedRange(NSRange(location: 0, length: 0))
            textView.scrollToBeginningOfDocument(nil)
            // Recorded ranges refer to text that no longer exists.
            textView.undoManager?.removeAllActions()
        }
        fenceStarts = Self.fenceLineStarts(
            in: textView.string as NSString, region: NSRange(location: 0, length: (textView.string as NSString).length))
        codeBlocks = Self.codeBlocks(in: textView.string as NSString, candidates: fenceStarts)
        titleStart = Self.firstNonBlankLineStart(in: textView.string as NSString)
    }

    /// Replaces only the differing middle (no `onTextChange`), so caret and scroll stay put.
    /// Clears undo, since its recorded ranges no longer exist.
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
        while suffix < limit - prefix,
            old.character(at: old.length - 1 - suffix) == new.character(at: new.length - 1 - suffix)
        { suffix += 1 }
        if suffix > 0, isLow(old.character(at: old.length - suffix)) { suffix -= 1 }

        let removed = NSRange(location: prefix, length: old.length - prefix - suffix)
        let inserted = new.substring(with: NSRange(location: prefix, length: new.length - prefix - suffix))
        let insertedLength = (inserted as NSString).length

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
        textView.needsDisplay = true
        textView.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
        textView.undoManager?.removeAllActions()
    }

    /// Applies a command as an ordinary undoable edit; false if nothing changed.
    @discardableResult
    public func apply(_ command: FormatCommand) -> Bool {
        let tv = textView
        let sel = tv.selectedRange()
        let codeSafe: Bool = {
            if case .indent = command { return true }; if case .outdent = command { return true }; return false
        }()
        if !codeSafe, isCode(at: sel.location) || isCode(at: sel.upperBound) { return false }
        guard tv.isEditable,
            let edit = TextFormat.edit(for: command, in: tv.string, selection: sel)
        else { return false }
        guard tv.shouldChangeText(in: edit.range, replacementString: edit.replacement) else { return false }
        tv.replaceCharacters(in: edit.range, with: edit.replacement)
        tv.setSelectedRange(edit.selection)
        tv.didChangeText()  // -> textDidChange -> onTextChange -> store
        return true
    }

    public var onFocusChange: ((Bool) -> Void)?

    public static var settings: EditorSettings { Theme.settings }

    public func apply(settings: EditorSettings) {
        textView.isContinuousSpellCheckingEnabled = settings.checksSpelling
        textView.isAutomaticQuoteSubstitutionEnabled = settings.smartPunctuation
        textView.isAutomaticDashSubstitutionEnabled = settings.smartPunctuation
        guard settings != Theme.settings || textView.font != Theme.font() else { return }
        Theme.settings = settings
        styleCache.removeAll()
        textView.font = Theme.font()
        textView.typingAttributes = Theme.baseAttributes()
        textView.setFrameSize(textView.frame.size)
        restyleAll()
    }

    /// Colours for every editor in the process (ADR-008); `accent` overrides the theme's.
    public func apply(theme: ShuinTheme, accent: ThemeColor?) {
        Theme.palette = EditorPalette(theme: theme, accent: accent)
        styleCache.removeAll()
        applyColors()
        textView.typingAttributes = Theme.baseAttributes()
        restyleAll()
    }

    private func applyColors() {
        textView.textColor = Theme.text
        textView.insertionPointColor = Theme.accent
        textView.selectedTextAttributes = [.backgroundColor: Theme.palette.selection]
        textView.linkTextAttributes = [
            .foregroundColor: Theme.palette.link, .underlineStyle: NSUnderlineStyle.single.rawValue,
            .cursor: NSCursor.pointingHand,
        ]
    }

    /// The SF Symbol drawn in a tag's capsule instead of `#`, by tag path; nil keeps the `#`.
    public var tagSymbol: ((String) -> String?)? {
        didSet { restyleAll() }
    }

    /// Call when what `tagSymbol` returns has changed.
    public func tagSymbolsChanged() { restyleAll() }

    // Fragments are rebuilt only for edited paragraphs, so an attribute-only edit redraws everything.
    private func restyleAll() {
        guard let storage = textView.textStorage, storage.length > 0 else { return }
        storage.beginEditing()
        storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
        storage.endEditing()
    }

    // MARK: Marker reveal

    /// Markers show only around the selection while focused. The paragraph last styled with markers
    /// showing is restyled when the selection moves.
    private var revealed: (paragraph: NSRange, local: NSRange)?
    private var revealUpdatePending = false

    private var isFocused: Bool { textView.window?.firstResponder === textView }

    private func revealRange(for paragraph: NSRange, in ns: NSString) -> NSRange? {
        guard isFocused else { return nil }
        let sel = textView.selectedRange()
        // A caret just after a paragraph's line break belongs to the next line, even at the end of the text.
        // Only a last paragraph without a break reaches its own end.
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
        let caretParagraph = ns.paragraphRange(
            for: NSRange(
                location: min(sel.location, ns.length),
                length: min(sel.length, ns.length - min(sel.location, ns.length))))
        let next: (paragraph: NSRange, local: NSRange)? = revealRange(for: caretParagraph, in: ns).map {
            (caretParagraph, $0)
        }
        if let a = revealed, let b = next, NSEqualRanges(a.paragraph, b.paragraph), NSEqualRanges(a.local, b.local) {
            return
        }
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

    public func undoManager(for view: NSTextView) -> UndoManager? {
        guard let id = currentDocument else { return anonymousUndo }
        if let m = undoManagers[id] { return m }
        let m = UndoManager()
        undoManagers[id] = m
        return m
    }

    public func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        let url = (link as? URL) ?? (link as? String).flatMap(URL.init(string:))
        guard let url else { return false }
        if let onOpenLink { onOpenLink(url) } else { NSWorkspace.shared.open(url) }
        return true
    }

    public var onOpenLink: ((URL) -> Void)?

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

        var updated = Array(fenceStarts[..<lo])
        updated.append(contentsOf: added)
        updated.append(contentsOf: fenceStarts[hi...].map { $0 + delta })
        fenceStarts = updated

        let expected = codeBlocks.map { $0.shifted(after: region.location, by: delta) }
        codeBlocks = Self.codeBlocks(in: ns, candidates: fenceStarts)
        let blocksChanged = expected != codeBlocks

        if !isLoading {
            let before =
                region.location > 0 ? ns.lineRange(for: NSRange(location: region.location - 1, length: 0)) : region
            let after =
                region.upperBound < ns.length
                ? ns.lineRange(for: NSRange(location: region.upperBound, length: 0)) : region
            let near = NSUnionRange(before, NSUnionRange(region, after))
            if ns.substring(with: near).contains("|") { scheduleTableRestyle(around: region.location) }
            // A quote line's bottom spacing depends on whether the next line continues the quote.
            if before.location != region.location, Self.isQuoteLine(ns.substring(with: before)) {
                scheduleRestyle(before)
            }
        }

        // The title can move with edits above it; the scan stays short because the title is near the top.
        let newTitle = Self.firstNonBlankLineStart(in: ns)
        let titleMoved = newTitle != titleStart
        titleStart = newTitle

        if blocksChanged || titleMoved {
            // Done after the edit completes (see flushFenceInvalidation), never inside processEditing.
            fenceInvalidationPending = true
            DispatchQueue.main.async { [weak self] in self?.flushFenceInvalidation() }
        }
    }

    /// Bench check: incremental fence state must equal a full rescan.
    public func fenceStateIsConsistent() -> Bool {
        let ns = textView.string as NSString
        let starts = Self.fenceLineStarts(in: ns, region: NSRange(location: 0, length: ns.length))
        return fenceStarts == starts && codeBlocks == Self.codeBlocks(in: ns, candidates: starts)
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

    struct CodeBlock: Equatable {
        var open: Int
        var close: Int?  // nil: unclosed, runs to the end of the note

        func shifted(after location: Int, by delta: Int) -> CodeBlock {
            CodeBlock(
                open: open >= location ? open + delta : open,
                close: close.map { $0 >= location ? $0 + delta : $0 })
        }
    }
    private var codeBlocks: [CodeBlock] = []

    private static func codeBlocks(in ns: NSString, candidates: [Int]) -> [CodeBlock] {
        var out: [CodeBlock] = []
        var current: (start: Int, fence: Fence)?
        for start in candidates where start <= ns.length {
            let line = ns.substring(with: ns.lineRange(for: NSRange(location: start, length: 0)))
            if let c = current {
                if c.fence.isClosed(by: line) { out.append(CodeBlock(open: c.start, close: start)); current = nil }
            } else if let f = Fence.opening(line) {
                current = (start, f)
            }
        }
        if let c = current { out.append(CodeBlock(open: c.start, close: nil)) }
        return out
    }

    func fenceRole(atLineStart lineStart: Int) -> FenceLine {
        var lo = 0, hi = codeBlocks.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if codeBlocks[mid].open <= lineStart { lo = mid + 1 } else { hi = mid }
        }
        guard lo > 0 else { return .none }
        let block = codeBlocks[lo - 1]
        if block.open == lineStart { return .open }
        if let close = block.close {
            if close == lineStart { return .close }
            return lineStart < close ? .code : .none
        }
        return .code
    }

    public func isCode(at offset: Int) -> Bool {
        let ns = textView.string as NSString
        let start = ns.lineRange(for: NSRange(location: min(max(0, offset), ns.length), length: 0)).location
        return fenceRole(atLineStart: start) != .none
    }

    // MARK: Tables

    private static let delimiterRow = try! NSRegularExpression(
        pattern: #"^[ \t]*\|?[ \t]*:?-+:?[ \t]*(?:\|[ \t]*:?-+:?[ \t]*)*\|?[ \t]*$"#)

    static func tableCells(_ line: String) -> Int {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        var count = 0, escaped = false, sawContent = false
        for ch in t {
            if escaped { escaped = false; sawContent = true; continue }
            if ch == "\\" { escaped = true; continue }
            if ch == "|" { count += 1; continue }
            sawContent = true
        }
        guard sawContent || count > 0 else { return 0 }
        var cells = count + 1
        if t.hasPrefix("|") { cells -= 1 }
        if t.hasSuffix("|") && t.count > 1 { cells -= 1 }
        return max(cells, 1)
    }

    private static func isPipeLine(_ line: String) -> Bool {
        line.contains("|") && !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var tableWidth: CGFloat {
        let container = textView.textContainer
        let padding = container?.lineFragmentPadding ?? 0
        let width = (container?.size.width ?? textView.frame.width) - 2 * padding
        return max(240, width)
    }

    func tableContext(forLine range: NSRange, in ns: NSString) -> TableRowContext? {
        func line(at start: Int) -> String {
            ns.substring(with: ns.lineRange(for: NSRange(location: start, length: 0)))
        }
        guard Self.isPipeLine(ns.substring(with: range)) else { return nil }
        var starts: [Int] = [range.location]
        var cursor = range.location
        while cursor > 0, starts.count < 400 {
            let prev = ns.lineRange(for: NSRange(location: cursor - 1, length: 0))
            guard fenceRole(atLineStart: prev.location) == .none, Self.isPipeLine(ns.substring(with: prev)) else {
                break
            }
            starts.insert(prev.location, at: 0)
            cursor = prev.location
        }
        let index = starts.count - 1
        let first = starts[0]
        let firstLine = ns.lineRange(for: NSRange(location: first, length: 0))
        let second: String
        if index >= 1 {
            second = line(at: starts[1])
        } else if firstLine.upperBound < ns.length {
            second = line(at: firstLine.upperBound)
        } else {
            return nil  // a lone line with pipes at the end of the note
        }
        let trimmed = second.trimmingCharacters(in: .newlines)
        guard
            Self.delimiterRow.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length))
                != nil
        else { return nil }
        let columns = Self.tableCells(line(at: first))
        guard columns > 0, Self.tableCells(second) == columns else { return nil }
        let kind: TableRowContext.Kind = index == 0 ? .header : (index == 1 ? .delimiter : .body)
        let width = (tableWidth / CGFloat(columns)).rounded(.down)
        return TableRowContext(kind: kind, columns: columns, columnWidth: max(60, width))
    }

    private func scheduleTableRestyle(around location: Int) {
        let ns = textView.string as NSString
        guard ns.length > 0 else { return }
        var lo = ns.lineRange(for: NSRange(location: min(location, ns.length), length: 0))
        var hi = lo
        while lo.location > 0 {
            let prev = ns.lineRange(for: NSRange(location: lo.location - 1, length: 0))
            guard Self.isPipeLine(ns.substring(with: prev)) else { break }
            lo = prev
        }
        while hi.upperBound < ns.length {
            let next = ns.lineRange(for: NSRange(location: hi.upperBound, length: 0))
            guard Self.isPipeLine(ns.substring(with: next)) else { break }
            hi = next
        }
        scheduleRestyle(NSRange(location: lo.location, length: hi.upperBound - lo.location))
    }

    static func isQuoteLine(_ line: String) -> Bool {
        line.drop(while: { $0 == " " || $0 == "\t" }).first == ">"
    }

    /// A blank line above already spaces a heading, so it drops its own top spacing (no double gap).
    static func previousLineIsBlank(before range: NSRange, in ns: NSString) -> Bool {
        guard range.location > 0 else { return false }
        let prev = ns.substring(with: ns.lineRange(for: NSRange(location: range.location - 1, length: 0)))
        return prev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func nextLineIsQuote(after range: NSRange, in ns: NSString) -> Bool {
        guard range.upperBound < ns.length else { return false }
        return isQuoteLine(ns.substring(with: ns.lineRange(for: NSRange(location: range.upperBound, length: 0))))
    }

    private func scheduleRestyle(_ range: NSRange) {
        DispatchQueue.main.async { [weak self] in
            guard let storage = self?.textView.textStorage, range.upperBound <= storage.length else { return }
            storage.beginEditing()
            storage.edited(.editedAttributes, range: range, changeInLength: 0)
            storage.endEditing()
        }
    }

    // MARK: NSTextContentStorageDelegate

    private struct StyleKey: Hashable {
        let text: String
        let fence: FenceLine
        let isTitle: Bool
        /// Paragraph-local selection while markers are revealed here (location, length), else nil.
        let reveal: [Int]?
        let table: TableRowContext?
        let endsQuote: Bool
        let followsBlank: Bool
    }
    /// TextKit re-requests unchanged paragraphs after an edit, so styled results are memoized by content.
    private var styleCache: [StyleKey: NSAttributedString] = [:]

    /// UTF-16 offset of the first non-blank line: the note's title, styled large whatever it says.
    private var titleStart: Int?

    private static func firstNonBlankLineStart(in ns: NSString) -> Int? {
        var lineStart = 0
        var i = 0
        let n = ns.length
        while i < n {
            let c = ns.character(at: i)
            if c == 0x0A { lineStart = i + 1 } else if c != 0x20 && c != 0x09 && c != 0x0D { return lineStart }
            i += 1
        }
        return nil
    }

    public func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange)
        -> NSTextParagraph?
    {
        guard let storage = textContentStorage.textStorage else { return nil }
        if Profile.logging { Profile.requested.append(range) }
        let t0 = Profile.now()
        defer { Profile.styleNs += Profile.now() - t0; Profile.styleCalls += 1 }

        let text = (storage.string as NSString).substring(with: range)
        let reveal = revealRange(for: range, in: storage.string as NSString)
        let fence = fenceRole(atLineStart: range.location)
        let table = fence == .none ? tableContext(forLine: range, in: storage.string as NSString) : nil
        let endsQuote = !Self.nextLineIsQuote(after: range, in: storage.string as NSString)
        let followsBlank = Self.previousLineIsBlank(before: range, in: storage.string as NSString)
        let key = StyleKey(
            text: text, fence: fence, isTitle: range.location == titleStart,
            reveal: reveal.map { [$0.location, $0.length] }, table: table, endsQuote: endsQuote,
            followsBlank: followsBlank)
        if let hit = styleCache[key] { return NSTextParagraph(attributedString: hit) }
        let styled = MarkdownStyler.style(
            paragraph: key.text, fence: key.fence, isTitle: key.isTitle, reveal: reveal, table: table,
            endsQuote: endsQuote, followsBlank: followsBlank)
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
        let fragment = DecorationLayoutFragment(textElement: textElement, range: textElement.elementRange)
        if Theme.settings.showsTagIcons { fragment.tagSymbol = tagSymbol }
        return fragment
    }
}
