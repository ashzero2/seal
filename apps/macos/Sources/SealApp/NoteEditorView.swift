import AppKit
import SealEditor
import SwiftUI

/// Hosts the TextKit 2 editor. The editor only reloads its text when the *selected note changes*;
/// edits flow one way (editor -> store -> list), so list refreshes never disturb the caret.
struct NoteEditorView: NSViewRepresentable {
    @Environment(AppModel.self) private var model

    final class Coordinator {
        let controller = EditorController()
        var loadedID: String?
        weak var model: AppModel?
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let coordinator = context.coordinator
        coordinator.controller.onTextChange = { [weak coordinator] text in
            guard let coordinator, let id = coordinator.loadedID else { return }
            coordinator.model?.edit(id, text)
        }
        return coordinator.controller.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let c = context.coordinator
        c.model = model
        let id = model.selectedNoteID

        if c.loadedID != id || id == nil && c.controller.textView.isEditable {
            c.loadedID = id
            if let id, let note = model.note(id) {
                c.controller.load(note.body)
                c.controller.textView.isEditable = true
            } else {
                c.controller.load("")
                c.controller.textView.isEditable = false
            }
        }

        // Focus a just-created note, but only once its row exists in the list: taking first
        // responder while the table is still inserting the row re-enters NSTableView's delegate.
        // Reading `model.notes` makes this run again when the list delivers.
        if let id, model.focusRequest == id, model.notes.contains(where: { $0.id == id }) {
            DispatchQueue.main.async { [weak model, weak controller = c.controller] in
                guard let model, model.focusRequest == id else { return }
                model.focusRequest = nil
                controller?.focus()
            }
        }
    }
}
