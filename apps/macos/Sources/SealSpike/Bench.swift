import AppKit

/// Lightweight accumulating timers for the bench. Costs two clock reads per call site.
enum Profile {
    static var styleNs: UInt64 = 0, styleCalls = 0
    static var fenceNs: UInt64 = 0, fenceCalls = 0
    static var pillNs: UInt64 = 0, pillCalls = 0

    static var logging = false
    static var requested: [NSRange] = []

    @inline(__always) static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func reset() { styleNs = 0; styleCalls = 0; fenceNs = 0; fenceCalls = 0; pillNs = 0; pillCalls = 0 }
}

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
        setvbuf(stdout, nil, _IONBF, 0)  // keep stdout ordered with TextKit's stderr log lines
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
        if ProcessInfo.processInfo.environment["SEAL_BENCH_NOFULL"] == nil {
            let fullLayout = ms { tlm.ensureLayout(for: tlm.documentRange) }
            print(String(format: "full-document layout (all paragraphs styled): %.1f ms", fullLayout))
        } else {
            print("skipping full-document layout (SEAL_BENCH_NOFULL)")
        }

        // Caret at the end of the "Typing target" line, which is on screen.
        let target = ns.range(of: SampleNote.typingTargetMarker)
        let para = ns.paragraphRange(for: NSRange(location: target.location, length: 0))
        var end = para.location + para.length
        while end > para.location, [10, 13].contains(ns.character(at: end - 1)) { end -= 1 }
        tv.setSelectedRange(NSRange(location: end, length: 0))

        // Scenario A: plain typing in a styled line.
        // Which paragraphs does TextKit ask us to restyle for ONE keystroke?
        do {
            Profile.requested = []; Profile.logging = true
            let caret = tv.selectedRange().location
            tv.insertText("z", replacementRange: tv.selectedRange())
            let afterInsert = Profile.requested.count
            tlm.textViewportLayoutController.layoutViewport()
            Profile.logging = false
            let locs = Profile.requested.map(\.location)
            let paragraphs = (tv.string as NSString).components(separatedBy: "\n").count
            print("one keystroke at offset \(caret): \(Profile.requested.count) paragraph requests "
                  + "(\(afterInsert) during insertText, \(Profile.requested.count - afterInsert) during layoutViewport); "
                  + "locations \(locs.min() ?? -1)...\(locs.max() ?? -1); document has \(paragraphs) paragraphs; "
                  + "distinct \(Set(locs).count)")
            let vp = tlm.textViewportLayoutController.viewportRange
            if let vp, let cm = tlm.textContentManager {
                let a = cm.offset(from: tlm.documentRange.location, to: vp.location)
                let b = cm.offset(from: tlm.documentRange.location, to: vp.endLocation)
                print("viewport range: \(a)..<\(b)")
            }
            tv.deleteBackward(nil)
        }

        var samples: [Double] = [], insertT: [Double] = [], layoutT: [Double] = [], displayT: [Double] = []
        Profile.reset()
        let runs = 300
        for i in 0..<runs {
            let letter = String(UnicodeScalar(UInt8(97 + i % 26)))
            var total = 0.0
            let a = ms { tv.insertText(letter, replacementRange: tv.selectedRange()) }
            let b = ms { tlm.textViewportLayoutController.layoutViewport() }
            let c = ms { tv.displayIfNeeded() }
            total = a + b + c
            insertT.append(a); layoutT.append(b); displayT.append(c); samples.append(total)
        }
        report("typing 300 chars, total", samples)
        report("  insertText (storage edit + didChangeText)", insertT)
        report("  layoutViewport", layoutT)
        report("  displayIfNeeded", displayT)
        func perKey(_ ns: UInt64) -> String { String(format: "%.3f ms", Double(ns) / 1e6 / Double(runs)) }
        print("per keystroke, inside the phases above:")
        print("  MarkdownStyler + delegate: \(perKey(Profile.styleNs)) over \(Double(Profile.styleCalls) / Double(runs)) paragraph(s)")
        print("  fence scan:                \(perKey(Profile.fenceNs)) (\(Profile.fenceCalls / runs)x)")
        print("  fragment draw incl. glyphs: \(perKey(Profile.pillNs)) over \(Double(Profile.pillCalls) / Double(runs)) fragment(s)")

        // Isolate the pure styling cost on the typing-target paragraph, outside the text system.
        let line = ns.substring(with: para)
        let reps = 2000
        let t0 = Profile.now()
        for _ in 0..<reps { _ = MarkdownStyler.style(paragraph: line, inFence: false) }
        print(String(format: "MarkdownStyler.style alone on the target line: %.3f ms/call", Double(Profile.now() - t0) / 1e6 / Double(reps)))

        // Scenario A2: does cost depend on where in the note you type? (Scrolls the caret into view.)
        for (label, location) in [("top of note", 5), ("middle of note", ns.length / 2), ("end of note", (tv.string as NSString).length)] {
            tv.setSelectedRange(NSRange(location: location, length: 0))
            tv.scrollRangeToVisible(tv.selectedRange())
            tlm.textViewportLayoutController.layoutViewport()
            Profile.reset()
            var t: [Double] = []
            for i in 0..<100 {
                let letter = String(UnicodeScalar(UInt8(97 + i % 26)))
                t.append(ms {
                    tv.insertText(letter, replacementRange: tv.selectedRange())
                    render()
                })
            }
            report("typing at \(label)", t)
            print(String(format: "    paragraph requests/keystroke: %.0f, styling %.2f ms/keystroke", Double(Profile.styleCalls) / 100, Double(Profile.styleNs) / 1e6 / 100))
        }

        // Scenario B: a keystroke that flips fence parity for the whole document.
        let fenceStart = ms {
            tv.setSelectedRange(NSRange(location: para.location, length: 0))
            tv.insertText("```", replacementRange: tv.selectedRange())
            RunLoop.current.run(mode: .default, before: Date())
            render()
        }
        print(String(format: "fence toggle (every later paragraph restyled): %.1f ms", fenceStart))

        print("fence state consistent after typing + fence toggle: \(controller.fenceStateIsConsistent())")


        // Scenario B2: incremental fence tracking vs a full rescan across awkward edits.
        var ok = true
        func step(_ name: String, _ edit: () -> Void) {
            print("  step: \(name)")
            edit()
            let c = controller.fenceStateIsConsistent()
            ok = ok && c
            if !c { print("  fence state INCONSISTENT after: \(name)") }
        }
        let len = { (tv.string as NSString).length }
        step("insert multi-line fenced block mid-doc") {
            tv.setSelectedRange(NSRange(location: len() / 2, length: 0))
            tv.insertText("\n```\ncode\n~~~\nmore\n```\n", replacementRange: tv.selectedRange())
        }
        step("delete a range spanning several lines") {
            tv.setSelectedRange(NSRange(location: len() / 3, length: 900))
            tv.deleteBackward(nil)
        }
        step("replace selection that contains a fence marker") {
            let r = (tv.string as NSString).range(of: "```")
            tv.insertText("x", replacementRange: NSRange(location: r.location, length: 3))
        }
        step("type at very start") { tv.insertText("```\n", replacementRange: NSRange(location: 0, length: 0)) }
        step("type at very end") { tv.insertText("\n```", replacementRange: NSRange(location: len(), length: 0)) }
        step("delete everything") { tv.insertText("", replacementRange: NSRange(location: 0, length: len())) }
        print("fence tracking across awkward edits: \(ok ? "consistent" : "INCONSISTENT")")

        // Scenario C: Return in a list.
        tv.string = "- [ ] a\n- b"
        tv.setSelectedRange(NSRange(location: 11, length: 0))
        tv.insertNewline(nil)
        print("list continuation: \(tv.string.debugDescription)")

        // Scenario D: opening a fence must restyle later paragraphs via the *deferred* invalidation.
        // This bench runs inside a main-queue block, so the flush can only run in a later turn:
        // `deferred` is executed by main.swift after this function returns.
        controller.load(SampleNote.make())
        render()
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.insertText("```\n", replacementRange: tv.selectedRange())  // "## Lists" now sits inside a fence
        deferred = {
            guard let tcs = tv.textContentStorage else { return }
            let r = (tv.string as NSString).range(of: "## Lists")
            guard let start = tcs.location(tcs.documentRange.location, offsetBy: r.location),
                  let end = tcs.location(start, offsetBy: 1),
                  let range = NSTextRange(location: start, end: end),
                  let element = tcs.textElements(for: range).first as? NSTextParagraph,
                  let font = element.attributedString.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            else { print("fence restyle check: could not inspect element"); return }
            let mono = font.fontDescriptor.symbolicTraits.contains(.monoSpace)
            print("fence restyle check: heading inside newly opened fence is monospaced: \(mono) (expect true)")
        }
    }

    /// Run by main.swift in a later queue turn, after any deferred work scheduled by `run`.
    nonisolated(unsafe) static var deferred: (() -> Void)?

    private static func report(_ name: String, _ v: [Double]) {
        let s = v.sorted()
        func p(_ q: Double) -> Double { s[min(s.count - 1, Int(q * Double(s.count)))] }
        print(String(format: "%@: avg %.2f ms, p50 %.2f, p95 %.2f, p99 %.2f, max %.2f",
                     name, v.reduce(0, +) / Double(v.count), p(0.5), p(0.95), p(0.99), s.last!))
    }
}
