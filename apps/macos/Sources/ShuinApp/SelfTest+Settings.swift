import AppKit
import Foundation
import ShuinEditor

extension SelfTest {
    static func settingsAndData(_ model: AppModel) async {
        step("settings: font, appearance, trash retention, export")
        expect(EditorSettings().font == .sourceSans, "Source Sans is the default editor font")
        let saved = model.editorSettings
        model.editorSettings = EditorSettings()
        expect(
            model.activeEditor?.textView.font?.familyName == "Source Sans 3",
            "the bundled font loads: \(String(describing: model.activeEditor?.textView.font?.familyName))")
        model.editorSettings.checksSpelling = false
        expect(model.activeEditor?.textView.isContinuousSpellCheckingEnabled == false, "spelling toggle reaches the editor")
        model.editorSettings = saved

        let appearance = model.appearance
        model.appearance = .dark
        expect(NSApp.appearance?.name == .darkAqua, "Dark appearance applies to the app")
        model.appearance = appearance

        let old = (try? model.store.createNote(body: "Old trash"))!
        let recent = (try? model.store.createNote(body: "Recent trash"))!
        try? model.store.trash(id: old.id, now: Date().addingTimeInterval(-31 * 86_400))
        try? model.store.trash(id: recent.id, now: Date())
        let retention = model.trashRetention
        model.trashRetention = .never
        expect(model.note(old.id) != nil, "Never keeps old Trash")
        model.trashRetention = .thirtyDays
        expect(model.note(old.id) == nil, "30 days empties notes trashed over 30 days ago")
        expect(model.note(recent.id)?.trashed == true, "and keeps recent ones")
        model.trashRetention = retention
        try? model.store.deleteForever(id: recent.id)

        let zip = FileManager.default.temporaryDirectory.appendingPathComponent("shuin-export-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: zip) }
        let count = (try? model.exportNotes(to: zip)) ?? -1
        let live = (try? model.store.exportNotes().count) ?? -2
        expect(count == live && count > 0, "export writes every note outside Trash: \(count) of \(live)")
        let unzip = Process()
        let out = Pipe()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        unzip.arguments = ["-Z1", zip.path]
        unzip.standardOutput = out
        try? unzip.run()
        unzip.waitUntilExit()
        let entries = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .split(separator: "\n").filter { $0.hasSuffix(".md") }
        expect(
            entries.count == count && entries.allSatisfy { $0.hasPrefix("Shuin Notes/") },
            "the zip holds a Shuin Notes folder of .md files: \(entries.prefix(3))")
    }
}
