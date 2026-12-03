import Foundation

extension SelfTest {
    static func migration() {
        step("migration from Seal")
        let fm = FileManager.default
        let support = fm.temporaryDirectory.appendingPathComponent("shuin-migration-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: support) }
        let old = support.appendingPathComponent("Seal")
        let new = support.appendingPathComponent("Shuin")
        func write(_ text: String, _ url: URL) {
            try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? Data(text.utf8).write(to: url)
        }
        func read(_ url: URL) -> String? { (try? Data(contentsOf: url)).map { String(decoding: $0, as: UTF8.self) } }

        write("db", old.appendingPathComponent("seal.db"))
        write("wal", old.appendingPathComponent("seal.db-wal"))
        do {
            try SealMigration.moveLibrary(in: support)
        } catch {
            expect(false, "moving the library threw \(error)")
        }
        expect(
            read(new.appendingPathComponent("shuin.db")) == "db"
                && read(new.appendingPathComponent("shuin.db-wal")) == "wal",
            "Seal/seal.db and its WAL move to Shuin/shuin.db")
        expect(!fm.fileExists(atPath: old.path), "the emptied Seal folder is removed")
        write("stale", old.appendingPathComponent("seal.db"))
        try? SealMigration.moveLibrary(in: support)
        expect(read(new.appendingPathComponent("shuin.db")) == "db", "an existing shuin.db is never replaced")

        let suite = "app.shuin.migration-check"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("graphite", forKey: "theme")
        let login = Credentials(server: URL(string: "https://notes.example.com")!, username: "u", token: "t")
        let oldLogin = MemoryCredentialStore()
        try? oldLogin.save(login)
        let newLogin = MemoryCredentialStore()
        SealMigration.carryOver(
            oldDefaults: ["theme": "paper", "editorFontSize": 17], into: defaults,
            oldCredentials: oldLogin, into: newLogin)
        expect(defaults.integer(forKey: "editorFontSize") == 17, "old settings are copied across")
        expect(defaults.string(forKey: "theme") == "graphite", "a setting already made in Shuin is kept")
        expect(newLogin.load() == login && oldLogin.load() == nil, "the sync login moves to the new Keychain item")

        try? oldLogin.save(login)
        defaults.set(18, forKey: "editorFontSize")
        SealMigration.carryOver(
            oldDefaults: ["editorFontSize": 17], into: defaults, oldCredentials: oldLogin, into: MemoryCredentialStore()
        )
        expect(
            defaults.integer(forKey: "editorFontSize") == 18 && oldLogin.load() != nil, "the carry-over runs only once")
    }
}
