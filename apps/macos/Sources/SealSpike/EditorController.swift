import AppKit

/// Owns the scroll view + text view and wires TextKit 2 delegates.
///
/// Styling is display-only: the text storage stays plain markdown and NSTextContentStorage asks us
/// for a styled NSTextParagraph per paragraph, lazily and only for what is laid out.
final class EditorController: NSObject, NSTextContentStorageDelegate, NSTextLayoutManagerDelegate {
    let scrollView = NSScrollView()
    let textView: EditorTextView

    /// UTF-16 offsets of every fence-marker line. A paragraph is inside a fence when an odd number
    /// of markers precede it. Rebuilt after each edit (a cheap linear scan).
    private var fenceStarts: [Int] = []
    private var fenceInvalidationPending = false
    private var editObserver: NSObjectProtocol?

    override init() {
        textView = EditorTextView(usingTextLayoutManager: true)
        super.init()
        textView.controller = self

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
            ) { [weak self] _ in self?.storageDidChange() }
        }
    }

    func load(_ text: String) {
        textView.string = text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        storageDidChange()
    }

    // MARK: Fence tracking

    private func storageDidChange() {
        let updated = Self.fenceLineStarts(in: textView.string)
        guard updated != fenceStarts else { return }
        fenceStarts = updated
        // Styling of every later paragraph depends on fence parity, so mark the storage dirty.
        // Done after the edit completes (see flushFenceInvalidation), never inside processEditing.
        fenceInvalidationPending = true
        DispatchQueue.main.async { [weak self] in self?.flushFenceInvalidation() }
    }

    func flushFenceInvalidation() {
        guard fenceInvalidationPending, let storage = textView.textStorage else { return }
        fenceInvalidationPending = false
        storage.beginEditing()
        storage.edited(.editedAttributes, range: NSRange(location: 0, length: storage.length), changeInLength: 0)
        storage.endEditing()
    }

    private static func fenceLineStarts(in text: String) -> [Int] {
        let u = Array(text.utf16)
        var starts: [Int] = []
        var i = 0
        while i < u.count {
            var j = i
            while j < u.count, u[j] == 0x20 || u[j] == 0x09 { j += 1 }
            if j + 2 < u.count {
                let c = u[j]
                if (c == 0x60 || c == 0x7E), u[j + 1] == c, u[j + 2] == c { starts.append(i) }
            }
            while j < u.count, u[j] != 0x0A { j += 1 }
            i = j + 1
        }
        return starts
    }

    private func isInsideFence(at offset: Int) -> Bool {
        // Count markers strictly before `offset` (binary search).
        var lo = 0, hi = fenceStarts.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if fenceStarts[mid] < offset { lo = mid + 1 } else { hi = mid }
        }
        return lo % 2 == 1
    }

    // MARK: NSTextContentStorageDelegate

    func textContentStorage(_ textContentStorage: NSTextContentStorage, textParagraphWith range: NSRange) -> NSTextParagraph? {
        guard let storage = textContentStorage.textStorage else { return nil }
        let text = storage.attributedSubstring(from: range).string
        let styled = MarkdownStyler.style(paragraph: text, inFence: isInsideFence(at: range.location))
        return NSTextParagraph(attributedString: styled)
    }

    // MARK: NSTextLayoutManagerDelegate

    func textLayoutManager(
        _ textLayoutManager: NSTextLayoutManager,
        textLayoutFragmentFor location: NSTextLocation,
        in textElement: NSTextElement
    ) -> NSTextLayoutFragment {
        TagPillLayoutFragment(textElement: textElement, range: textElement.elementRange)
    }
}
