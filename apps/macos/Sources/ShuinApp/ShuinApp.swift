import AppKit
import ShuinEditor
import ShuinStore
import SwiftUI

private func argument(after flag: String) -> String? {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

@MainActor
private func makeModel() -> AppModel {
    do {
        if CommandLine.arguments.contains("--demo") {
            let store = try NoteStore.inMemory()
            try store.insert(DemoData.notes())
            // Demo mode never touches the Keychain, and its tag icon choices start empty each run.
            let defaults = UserDefaults(suiteName: "app.shuin.demo") ?? .standard
            defaults.removePersistentDomain(forName: "app.shuin.demo")
            return AppModel(store: store, credentials: MemoryCredentialStore(), defaults: defaults)
        }
        let path: String
        if let custom = argument(after: "--db") {
            path = custom
        } else {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            try SealMigration.moveLibrary(in: support)
            let dir = support.appendingPathComponent("Shuin", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            path = dir.appendingPathComponent("shuin.db").path
        }
        let credentials = KeychainCredentialStore()
        SealMigration.carryOver(
            oldDefaults: UserDefaults.standard.persistentDomain(forName: SealMigration.legacyBundleID),
            into: .standard,
            oldCredentials: KeychainCredentialStore(service: SealMigration.legacyBundleID), into: credentials)
        return AppModel(store: try NoteStore.open(at: path), credentials: credentials)
    } catch {
        fatalError("Could not open the notes database: \(error)")
    }
}

/// Process-wide state shared by the SwiftUI `App` (menus) and the AppKit window (`AppDelegate`).
@MainActor
enum AppRuntime {
    // A plain `let`, not `@State`: SwiftUI's @State is a macro whose plugin ships only with full
    // Xcode, and AppModel is a reference type that lives for the whole process anyway.
    static let model = makeModel()

    /// Sheets such as sign-in present over the main window, so Settings brings it forward first.
    static func showMainWindow() {
        NSApp.windows.first { $0.contentViewController is ColumnsController }?.makeKeyAndOrderFront(nil)
    }

    /// Headless modes need the window on screen, so they start here.
    static func didShowWindow(_ window: NSWindow) {
        if CommandLine.arguments.contains("--selftest") {
            Task { @MainActor in await SelfTest.run(model) }
        }
        if let dir = argument(after: "--drive") {
            Task { @MainActor in await Drive.run(model, window: window, dir: dir) }
        }
        if let path = argument(after: "--snapshot") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                captureWindow(window, to: path)
                exit(0)
            }
        }
    }

    /// screencapture includes materials and the window buttons; drawing the view is the fallback.
    static func captureWindow(_ window: NSWindow, to path: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l\(window.windowNumber)", path]
        if (try? task.run()) != nil {
            task.waitUntilExit()
            if task.terminationStatus == 0, FileManager.default.fileExists(atPath: path) {
                print("wrote \(path)")
                return
            }
        }
        Snapshot.write(window: window, to: path)
    }
}

@main
struct ShuinApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    private var model: AppModel { AppRuntime.model }

    init() {
        // `swift run` launches an unbundled executable; make it a regular, activatable app.
        NSApplication.shared.setActivationPolicy(.regular)
        AppRuntime.model.sync.start()
    }

    var body: some Scene {
        // The main window is AppKit (see MainWindow.swift); this scene only carries the menus.
        Settings {
            Themed { SettingsView() }.environment(model)
        }
        // As the app's only SwiftUI scene, Settings would otherwise open at every launch.
        .defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(before: .sidebar) {
                Button(model.sidebarCollapsed ? "Show Sidebar" : "Hide Sidebar") {
                    delegate.main?.columns.toggleSidebar(nil)
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                Button(model.isFocusMode ? "Exit Focus Mode" : "Focus Mode") {
                    delegate.main?.columns.toggleFocusMode()
                }
                .keyboardShortcut("\\", modifiers: .command)
                Button(model.showsFormatBar ? "Hide Format Bar" : "Show Format Bar") { model.showsFormatBar.toggle() }
                    .keyboardShortcut("b", modifiers: [.command, .control])
            }
            CommandGroup(replacing: .newItem) {
                Button("New Note") { model.newNote() }
                    .keyboardShortcut("n")
            }
            CommandGroup(after: .textFormatting) {
                Divider()
                Button("Bold") { model.format(.bold) }.keyboardShortcut("b")
                Button("Italic") { model.format(.italic) }.keyboardShortcut("i")
                Button("Strikethrough") { model.format(.strikethrough) }.keyboardShortcut(
                    "x", modifiers: [.command, .shift])
                Button("Highlight") { model.format(.highlight) }.keyboardShortcut("h", modifiers: [.command, .shift])
                Button("Code") { model.format(.code) }.keyboardShortcut("e", modifiers: [.command, .shift])
                Button("Link") { model.format(.link) }.keyboardShortcut("k")
                Divider()
                Button("Title") { model.format(.heading(1)) }.keyboardShortcut("1", modifiers: [.command, .option])
                Button("Heading") { model.format(.heading(2)) }.keyboardShortcut("2", modifiers: [.command, .option])
                Button("Subheading") { model.format(.heading(3)) }.keyboardShortcut(
                    "3", modifiers: [.command, .option])
                Button("Body") { model.format(.heading(0)) }.keyboardShortcut("0", modifiers: [.command, .option])
                Divider()
                Button("Bulleted List") { model.format(.bulletList) }.keyboardShortcut(
                    "8", modifiers: [.command, .shift])
                Button("Numbered List") { model.format(.numberedList) }.keyboardShortcut(
                    "7", modifiers: [.command, .shift])
                Button("Checklist") { model.format(.todoList) }.keyboardShortcut("9", modifiers: [.command, .shift])
                Button("Quote") { model.format(.quote) }.keyboardShortcut("'", modifiers: [.command, .shift])
                Button("Indent") { model.format(.indent) }.keyboardShortcut("]")
                Button("Outdent") { model.format(.outdent) }.keyboardShortcut("[")
            }
            CommandMenu("Note") {
                Button("Search Notes") { model.isSearching ? model.closeSearch() : model.openSearch() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
                Button("Sync Now") { model.sync.syncNow() }
                    .keyboardShortcut("r")
                Divider()
                Button("Pin or Unpin") {
                    if let id = model.selectedNoteID { model.togglePin(id) }
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Move to Trash") {
                    if let id = model.selectedNoteID { model.trash(id) }
                }
                .keyboardShortcut(.delete, modifiers: [.command, .shift])
            }
        }
    }
}
