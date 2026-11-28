import AppKit
import SealEditor

// `SealApp --demo --drive <dir>`: drives the real window like a person would. Key events go through
// NSWindow.sendEvent, so they take the same path as the keyboard (keyDown, interpretKeyEvents,
// list continuation, marker reveal). After each step it writes a picture of the editor column and
// a line with the text and selection, for reviewing the editor without screen access.

@MainActor
enum Drive {
    static var dir = ""
    static var shot = 0
    static var window: NSWindow!
    static var log: [String] = []

    static func run(_ model: AppModel, window: NSWindow, dir: String) async {
        self.dir = dir
        self.window = window
        setvbuf(stdout, nil, _IONBF, 0)
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        await pause(0.8)

        let scenario = ProcessInfo.processInfo.environment["SEAL_DRIVE"] ?? "all"
        if scenario == "all" || scenario == "checklist" { await checklist(model) }
        if scenario == "all" || scenario == "formatting" { await formatting(model) }
        if scenario == "all" || scenario == "caret" { await caret(model) }
        if scenario == "all" || scenario == "tagnote" { await tagNote(model) }
        if scenario == "all" || scenario == "blocks" { await blocks(model) }
        try? log.joined(separator: "\n").write(toFile: dir + "/log.txt", atomically: true, encoding: .utf8)
        print("drive done: \(shot) shots in \(dir)")
        exit(0)
    }

    // MARK: Scenarios

    static func freshNote(_ model: AppModel) async -> EditorController? {
        model.selectSidebar(.all)
        await pause(0.3)
        model.newNote()
        await pause(0.5)
        guard let editor = model.activeEditor else { print("no editor"); return nil }
        // newNote in Notes starts empty; make sure we type into the editor.
        window.makeFirstResponder(editor.textView)
        return editor
    }

    static func checklist(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Groceries\n", e)
        await type("- [ ]", e); await snap("checklist-1-box-typed", e)
        await type(" ", e); await snap("checklist-2-space", e)
        await type("milk", e); await snap("checklist-3-milk", e)
        await type("\n", e); await snap("checklist-4-return", e)
        await type("eggs\n\n", e); await snap("checklist-5-end-list", e)
        await type("- one\n", e)
        await key("\t", code: 48, e)
        await type("nested\n", e); await snap("checklist-6-bullets", e)
    }

    static func formatting(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Project plan\n", e)
        await type("Some **bold** and *italic* and ==marked== with a [link](https://x.io) and `code`.\n", e)
        await type("\n## Section heading\n", e)
        await type("Body under the heading.\n", e)
        await type("> A quote that goes on\n> and a second quoted line\n", e)
        await type("\n1. first\n", e)
        await type("second\n\n", e)
        await type("```", e); await snap("fence-a-open-typed", e)
        await type("\n", e); await snap("fence-b-after-open-return", e)
        await type("let x = 1\n", e); await snap("fence-c-code", e)
        await type("```", e); await snap("fence-d-close-typed", e)
        await type("\n", e); await snap("fence-e-after-close-return", e)
        await type("#work/plan #getting started# done", e)
        await snap("format-1-typed", e)
        window.makeFirstResponder(nil)
        await pause(0.3)
        await snap("format-2-unfocused", e)
    }

    /// The user's report: new note inside a tag, "# Title", then a checklist under the tag line.
    static func tagNote(_ model: AppModel) async {
        model.selectSidebar(.tag("work"))
        await pause(0.3)
        model.newNote()
        await pause(0.6)
        guard let e = model.activeEditor else { return }
        window.makeFirstResponder(e.textView)
        await snap("tag-0-new", e)
        await type("# Desk Help", e); await snap("tag-1-title", e)
        await key(String(UnicodeScalar(NSDownArrowFunctionKey)!), code: 125, e)
        await key(String(UnicodeScalar(NSEndFunctionKey)!), code: 119, e)
        await snap("tag-2-on-tag-line", e)
        await type("\n- [ ] hehe", e); await snap("tag-3-checklist", e)
        await type("\nsecond", e); await snap("tag-4-second", e)
    }

