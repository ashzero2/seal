import AppKit
import SealEditor
import SealStore
import SwiftUI

/// Hosts the TextKit 2 editor.
///
/// The editor and the store can both change a note: the user types, and a sync may merge a remote
/// edit. To keep either from overwriting the other, the coordinator tracks `knownBody`, the body
/// the editor last agreed on with the store:
///  - on every keystroke the store compares against `knownBody` (compare-and-swap) and merges if it
///    moved underneath us;
///  - whenever the stored body differs from `knownBody` (a sync changed it), the editor adopts it
///    in place, keeping the caret.
struct NoteEditorView: NSViewRepresentable {
    @Environment(AppModel.self) private var model

    final class Coordinator {
        let controller = EditorController()
        var loadedID: String?
        var knownBody = ""
        weak var model: AppModel?
        var scrollObserver: NSObjectProtocol?
        deinit { if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) } }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        // The text starts below the top row (the capsule lives there) and scrolls up under it.
        c.controller.textView.textContainerInset = NSSize(width: 0, height: Chrome.headerHeight + 12)
        c.controller.textView.backgroundColor = .sealEditor
        c.controller.apply(settings: model.editorSettings)

        // Once the title line has scrolled up under the top row, the top row shows the title.
        let clip = c.controller.scrollView.contentView
        clip.postsBoundsChangedNotifications = true
        c.scrollObserver = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main
        ) { [weak c, weak clip] _ in
            MainActor.assumeIsolated {
                guard let model = c?.model, let clip else { return }
                // Text starts 12pt below the row; the title line is about 2.5x the body size tall.
                let away = clip.bounds.origin.y > 12 + model.editorSettings.size * 2.5
                if model.titleScrolledAway != away { model.titleScrolledAway = away }
            }
        }
        // Deferred: focus changes can arrive in the middle of a SwiftUI update.
        c.controller.onFocusChange = { [weak c] focused in
            DispatchQueue.main.async { c?.model?.setEditorFocused(focused) }
        }
        c.controller.onTextChange = { [weak c] text in
            guard let c, let id = c.loadedID, let model = c.model else { return }
            switch model.commitEdit(id, base: c.knownBody, text: text) {
            case .saved:
                c.knownBody = text
            case .merged(let body), .conflicted(let body, _):
                c.knownBody = body
                c.controller.adoptExternalText(body)
            case .missing:
                break
            }
        }
        return c.controller.scrollView
    }

    func updateNSView(_ view: NSScrollView, context: Context) {
        let c = context.coordinator
        c.model = model
        model.activeEditor = c.controller
        let id = model.selectedNoteID
        _ = model.notes  // subscribe: the list re-delivers whenever a sync changes a note

        if c.loadedID != id || id == nil && c.controller.textView.isEditable {
            c.loadedID = id
            if let id, let note = model.note(id) {
                c.knownBody = note.body
                c.controller.load(note.body, documentID: id)
                c.controller.textView.isEditable = true
            } else {
                c.knownBody = ""
                c.controller.load("")
                c.controller.textView.isEditable = false
            }
        } else if let id, !c.controller.textView.hasMarkedText(),
            let stored = model.note(id), !stored.deleted, stored.body != c.knownBody
        {
            // The store changed this note outside the editor (a sync merged a remote edit).
            // Reading the store, not the list, avoids adopting a stale delivery. Skipped during
            // IME composition so we never disturb text being entered.
            c.knownBody = stored.body
            c.controller.adoptExternalText(stored.body)
        }

        // Focus a just-created note, but only once its row exists in the list: taking first
        // responder while the table is still inserting the row re-enters NSTableView's delegate.
        if let id, model.focusRequest == id, model.notes.contains(where: { $0.id == id }) {
            DispatchQueue.main.async { [weak model, weak controller = c.controller] in
                guard let model, model.focusRequest == id else { return }
                model.focusRequest = nil
                controller?.focus()
            }
        }
    }
}
