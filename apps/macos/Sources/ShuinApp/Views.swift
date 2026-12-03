import ShuinStore
import SwiftUI

struct EditorPane: View {
    @Environment(\.shuinColors) private var palette
    @Environment(AppModel.self) private var model

    var body: some View {
        // The editor stays mounted (it keeps its text system alive); the placeholder covers it.
        NoteEditorView()
            .overlay { EditorChrome() }
            .overlay {
                if model.selectedNoteID == nil {
                    ZStack {
                        palette.editor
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
                Themed { SignInSheet() }.environment(model)
            }
    }
}
