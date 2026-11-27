import AppKit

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

        // Same initial size as the text view: the .width autoresizing mask applies the scroll view's
        // size *delta*, so a zero-size scroll view would add the full window width to the text view.
        scrollView.frame = textView.frame
        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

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

        if (removedCount - added.count) % 2 != 0 {
            // Styling of every later paragraph flips. Done after the edit completes (see
            // flushFenceInvalidation), never inside processEditing.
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
    }
    /// TextKit re-requests every non-blank paragraph after an edit point (their offsets shifted),
    /// but their text is unchanged, so styled results are memoized by content.
    private var styleCache: [StyleKey: NSAttributedString] = [:]

    public func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard let storage = textContentStorage.textStorage else { return nil }
        if Profile.logging { Profile.requested.append(range) }
        let t0 = Profile.now()
        defer { Profile.styleNs += Profile.now() - t0; Profile.styleCalls += 1 }

        let text = (storage.string as NSString).substring(with: range)
        let key = StyleKey(text: text, inFence: isInsideFence(at: range.location))
        if let hit = styleCache[key] { return NSTextParagraph(attributedString: hit) }
        let styled = MarkdownStyler.style(paragraph: key.text, inFence: key.inFence)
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
        TagPillLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }
}
