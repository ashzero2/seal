import AppKit
import SealEditor
import SwiftUI

/// Settings › Editor: typeface, text size and line width. Changes apply to the open note at once.
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    /// Installed families, minus the hidden system ones (".SF NS" and friends).
    private static let families: [String] = NSFontManager.shared.availableFontFamilies
        .filter { !$0.hasPrefix(".") }
        .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }

    private func binding<T>(_ keyPath: WritableKeyPath<EditorSettings, T>) -> Binding<T> {
        Binding(
            get: { model.editorSettings[keyPath: keyPath] },
            set: { model.editorSettings[keyPath: keyPath] = $0 })
    }

    var body: some View {
        Form {
            Picker("Font", selection: binding(\.font)) {
                Text("System (SF Pro)").tag(EditorFont.system)
                Text("New York").tag(EditorFont.serif)
                Text("SF Mono").tag(EditorFont.monospaced)
                Divider()
                ForEach(Self.families, id: \.self) { name in
                    Text(name).tag(EditorFont.family(name))
                }
            }

            LabeledContent("Text size") {
                HStack(spacing: Space.s) {
                    Slider(value: binding(\.size), in: 12...28, step: 1)
                    Text("\(Int(model.editorSettings.size)) pt")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }

            LabeledContent("Line width") {
                HStack(spacing: Space.s) {
                    Slider(value: binding(\.lineWidth), in: 480...1200, step: 20) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Narrow").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("Wide").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            HStack {
                Spacer()
                Button("Restore Defaults") { model.editorSettings = EditorSettings() }
                    .disabled(model.editorSettings == EditorSettings())
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
    }
}
