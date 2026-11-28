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
                    // No card, no big headline: an empty page with one faint line, as in Bear.
                    ZStack {
                        Color.editorBackground
                        Text("No note selected  ·  ⌘N for a new one")
                            .font(.system(size: 13))
                            .foregroundStyle(.tertiary)
                    }
                    .overlay(alignment: .top) {
                        Color.clear.frame(height: Chrome.headerHeight).background(WindowDragArea())
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .sheet(
                isPresented: Binding(
                    get: { model.sync.showingSignIn },
                    set: { if !$0 { model.sync.cancelSignIn() } })
            ) {
                SignInSheet().environment(model)
            }
    }
}