    static func blocks(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Blocks\n", e)
        await type(
            "| Name | Role | Notes |\n|---|---|---|\n| Ana | Design | Leads the *UI* |\n| Bo | Code | `swift` |\n\n", e)
        await type("---\n", e)
        await type("> outer quote\n", e)
        await type(">> inner quote\n\n", e)
        await type("***both*** and **bold *nested*** and \\*literal\\* and snake_case\n", e)
        await type("[Swift](https://en.wikipedia.org/wiki/Swift_(language)) <https://x.io> https://y.io/path\n", e)
        await type("![a cat](https://x.io/cat.png)\n", e)
        await type("- one\n", e)
        await key("\t", code: 48, e); await type("two\n", e)
        await key("\t", code: 48, e); await type("three\n", e)
        await key("\t", code: 48, e); await type("four\n", e)
        await key("\t", code: 48, e); await type("five", e)
        window.makeFirstResponder(nil)
        await snap("blocks", e)
    }

    static func caret(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Caret\nplain **bold** tail", e)
        for i in 0..<9 {
            await key(String(UnicodeScalar(NSLeftArrowFunctionKey)!), code: 123, e)
            if i == 4 || i == 8 { await snap("caret-left-\(i + 1)", e) }
        }
        await key(String(UnicodeScalar(NSUpArrowFunctionKey)!), code: 126, e)
        await snap("caret-up-title", e)
    }

    // MARK: Input

    static func type(_ text: String, _ e: EditorController) async {
        for ch in text {
            switch ch {
            case "\n": await key("\r", code: 36, e)
            case "\t": await key("\t", code: 48, e)
            default: await key(String(ch), code: 0, e)
            }
        }
    }

    static func key(_ chars: String, code: UInt16, mods: NSEvent.ModifierFlags = [], _ e: EditorController) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard
                let ev = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: mods, timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: window.windowNumber, context: nil, characters: chars,
                    charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code)
            else { continue }
            window.sendEvent(ev)
        }
        await pause(0.03)
    }

    static func pause(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1e9)) }

    // MARK: Output

    static func snap(_ name: String, _ e: EditorController) async {
        await pause(0.25)  // reveal updates and layout run on the next turns
        shot += 1
        let tv = e.textView
        let line =
            "[\(shot)] \(name): text=\(tv.string.debugDescription) sel=\(tv.selectedRange()) caretRect=\(caretRect(tv))"
        log.append(line)
        print(line)
        // Which lines currently show a marker character (first character drawn, not hidden).
        if let storage = tv.textContentStorage {
            var shown: [String] = []
            storage.enumerateTextElements(from: storage.documentRange.location) { element in
                if let p = element as? NSTextParagraph, p.attributedString.length > 0 {
                    let a = p.attributedString
                    let s = a.string as NSString
                    let visible = (0..<s.length).contains { i in
                        let c = s.character(at: i)
                        guard c == 0x60 || c == 0x2A || c == 0x3D else { return false }  // ` * =
                        return (a.attribute(.foregroundColor, at: i, effectiveRange: nil) as? NSColor) != .clear
                    }
                    if visible { shown.append(a.string.trimmingCharacters(in: .newlines)) }
                }
                return true
            }
            if !shown.isEmpty { print("    visible markers on: \(shown)") }
        }
        guard let view = e.scrollView.superview?.superview ?? e.scrollView.superview else { return }
        let path = "\(dir)/\(String(format: "%02d", shot))-\(name).png"
        AppRuntime.captureWindow(window, to: path)
        if !FileManager.default.fileExists(atPath: path) { write(view, to: path) }
    }

    /// Where the insertion point is drawn, in text-view coordinates (to spot a caret inside a box).
    static func caretRect(_ tv: NSTextView) -> String {
        let r = tv.firstRect(forCharacterRange: tv.selectedRange(), actualRange: nil)
        guard let w = tv.window else { return "?" }
        let inView = tv.convert(w.convertFromScreen(r), from: nil)
        return String(format: "x=%.1f y=%.1f", inView.minX, inView.minY)
    }

    static func write(_ view: NSView, to path: String) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSColor.sealEditor.setFill()
        view.bounds.fill()
        rep.draw(in: view.bounds)
        image.unlockFocus()
        if let tiff = image.tiffRepresentation, let bmp = NSBitmapImageRep(data: tiff),
            let png = bmp.representation(using: .png, properties: [:])
        {
            try? png.write(to: URL(fileURLWithPath: path))
        }
    }
}
