import Foundation
import ShuinStore

/// "Export All Notes": a zip holding a `Shuin Notes` folder of `.md` files.
enum NotesExport {
    static func write(_ notes: [ExportedNote], toZip destination: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("shuin-export-\(UUID().uuidString)")
        let folder = work.appendingPathComponent("Shuin Notes")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }
        for note in notes {
            try Data(note.body.utf8).write(to: folder.appendingPathComponent(note.fileName))
        }
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        // Foundation has no zip writer; without --norsrc/--noextattr ditto adds "._" files other systems show.
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = [
            "-c", "-k", "--norsrc", "--noextattr", "--noacl", "--keepParent", folder.path, destination.path,
        ]
        try ditto.run()
        ditto.waitUntilExit()
        guard ditto.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    }
}
