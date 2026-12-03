import AppKit
import ShuinCore
import ShuinEditor

// Keys go through NSWindow.sendEvent, so they take the real keyboard path (keyDown, interpretKeyEvents).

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

        let scenario = ProcessInfo.processInfo.environment["SHUIN_DRIVE"] ?? "all"
        if scenario == "all" || scenario == "checklist" { await checklist(model) }
        if scenario == "all" || scenario == "formatting" { await formatting(model) }
        if scenario == "all" || scenario == "caret" { await caret(model) }
        if scenario == "all" || scenario == "tagnote" { await tagNote(model) }
        if scenario == "all" || scenario == "blocks" { await blocks(model) }
        if scenario == "all" || scenario == "settings" { await settings() }
        if scenario == "all" || scenario == "wrap" { await wrappedItems(model) }
        if scenario == "all" || scenario == "tags" { await tagPills(model) }
        if scenario == "all" || scenario == "tagicons" { await tagIcons(model) }
        if scenario == "all" || scenario == "themes" { await themes(model) }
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
        e.textView.setSelectedRange(NSRange(location: 10, length: (e.textView.string as NSString).length - 10))
        await pause(0.3)
        await snap("checklist-7-selected", e)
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

    /// Regression: a new note in a tag, a title, then a checklist under the tag line.
    static func tagNote(_ model: AppModel) async {
        model.selectSidebar(.tag("work"))
        await pause(0.3)
        model.newNote()
        await pause(0.6)
        guard let e = model.activeEditor else { return }
        window.makeFirstResponder(e.textView)
        await snap("tag-0-placeholder", e)
        let id = model.selectedNoteID
        await type("# Desk Help\n#work/desk", e); await snap("tag-1-tagged", e)
        for _ in 0..<9 { await key("\u{7f}", code: 51, e) }
        await snap("tag-2-tag-deleted", e)
        await type("home/desk", e); await snap("tag-3-retagged", e)
        print("drive: retag kept the note open: \(model.selectedNoteID == id && model.activeEditor === e)")
        await type("\n- [ ] hehe", e); await snap("tag-4-checklist", e)
        await type("\n#hello/", e); await snap("tag-5-half-nested", e)
        await key(String(UnicodeScalar(NSUpArrowFunctionKey)!), code: 126, e)
        await snap("tag-6-half-nested-away", e)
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

    /// Long list items in a wide monospaced font: wrapped lines must line up under the item text.
    static func wrappedItems(_ model: AppModel) async {
        let saved = model.editorSettings
        defer { model.editorSettings = saved }
        model.editorSettings = EditorSettings(font: .monospaced, size: 17, lineWidth: 560)
        guard let e = await freshNote(model) else { return }
        await type("Wrapping\n", e)
        await type("- [ ] req - iteration - datasource - sdk - page data source usage - feedback - dev phase\n", e)
        await type("- a bullet long enough to wrap onto a second line in this column width\n", e)
        await type("\n1. a numbered item long enough to wrap onto a second line here too\n", e)
        await snap("wrap-mono", e)
    }

    /// Tag capsules at a line start and after text, single- and multi-word: the # to text gap must match.
    static func tagPills(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Tags\n#alpha\nx #beta\n#gamma delta#\nx #epsilon zeta#\n\n", e)
        await snap("tags", e)
    }

    /// The window in every theme and appearance, on a note with tags, a list and a link; then Settings.
    static func themes(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Theme check\n#work/meetings and #ideas\n- a bullet\n1. a number\n[a link](https://x.io)\n", e)
        window.makeFirstResponder(nil)
        let saved = (model.appearance, model.themeID)
        for theme in Themes.all {
            model.themeID = theme.id
            for appearance in [Appearance.light, .dark] {
                model.appearance = appearance
                await pause(0.5)
                shot += 1
                AppRuntime.captureWindow(
                    window, to: "\(dir)/\(String(format: "%02d", shot))-theme-\(theme.id)-\(appearance.rawValue).png")
            }
        }
        model.themeID = "paper"
        model.appearance = .light
        if let menu = NSApp.mainMenu?.items.first?.submenu,
            let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," })
        {
            menu.performActionForItem(at: index)
        }
        UserDefaults.standard.set("appearance", forKey: "settingsTab")
        await pause(0.8)
        if let w = NSApp.windows.first(where: { $0.isVisible && $0 !== window && $0.frame.width > 200 }) {
            shot += 1
            AppRuntime.captureWindow(w, to: "\(dir)/\(String(format: "%02d", shot))-theme-settings.png")
            w.close()
        }
        (model.appearance, model.themeID) = saved
    }

    /// Tag icons in the sidebar and the editor, the setting that hides the inline ones, and the Edit Tag sheet.
    static func tagIcons(_ model: AppModel) async {
        guard let e = await freshNote(model) else { return }
        await type("Trip\n#travel plans and #home/cooking\n#reading list# with #shuin\n\n", e)
        await snap("tagicons-inline", e)
        model.editorSettings.showsTagIcons = false
        await snap("tagicons-inline-off", e)
        model.editorSettings.showsTagIcons = true
        model.editTag("travel")
        await pause(0.8)
        guard let sheet = window.attachedSheet else { print("drive: no Edit Tag sheet"); return }
        shot += 1
        AppRuntime.captureWindow(sheet, to: "\(dir)/\(String(format: "%02d", shot))-tagicons-edit-sheet.png")
        model.editingTag = nil
    }

    /// Opens Settings the way Cmd-, does and photographs each tab in both appearances.
    static func settings() async {
        if let menu = NSApp.mainMenu?.items.first?.submenu,
            let index = menu.items.firstIndex(where: { $0.keyEquivalent == "," })
        {
            menu.performActionForItem(at: index)
        }
        let saved = AppRuntime.model.appearance
        for appearance in [Appearance.light, .dark] {
            AppRuntime.model.appearance = appearance
            await pause(0.5)
            for tab in ["appearance", "editor", "sync", "data"] {
                UserDefaults.standard.set(tab, forKey: "settingsTab")
                await pause(0.6)
                guard let w = NSApp.windows.first(where: { $0.isVisible && $0 !== window && $0.frame.width > 200 })
                else {
                    print("drive: no settings window")
                    return
                }
                shot += 1
                AppRuntime.captureWindow(
                    w, to: "\(dir)/\(String(format: "%02d", shot))-settings-\(appearance.rawValue)-\(tab).png")
            }
        }
        AppRuntime.model.appearance = saved
    }

    static func snap(_ name: String, _ e: EditorController) async {
        await pause(0.25)  // reveal updates and layout run on the next turns
        shot += 1
        let tv = e.textView
        let line =
            "[\(shot)] \(name): text=\(tv.string.debugDescription) sel=\(tv.selectedRange()) caretRect=\(caretRect(tv))"
        log.append(line)
        print(line)
        if let storage = tv.textContentStorage {
            var shown: [String] = []
            storage.enumerateTextElements(from: storage.documentRange.location) { element in
                if let p = element as? NSTextParagraph, p.attributedString.length > 0 {
                    let a = p.attributedString
                    let s = a.string as NSString
                    let visible = (0..<s.length).contains { i in
                        let c = s.character(at: i)
                        guard c == 0x60 || c == 0x2A || c == 0x3D else { return false }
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
        NSColor.shuinEditor.setFill()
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
