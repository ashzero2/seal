import AppKit

enum Snapshot {
    static func write(window: NSWindow, to path: String) {
        guard let view = window.contentView else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        do { try png.write(to: URL(fileURLWithPath: path)); print("wrote \(path)") }
        catch { print("snapshot failed: \(error)") }
    }
}

/// Approximates keystroke-to-render cost: insert a character, restyle, lay out the viewport and
/// force a display pass. It measures CPU/layout work, not GPU presentation or input latency, so
/// treat it as a lower bound for the 8 ms budget in docs/PLAN.md.
enum Bench {
    @MainActor
    static func run(controller: EditorController, window: NSWindow) {
        let tv = controller.textView
        guard let tlm = tv.textLayoutManager else { print("TextKit 2 not active"); return }
        let ns = tv.string as NSString
        print("note: \(ns.length) UTF-16 units, \(tv.string.split(whereSeparator: \.isWhitespace).count) words")
        print("textLayoutManager: yes (TextKit 2), content storage delegate: \(tv.textContentStorage?.delegate != nil)")

        print("geometry: window \(window.contentView?.bounds.size ?? .zero), scroll content \(controller.scrollView.contentSize), "
              + "textView frame \(tv.frame.size), inset \(tv.textContainerInset), container \(tv.textContainer?.size ?? .zero)")

        func ms(_ block: () -> Void) -> Double {
            let t0 = DispatchTime.now().uptimeNanoseconds
            block()
            return Double(DispatchTime.now().uptimeNanoseconds - t0) / 1e6
        }
        func render() {
            tlm.textViewportLayoutController.layoutViewport()
            tv.displayIfNeeded()
        }

        let initial = ms { render() }
        print(String(format: "initial viewport layout + display: %.1f ms", initial))
        let fullLayout = ms { tlm.ensureLayout(for: tlm.documentRange) }
        print(String(format: "full-document layout (all paragraphs styled): %.1f ms", fullLayout))

        // Caret at the end of the "Typing target" line, which is on screen.
        let target = ns.range(of: SampleNote.typingTargetMarker)
        let para = ns.paragraphRange(for: NSRange(location: target.location, length: 0))
        var end = para.location + para.length
        while end > para.location, [10, 13].contains(ns.character(at: end - 1)) { end -= 1 }
        tv.setSelectedRange(NSRange(location: end, length: 0))

        // Scenario A: plain typing in a styled line.
        var samples: [Double] = []
        for i in 0..<300 {
            let letter = String(UnicodeScalar(UInt8(97 + i % 26)))
            samples.append(ms {
                tv.insertText(letter, replacementRange: tv.selectedRange())
                render()
            })
        }
        report("typing 300 chars (viewport restyle)", samples)

        // Scenario B: a keystroke that flips fence parity for the whole document.
        let fenceStart = ms {
            tv.setSelectedRange(NSRange(location: para.location, length: 0))
            tv.insertText("```", replacementRange: tv.selectedRange())
            RunLoop.current.run(mode: .default, before: Date())
            render()
        }
        print(String(format: "fence toggle (every later paragraph restyled): %.1f ms", fenceStart))

        // Scenario C: Return in a list.
        tv.string = "- [ ] a\n- b"
        tv.setSelectedRange(NSRange(location: 11, length: 0))
        tv.insertNewline(nil)
        print("list continuation: \(tv.string.debugDescription)")
    }

    private static func report(_ name: String, _ v: [Double]) {
        let s = v.sorted()
        func p(_ q: Double) -> Double { s[min(s.count - 1, Int(q * Double(s.count)))] }
        print(String(format: "%@: avg %.2f ms, p50 %.2f, p95 %.2f, p99 %.2f, max %.2f",
                     name, v.reduce(0, +) / Double(v.count), p(0.5), p(0.95), p(0.99), s.last!))
    }
}
