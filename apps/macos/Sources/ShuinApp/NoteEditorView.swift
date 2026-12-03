import AppKit
import ShuinEditor
import ShuinStore
import SwiftUI

/// The editor and the store can both change a note. `knownBody` is the body they last agreed on:
/// each keystroke compare-and-swaps against it (the store merges if it moved), and a stored body
/// that differs from it (a sync merged a remote edit) is adopted in place, keeping the caret.
struct NoteEditorView: NSViewRepresentable {
    @Environment(AppModel.self) private var model

    final class Coordinator {
        let controller = EditorController()
        var loadedID: String?
        var knownBody = ""
        weak var model: AppModel?
        var scrollObserver: NSObjectProtocol?
        var themeObserver: NSObjectProtocol?
        deinit {
            for observer in [scrollObserver, themeObserver].compactMap({ $0 }) {
                NotificationCenter.default.removeObserver(observer)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        // The text starts below the top row (the capsule lives there) and scrolls up under it.
        c.controller.textView.textContainerInset = NSSize(width: 0, height: Chrome.headerHeight + 12)
        c.controller.scrollView.automaticallyAdjustsContentInsets = false
        c.controller.textView.backgroundColor = .shuinEditor
        c.controller.apply(settings: model.editorSettings)
        c.controller.apply(theme: model.theme, accent: model.customAccent)
        c.themeObserver = NotificationCenter.default.addObserver(
            forName: .shuinThemeChanged, object: nil, queue: .main
        ) { [weak c] _ in
            MainActor.assumeIsolated { c?.controller.textView.backgroundColor = .shuinEditor }
        }
        let model = self.model
        c.controller.tagSymbol = { [weak model] path in
            MainActor.assumeIsolated { model?.tagIcon(for: path)?.symbol }
        }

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
                // Deleted under us (Trash emptied, or another device): stop typing into a tombstone.
                c.controller.textView.isEditable = false
                model.noteMissingWhileEditing(id)
            case .failed:
                break  // AppModel posted a notice; the text stays and the next keystroke retries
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
            if let id, let note = model.note(id), !note.deleted {
                c.knownBody = note.body
                c.controller.load(note.body, documentID: id)
                c.controller.textView.isEditable = true
            } else {
                c.knownBody = ""
                c.controller.load("")
                c.controller.textView.isEditable = false
            }
        } else if let id, !c.controller.textView.hasMarkedText(), let stored = model.note(id), !stored.deleted {
            // Read the store, not the list (a list delivery can be stale); never during IME composition.
            c.controller.textView.isEditable = true
            if stored.body != c.knownBody {
                c.knownBody = stored.body
                c.controller.adoptExternalText(stored.body)
            }
        }

        // Take focus only once the row exists: first responder mid-insert re-enters NSTableView's delegate.
        if let id, model.focusRequest == id, model.notes.contains(where: { $0.id == id }) {
            DispatchQueue.main.async { [weak model, weak controller = c.controller] in
                guard let model, model.focusRequest == id else { return }
                model.focusRequest = nil
                controller?.focus()
            }
        }
    }
}
