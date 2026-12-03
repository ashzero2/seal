import Foundation
import ShuinCore

/// The icons a user picked per tag (`spec/RULES.md` section 9): this device only, keyed by lower-cased path.
/// A tag without a choice uses its default icon; "" means the plain `#` was chosen.
struct TagIconChoices {
    private static let key = "tagIconChoices"
    private let defaults: UserDefaults
    private(set) var byPath: [String: String]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        byPath = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func icon(for path: String) -> TagIcon? {
        guard let id = byPath[path.lowercased()] else { return TagIcons.defaultIcon(forPath: path) }
        return TagIcons.icon(id: id)
    }

    /// nil is the plain `#`. A choice equal to the default is not stored, so it follows the default.
    mutating func choose(_ icon: TagIcon?, for path: String) {
        let key = path.lowercased()
        byPath[key] = icon?.id == TagIcons.defaultIcon(forPath: path)?.id ? nil : icon?.id ?? ""
        save()
    }

    /// A renamed tag keeps its choices, subtags included; a choice already on the new name wins.
    mutating func renamed(_ tag: String, to path: String) {
        // Two passes: renaming `a` to `a/b` moves `a` onto the old `a/b`, which moves on itself.
        let moving = byPath.filter { TagEdit.isWithin($0.key, tag: tag) }
        for key in moving.keys { byPath[key] = nil }
        for (key, id) in moving {
            guard let moved = TagEdit.renamedPath(key, tag: tag, to: path.lowercased()) else { continue }
            if byPath[moved] == nil { byPath[moved] = id }
        }
        save()
    }

    mutating func deleted(_ tag: String) {
        for key in byPath.keys where TagEdit.isWithin(key, tag: tag) { byPath[key] = nil }
        save()
    }

    private func save() { defaults.set(byPath, forKey: Self.key) }
}
