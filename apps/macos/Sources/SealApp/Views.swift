import SealStore
import SwiftUI

// MARK: Editor

/// The editor column. The window and its three columns are built in AppKit (MainWindow.swift).
struct EditorPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // The editor stays mounted (it keeps its text system alive); the placeholder covers it.
        NoteEditorView()
            .overlay { EditorChrome() }
            .overlay {
                if model.selectedNoteID == nil {
                    ContentUnavailableView("No Note Selected", systemImage: "note.text",
                                           description: Text("Pick a note, or press ⌘N to write a new one."))
                        .background(.background)
                }
            }
            .sheet(isPresented: Binding(
                get: { model.sync.showingSignIn },
                set: { if !$0 { model.sync.cancelSignIn() } })
            ) {
                SignInSheet().environment(model)
            }
    }
}
