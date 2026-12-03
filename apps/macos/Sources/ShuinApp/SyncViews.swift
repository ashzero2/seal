import SwiftUI

struct SyncMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let sync = model.sync
        Menu {
            Text(sync.statusText)
            Divider()
            if let account = sync.credentials {
                if sync.isPaused {
                    Button("Resume Sync") { sync.isPaused = false }
                } else {
                    Button("Sync Now") { sync.syncNow() }
                }
                Button("Sign Out of \(account.server.host ?? "server")…") { Task { await sync.signOut() } }
            } else {
                Button("Sign In…") { sync.presentSignIn() }
            }
        } label: {
            Group {
                switch sync.phase {
                case _ where sync.isPaused && sync.credentials != nil: Image(systemName: "pause.circle")
                case .syncing: ProgressView().controlSize(.small)
                case .signedOut: Image(systemName: "icloud.slash")
                case .failed: Image(systemName: "exclamationmark.icloud")
                case .idle: Image(systemName: "checkmark.icloud")
                }
            }
            .font(.system(size: 15))
            .foregroundStyle(.secondary)
            .frame(width: 30, height: 30)
            .contentShape(Rectangle())
        } primaryAction: {
            if sync.credentials == nil { sync.presentSignIn() } else if sync.isPaused { sync.isPaused = false } else {
                sync.syncNow()
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(sync.statusText)
        .accessibilityLabel("Sync")
        .accessibilityValue(sync.statusText)
    }
}

struct SignInSheet: View {
    @Environment(AppModel.self) private var model

    private func field(_ keyPath: ReferenceWritableKeyPath<SignInForm, String>) -> Binding<String> {
        let form = model.sync.form
        return Binding(get: { form[keyPath: keyPath] }, set: { form[keyPath: keyPath] = $0 })
    }

    var body: some View {
        if let pending = model.sync.pendingSwitch {
            AccountSwitchView(pending: pending)
        } else {
            form
        }
    }

    private var form: some View {
        let sync = model.sync
        return VStack(alignment: .leading, spacing: 14) {
            Text("Sync with your Shuin server").font(.title2.bold())
            Text("Your notes stay on this Mac. Syncing copies them to a server you run.")
                .foregroundStyle(.secondary)

            Picker("", selection: Binding(get: { sync.form.mode }, set: { sync.form.mode = $0 })) {
                ForEach(SignInForm.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            TextField("Server", text: field(\.server), prompt: Text("https://notes.example.com"))
                .autocorrectionDisabled()
            TextField("Username", text: field(\.username))
                .autocorrectionDisabled()
            SecureField("Password", text: field(\.password))

            if let error = sync.formError {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if sync.isSubmitting { ProgressView().controlSize(.small) }
                Spacer()
                Button("Cancel") { sync.cancelSignIn() }.keyboardShortcut(.cancelAction)
                Button(sync.form.mode.rawValue) { Task { await sync.submit() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(sync.isSubmitting)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}

struct AccountSwitchView: View {
    @Environment(AppModel.self) private var model
    let pending: SyncController.PendingSwitch

    var body: some View {
        let sync = model.sync
        let newName = pending.credentials.username
        let oldName = pending.previousAccount ?? "another account"
        let unsynced = pending.unsyncedEdits == 1 ? "1 change" : "\(pending.unsyncedEdits) changes"
        VStack(alignment: .leading, spacing: 14) {
            Text("This Mac has notes from \(oldName)").font(.title2.bold())
            Text("You signed in as \(newName). What should happen to the notes on this Mac?")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            choice(
                title: "Upload them to \(newName)",
                detail: "Keeps everything. The notes on this Mac join \(newName)’s notes on the server.")
            choice(
                title: "Start fresh with \(newName)’s notes",
                detail: pending.unsyncedEdits > 0
                    ? "Removes the notes from this Mac. \(unsynced) that never reached the server will be lost."
                    : "Removes the notes from this Mac. They stay on the server under \(oldName).")

            if let error = sync.formError {
                Text(error).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { sync.cancelSignIn() }.keyboardShortcut(.cancelAction)
                Button("Start Fresh", role: .destructive) { sync.resolveSwitch(keepNotes: false) }
                Button("Upload Notes") { sync.resolveSwitch(keepNotes: true) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func choice(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct NoticeBanner: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 6) {
            ForEach(model.sync.notices) { notice in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    Text(notice.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    if notice.showsConflicts {
                        Button("Show") {
                            model.showConflictedCopies(); model.sync.dismiss(notice)
                        }
                    }
                    Button {
                        model.sync.dismiss(notice)
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                    .help("Dismiss")
                    .accessibilityLabel("Dismiss")
                }
                .padding(10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(.horizontal, 8)
        .padding(.bottom, model.sync.notices.isEmpty ? 0 : 8)
    }
}
