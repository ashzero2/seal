import AppKit
import SealEditor

// SealSpike: Phase 1 editor spike (TextKit 2).
//
//   swift run SealSpike                       open the editor on a generated ~5k-word note
//   swift run SealSpike --file note.md        open an existing markdown file
//   swift run SealSpike --snapshot out.png    render the window to a PNG and exit (add --dark or --light)
//   swift run SealSpike --bench               time keystrokes on the 5k-word note and exit

struct Options {
    var file: String?
    var snapshot: String?
    var bench = false
    var appearance: NSAppearance.Name?

    init(_ args: [String]) {
        var it = args.dropFirst().makeIterator()
        while let a = it.next() {
            switch a {
            case "--file": file = it.next()
            case "--snapshot": snapshot = it.next()
            case "--bench": bench = true
            case "--dark": appearance = .darkAqua
            case "--light": appearance = .aqua
            default: break
            }
        }
    }

    var headless: Bool { bench || snapshot != nil }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let options: Options
    var window: NSWindow?
    var controller: EditorController?

    init(options: Options) { self.options = options }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = Self.makeMenu()

        let text: String
        if let file = options.file {
            text = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        } else {
            text = SampleNote.make()
        }

        let controller = EditorController()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Seal Spike"
        window.titlebarAppearsTransparent = true
        window.contentView = controller.scrollView
        if let name = options.appearance { window.appearance = NSAppearance(named: name) }
        window.center()
        window.makeKeyAndOrderFront(nil)
        controller.load(text)
        window.makeFirstResponder(controller.textView)
        self.window = window
        self.controller = controller

        NSApp.activate(ignoringOtherApps: true)

        if options.bench {
            DispatchQueue.main.async {
                Bench.run(controller: controller, window: window)
                // Queued after anything `run` deferred (FIFO), so deferred fence invalidation has run.
                DispatchQueue.main.async {
                    Bench.deferred?(); exit(0)
                }
            }
        } else if let path = options.snapshot {
            // Let the first layout/display pass happen, then capture.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                Snapshot.write(window: window, to: path)
                exit(0)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private static func makeMenu() -> NSMenu {
        let main = NSMenu()
        func add(_ title: String, _ items: [NSMenuItem]) {
            let item = NSMenuItem(); main.addItem(item)
            let menu = NSMenu(title: title); item.submenu = menu
            items.forEach(menu.addItem)
        }
        func item(_ title: String, _ action: Selector?, _ key: String, _ mods: NSEvent.ModifierFlags = .command)
            -> NSMenuItem
        {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            return i
        }
        add("Seal Spike", [item("Quit Seal Spike", #selector(NSApplication.terminate(_:)), "q")])
        add(
            "Edit",
            [
                item("Undo", Selector(("undo:")), "z"),
                item("Redo", Selector(("redo:")), "z", [.command, .shift]),
                .separator(),
                item("Cut", #selector(NSText.cut(_:)), "x"),
                item("Copy", #selector(NSText.copy(_:)), "c"),
                item("Paste", #selector(NSText.paste(_:)), "v"),
                item("Select All", #selector(NSText.selectAll(_:)), "a"),
                .separator(),
                {
                    let i = item("Find…", #selector(NSResponder.performTextFinderAction(_:)), "f")
                    i.tag = NSTextFinder.Action.showFindInterface.rawValue
                    return i
                }(),
            ])
        return main
    }
}

let options = Options(CommandLine.arguments)
let app = NSApplication.shared
let delegate = AppDelegate(options: options)
app.delegate = delegate
app.setActivationPolicy(options.headless ? .accessory : .regular)
app.run()
