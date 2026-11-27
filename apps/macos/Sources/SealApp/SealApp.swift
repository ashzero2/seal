import AppKit
import SealEditor
import SealStore
import SwiftUI

// SealApp: the macOS app shell.
//
//   swift run -c release SealApp                      your notes (~/Library/Application Support/Seal/seal.db)
//   swift run -c release SealApp --demo               in-memory demo notes, nothing is saved
//   swift run -c release SealApp --db path/to.db      use a specific database file
//   swift run -c release SealApp --demo --snapshot out.png   render the window to a PNG and exit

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
            // Demo mode never touches the Keychain.
            return AppModel(store: store, credentials: MemoryCredentialStore())
        }
        let path: String
        if let custom = argument(after: "--db") {
            path = custom
        } else {
            let support = try FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let dir = support.appendingPathComponent("Seal", isDirectory: true)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            path = dir.appendingPathComponent("seal.db").path
        }
        return AppModel(store: try NoteStore.open(at: path), credentials: KeychainCredentialStore())
    } catch {
        fatalError("Could not open the notes database: \(error)")
    }
}

@main
struct SealApp: App {
    // A plain `let`, not `@State`: SwiftUI's @State is a macro whose plugin ships only with full
    // Xcode, and AppModel is a reference type that lives for the whole process anyway.
    private let model = makeModel()

    init() {
        // `swift run` launches an unbundled executable; make it a regular, activatable app.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
        model.sync.start()  // resumes a saved session and starts the sync schedule

        if CommandLine.arguments.contains("--selftest") {
            let model = self.model
            Task { @MainActor in await SelfTest.run(model) }
        }

        if let path = argument(after: "--snapshot") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) {
                    Snapshot.write(window: window, to: path)
                }
                exit(0)
            }
        }
    }

    var body: some Scene {
        WindowGroup("Seal") {
            RootView()
                .environment(model)
                .frame(minWidth: 900, minHeight: 540)
        }
        .defaultSize(width: 1180, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") { model.newNote() }
                    .keyboardShortcut("n")
            }
            CommandMenu("Note") {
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
