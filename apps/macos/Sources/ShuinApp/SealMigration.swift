import Foundation

/// Carries an install from before the rename to Shuin (ADR-009) across on first launch.
enum SealMigration {
    static let legacyBundleID = "dev.seal.app"
    static let doneKey = "migratedFromSeal"

    /// Application Support/Seal/seal.db becomes Shuin/shuin.db; an existing shuin.db is never replaced.
    static func moveLibrary(in support: URL, fileManager fm: FileManager = .default) throws {
        let old = support.appendingPathComponent("Seal", isDirectory: true)
        let new = support.appendingPathComponent("Shuin", isDirectory: true)
        guard fm.fileExists(atPath: old.appendingPathComponent("seal.db").path),
            !fm.fileExists(atPath: new.appendingPathComponent("shuin.db").path)
        else { return }
        try fm.createDirectory(at: new, withIntermediateDirectories: true)
        // The WAL first: a database moved without its WAL would open without the latest writes.
        for suffix in ["-wal", "-shm", ""] {
            let from = old.appendingPathComponent("seal.db" + suffix)
            guard fm.fileExists(atPath: from.path) else { continue }
            try fm.moveItem(at: from, to: new.appendingPathComponent("shuin.db" + suffix))
        }
        if (try? fm.contentsOfDirectory(atPath: old.path))?.isEmpty == true { try? fm.removeItem(at: old) }
    }

    /// Settings and the sync login were keyed by the old bundle ID; both are copied across once.
    static func carryOver(
        oldDefaults: [String: Any]?, into defaults: UserDefaults,
        oldCredentials: CredentialStore, into credentials: CredentialStore
    ) {
        guard !defaults.bool(forKey: doneKey) else { return }
        defaults.set(true, forKey: doneKey)
        for (key, value) in oldDefaults ?? [:] where defaults.object(forKey: key) == nil {
            defaults.set(value, forKey: key)
        }
        // macOS may ask once to let Shuin read the old Keychain item; declining just means signing in again.
        guard credentials.load() == nil, let saved = oldCredentials.load() else { return }
        if (try? credentials.save(saved)) != nil { oldCredentials.clear() }
    }
}
