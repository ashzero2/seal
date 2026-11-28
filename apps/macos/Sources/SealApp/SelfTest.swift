import Foundation
import SealStore

/// `SealApp --demo --selftest`: drives AppModel through the main user flows (sidebar, search, new
/// note, edit, trash) against the demo database and exits non-zero on any failure. It exercises
/// selection and observation logic that a static snapshot cannot.
@MainActor
enum SelfTest {
    static var failures = 0
    static var total = 0

    static func expect(_ ok: Bool, _ message: @autoclosure () -> String) {
        total += 1
        if !ok { failures += 1; print("FAIL: \(message())") }
    }

    /// Observations deliver on the main queue; give them a few turns.
    static func settle() async { try? await Task.sleep(nanoseconds: 250_000_000) }

    static func step(_ name: String) { print("step: \(name)") }

    static func run(_ model: AppModel) async {
        setvbuf(stdout, nil, _IONBF, 0)  // keep stdout ordered with AppKit's stderr warnings
        step("initial state")
        await settle()
        let demoLive = DemoData.notes().filter { !$0.trashed }.count
        expect(model.notes.count == demoLive, "initial list has \(demoLive) live notes, got \(model.notes.count)")
        expect(model.selectedNoteID == model.notes.first?.id, "first note is selected on launch")
        expect(model.notes.first?.title == "Welcome to Seal", "pinned, most recently edited note is first")
        expect(model.counts.all == demoLive && model.counts.trash == 1, "sidebar counts: \(model.counts)")
        expect(model.tagTree.map(\.id).contains("work"), "tag tree has 'work'")

        step("select Trash")
        model.selectSidebar(.trash)
        await settle()
        expect(model.notes.map(\.title) == ["Old draft"], "trash lists the trashed note: \(model.notes.map(\.title))")
        expect(model.selectedNoteID == model.notes.first?.id, "selection follows the sidebar change")

        step("select tag work")
        model.selectSidebar(.tag("work"))
        await settle()
        expect(model.notes.count == 4, "work tag includes descendants: \(model.notes.map(\.title))")

        step("search")
        model.setSearch("conflict")
        await settle()
        expect(
            model.notes.map(\.title) == ["Sync conflict strategy"], "search inside a tag: \(model.notes.map(\.title))")
        model.setSearch("")

        // New note inside a tag starts tagged, becomes selected, and takes focus.
        step("new note in tag")
        model.newNote()
        await settle()
        guard let id = model.selectedNoteID else { expect(false, "new note is selected"); return finish() }
        expect(
            model.note(id)?.body == "\n#work",
            "new note in a tag starts tagged: \(String(describing: model.note(id)?.body))")
        expect(model.notes.contains { $0.id == id }, "new note appears in the tag list")
        // The mounted editor takes the request (and focus) on the next run-loop turn.
        expect(model.focusRequest == nil, "editor consumed the focus request for the new note")

        // Typing flows editor -> store -> list without losing selection.
        step("edit")
        model.edit(id, "# Self test\n#work/selftest")
        await settle()
        expect(model.selectedNoteID == id, "selection survives an edit")
        expect(model.notes.first { $0.id == id }?.title == "Self test", "list shows the new title")
        expect(
            model.tagTree.first { $0.id == "work" }?.children.map(\.id).contains("work/selftest") == true,
            "tag tree gets the new nested tag")

        // Trash it: selection moves on, and the note shows up in Trash.
        step("trash")
        model.trash(id)
        await settle()
        expect(!model.notes.contains { $0.id == id }, "trashed note leaves the list")
        expect(model.selectedNoteID != id && model.selectedNoteID != nil, "selection moves to another note")
        model.selectSidebar(.trash)
        await settle()
        expect(model.notes.contains { $0.id == id }, "trashed note is in Trash")
        model.restore(id)
        await settle()
        expect(!model.notes.contains { $0.id == id }, "restored note leaves Trash")

        // New note from Trash switches to Notes so it is visible.
        step("new note from Trash")
        model.selectSidebar(.trash)
        model.newNote()
        await settle()
        expect(model.sidebar == .all, "new note from Trash switches to Notes")
        expect(
            model.selectedNoteID != nil && model.notes.contains { $0.id == model.selectedNoteID },
            "new note selected and visible")

        await windowShell(model)
        relativeDates()
        noteStats()
        editorFormatting()
        markerHiding()
        markdownRendering()
        await editingBehaviour()
        await markerRevealLive()
        await editorChrome(model)
        await sidebarAndNavigation(model)
        editorAdoption()
        normalizedURLs()
        keychainRoundTrip()
        await syncFlows(model)
        finish()
    }

    static func finish() {
        print("\(total - failures)/\(total) app self-test checks passed")
        exit(failures == 0 ? 0 : 1)
    }
}
