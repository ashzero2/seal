import AppKit
import SealEditor
import SwiftUI

/// Seal → Settings (Cmd-,). Changes apply as they are made, per the macOS convention.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("settingsTab") private var tab = SettingsTab.appearance

    var body: some View {
        TabView(selection: $tab) {
            AppearanceSettings()
                .tabItem { Label("Appearance", systemImage: "circle.lefthalf.filled") }
                .tag(SettingsTab.appearance)
            EditorSettingsPane()
                .tabItem { Label("Editor", systemImage: "textformat") }
                .tag(SettingsTab.editor)
            SyncSettings()
                .tabItem { Label("Sync", systemImage: "arrow.triangle.2.circlepath") }
                .tag(SettingsTab.sync)
            DataSettings()
                .tabItem { Label("Data", systemImage: "externaldrive") }
                .tag(SettingsTab.data)
        }
        .frame(width: 500)
        .fixedSize(horizontal: false, vertical: true)
    }
}

enum SettingsTab: String {
    case appearance, editor, sync, data
}

private struct FooterNote: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AppearanceSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Picker("Appearance", selection: $model.appearance) {
                ForEach(Appearance.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.radioGroup)
        }
        .formStyle(.grouped)
    }
}

private struct EditorSettingsPane: View {
    @Environment(AppModel.self) private var model

    /// Hidden system families start with a dot (".SF NS"); skip them.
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
            Section {
                Picker("Font", selection: binding(\.font)) {
                    Text("Source Sans").tag(EditorFont.sourceSans)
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
                Picker("Line spacing", selection: binding(\.lineSpacing)) {
                    ForEach(LineSpacing.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                LabeledContent("Line width") {
                    Slider(value: binding(\.lineWidth), in: 480...1200) {
                        EmptyView()
                    } minimumValueLabel: {
                        Text("Narrow").font(.caption).foregroundStyle(.secondary)
                    } maximumValueLabel: {
                        Text("Wide").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Toggle("Check spelling while typing", isOn: binding(\.checksSpelling))
                Toggle("Smart quotes and dashes", isOn: binding(\.smartPunctuation))
            } footer: {
                HStack {
                    Spacer()
                    Button("Restore Defaults") { model.editorSettings = EditorSettings() }
                        .disabled(model.editorSettings == EditorSettings())
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct SyncSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sync = model.sync
        @Bindable var bindable = sync
        Form {
            if let account = sync.credentials {
                Section {
                    LabeledContent("Server", value: account.server.host ?? account.server.absoluteString)
                    LabeledContent("Account", value: account.username)
                    LabeledContent("Status", value: sync.statusText)
                }
                Section {
                    Toggle("Pause sync on this Mac", isOn: $bindable.isPaused)
                } footer: {
                    FooterNote("While paused, your edits stay on this Mac and sync once you resume.")
                }
                Section {
                    HStack {
                        Button("Sign Out") { Task { await sync.signOut() } }
                        Spacer()
                        Button("Sync Now") { sync.syncNow() }
                            .disabled(sync.isPaused || sync.phase == .syncing)
                    }
                }
            } else {
                Section {
                    Text("Seal syncs with a server you run. Sign in to keep this Mac and your other devices in step.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Spacer()
                        Button("Sign In…") {
                            AppRuntime.showMainWindow()
                            sync.presentSignIn()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

private struct DataSettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker("Empty Trash", selection: $model.trashRetention) {
                    ForEach(TrashRetention.allCases) { Text($0.label).tag($0) }
                }
            } footer: {
                FooterNote("Notes in Trash are deleted for good, on every device you sync.")
            }
            Section {
                LabeledContent("Export all notes") {
                    Button("Export…", action: export)
                }
                if let message = model.exportMessage {
                    Text(message).foregroundStyle(.secondary)
                }
            } footer: {
                FooterNote("A .zip of plain Markdown files, one per note, readable in any editor.")
            }
        }
        .formStyle(.grouped)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Seal Notes \(Date().formatted(.iso8601.year().month().day())).zip"
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let count = try model.exportNotes(to: url)
            model.exportMessage = count == 1 ? "Exported 1 note." : "Exported \(count) notes."
        } catch {
            model.exportMessage = "Couldn't export: \(error.localizedDescription)"
        }
    }
}
