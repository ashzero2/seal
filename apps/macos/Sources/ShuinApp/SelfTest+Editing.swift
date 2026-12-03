import AppKit
import Foundation
import ShuinEditor

extension SelfTest {
    static func editingBehaviour() async {
        step("editing: lists, quotes, code, clicks, accessibility, per-note state")
        let c = EditorController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 500), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = c.scrollView
        c.scrollView.frame = window.contentView!.bounds
        let tv = c.textView
        expect(
            tv.selectedTextAttributes[.foregroundColor] == nil,
            "selection preserves hidden markdown marker colors")

        func turn() async { try? await Task.sleep(nanoseconds: 80_000_000) }
        func key(_ chars: String, _ code: UInt16) {
            for type in [NSEvent.EventType.keyDown, .keyUp] {
                if let e = NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                    context: nil, characters: chars, charactersIgnoringModifiers: chars, isARepeat: false, keyCode: code
                ) {
                    window.sendEvent(e)
                }
            }
        }
        func returnKey() { key("\r", 36) }
        func backspace() { key("\u{7f}", 51) }
        func tab() { key("\t", 48) }
        func setUp(_ text: String, caret: Int, length: Int = 0) async {
            c.load(text)
            window.makeFirstResponder(tv)
            tv.setSelectedRange(NSRange(location: caret, length: length))
            await turn()
        }

        await setUp("- one two", caret: 6, length: 3)
        returnKey()
        expect(
            tv.string == "- one \n- ",
            "Return over selected list text continues the list: \(tv.string.debugDescription)")

        let list = "- [ ] one\n- [x] two\n- [ ] three"
        await setUp(list, caret: 0, length: (list as NSString).length)
        tv.insertText(list, replacementRange: tv.selectedRange())
        expect(tv.string == list, "replacing a selected checklist preserves its lines")

        await setUp("- item", caret: 2); backspace()
        expect(tv.string == "item", "Backspace at a bullet's text removes the marker: \(tv.string.debugDescription)")
        await setUp("1. item", caret: 3); backspace()
        expect(
            tv.string == "item", "Backspace at a numbered item's text removes the marker: \(tv.string.debugDescription)"
        )
        await setUp("- [ ] task", caret: 6); backspace()
        expect(tv.string == "task", "Backspace at a task's text removes the box too: \(tv.string.debugDescription)")
        await setUp("> quoted", caret: 2); backspace()
        expect(tv.string == "quoted", "Backspace at a quote's text removes the marker: \(tv.string.debugDescription)")

        await setUp("- a\n  - ", caret: 8); returnKey()
        expect(
            tv.string == "- a\n- ", "Return on an empty nested item steps out one level: \(tv.string.debugDescription)")
        await setUp("- a\n- ", caret: 6); returnKey()
        expect(tv.string == "- a\n", "Return on an empty top-level item ends the list: \(tv.string.debugDescription)")

        await setUp("1. a\n2. b\n  1. sub\n3. c", caret: 4); returnKey()
        expect(
            tv.string == "1. a\n2. \n3. b\n  1. sub\n4. c",
            "inserting an item renumbers the rest: \(tv.string.debugDescription)")
        tv.undoManager?.undo()
        expect(
            tv.string == "1. a\n2. b\n  1. sub\n3. c",
            "one undo reverts the insert and the renumbering: \(tv.string.debugDescription)")

        await setUp("> q", caret: 3); returnKey()
        expect(tv.string == "> q\n> ", "Return in a quote continues it: \(tv.string.debugDescription)")
        returnKey()
        expect(tv.string == "> q\n", "Return on an empty quote line ends it: \(tv.string.debugDescription)")

        await setUp("```\n  - x\n```", caret: 9); returnKey()
        expect(
            tv.string == "```\n  - x\n  \n```",
            "Return in code keeps indentation, no list: \(tv.string.debugDescription)")
        tab()
        expect(tv.string == "```\n  - x\n  \t\n```", "Tab in code inserts a tab: \(tv.string.debugDescription)")
        tv.setSelectedRange(NSRange(location: 6, length: 3))
        expect(!c.apply(.bold) && tv.string.contains("- x\n"), "formatting commands leave code alone")

        await setUp("~~~\n```\n- [ ] x\n~~~\n- [ ] y", caret: 0)
        expect(
            c.isCode(at: 10) && !c.isCode(at: (tv.string as NSString).length - 1),
            "a ``` line inside a ~~~ block is code")

        await setUp("- [ ] task\nnext", caret: 13)
        window.makeKeyAndOrderFront(nil)
        tv.layoutSubtreeIfNeeded()
        await turn()
        func click(at p: NSPoint) async {
            let inWindow = tv.convert(p, to: nil)
            if let up = NSEvent.mouseEvent(
                with: .leftMouseUp, location: inWindow, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0),
                let down = NSEvent.mouseEvent(
                    with: .leftMouseDown, location: inWindow, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            {
                NSApp.postEvent(up, atStart: false)  // NSTextView's mouseDown tracks until it sees the up
                tv.mouseDown(with: down)  // direct: a background test window would spend the click on activation
            }
            await turn()
        }
        let elements = tv.accessibilityChildren()?.compactMap { $0 as? NSAccessibilityElement } ?? []
        let box = elements.first { $0.accessibilityRole() == .checkBox }
        expect(
            box != nil && box?.accessibilityLabel() == "task" && (box?.accessibilityValue() as? Int) == 0,
            "checkboxes are in the accessibility tree with label and state")
        if let box, let screenFrame = Optional(box.accessibilityFrame()) {
            let inWindow = window.convertFromScreen(screenFrame)
            let inView = tv.convert(inWindow, from: nil)
            await click(at: NSPoint(x: inView.midX, y: inView.midY))
            expect(tv.string.hasPrefix("- [x] task"), "clicking the box toggles it: \(tv.string.debugDescription)")
            await click(at: NSPoint(x: inView.maxX + 30, y: inView.midY))
            expect(
                tv.string.hasPrefix("- [x] task") && tv.selectedRange().location > 6,
                "clicking the text beside it places the caret")
            await click(at: NSPoint(x: inView.maxX + 500, y: inView.midY))
            expect(tv.string.hasPrefix("- [x] task"), "clicking the empty end of the line does not toggle")
            _ = box.accessibilityPerformPress()
            expect(tv.string.hasPrefix("- [ ] task"), "VoiceOver press toggles the box")
        }

        var opened: URL?
        c.onOpenLink = { opened = $0 }
        await setUp("go [docs](https://x.io/a_(b)) now", caret: 0)
        window.makeFirstResponder(nil)
        tv.layoutSubtreeIfNeeded()
        await turn()
        let labelRect = tv.firstRect(forCharacterRange: NSRange(location: 4, length: 4), actualRange: nil)
        let labelInView = tv.convert(window.convertFromScreen(labelRect), from: nil)
        await click(at: NSPoint(x: labelInView.midX, y: labelInView.midY))
        expect(
            opened?.absoluteString == "https://x.io/a_(b)",
            "clicking a link opens its URL: \(String(describing: opened))")

        c.load("first note", documentID: "A")
        window.makeFirstResponder(tv)
        tv.setSelectedRange(NSRange(location: 5, length: 0))
        tv.insertText("!", replacementRange: tv.selectedRange())
        c.load("second", documentID: "B")
        expect(tv.undoManager?.canUndo == false, "another note has its own (empty) undo history")
        c.load("first! note", documentID: "A")
        expect(tv.selectedRange().location == 6, "returning to a note restores its caret: \(tv.selectedRange())")
        expect(tv.undoManager?.canUndo == true, "returning to a note keeps its undo history")
        tv.undoManager?.undo()
        expect(tv.string == "first note", "undo still works after switching back: \(tv.string.debugDescription)")
        c.load("changed elsewhere", documentID: "B")
        expect(
            tv.selectedRange().location == 0 && tv.undoManager?.canUndo == false,
            "a note changed elsewhere starts fresh")
        window.close()
    }
}
