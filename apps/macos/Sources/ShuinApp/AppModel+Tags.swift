import Foundation
import ShuinCore
import ShuinStore

/// The Edit Tag sheet: rename plus icon. `path` is the tag as the sidebar shows it.
struct TagDraft: Identifiable, Equatable {
    let path: String
    var name: String
    private(set) var icon: TagIcon?
    /// Untouched, a rename moves the tag's stored choice and otherwise lets the new name's default apply.
    private(set) var iconChanged = false
    var id: String { path }

    init(path: String, icon: TagIcon?) {
        self.path = path
        self.name = path
        self.icon = icon
    }

    mutating func pick(_ icon: TagIcon?) {
        self.icon = icon
        iconChanged = true
    }
}

struct TagDeletion: Equatable {
    let path: String
    let noteCount: Int
}

extension AppModel {
    func tagIcon(for path: String) -> TagIcon? { tagIcons.icon(for: path) }

    func tagNode(_ path: String) -> TagNode? {
        let key = path.lowercased()
        func find(_ nodes: [TagNode]) -> TagNode? {
            for node in nodes {
                if node.id == key { return node }
                if TagEdit.isWithin(key, tag: node.id), let hit = find(node.children) { return hit }
            }
            return nil
        }
        return find(tagTree)
    }

    // MARK: Edit

    func editTag(_ path: String) {
        editingTag = TagDraft(path: path, icon: tagIcons.icon(for: path))
    }

    /// Why the draft can't be saved, or a note about what saving will do; nil when there's nothing to say.
    var tagDraftNote: (text: String, blocksSave: Bool)? {
        guard let draft = editingTag else { return nil }
        guard let name = TagEdit.normalizedName(draft.name) else {
            return ("A tag can't be empty, contain #, be only digits, or end in punctuation.", true)
        }
        let merges = name.lowercased() != draft.path.lowercased() && tagNode(name) != nil
            && !TagEdit.isWithin(name, tag: draft.path)
        return merges ? ("#\(name) already exists, so the two tags will merge.", false) : nil
    }

    func saveTagEdit() {
        guard let draft = editingTag, let name = TagEdit.normalizedName(draft.name) else { return }
        editingTag = nil
        if name != draft.path {
            do {
                try store.renameTag(draft.path, to: name)
            } catch {
                sync.post("Shuin couldn't rename #\(draft.path) (\(error.localizedDescription)).")
                return
            }
            tagIcons.renamed(draft.path, to: name)
            moveGroups(draft.path, to: name)
            if case .tag(let selected) = sidebar,
                let moved = TagEdit.renamedPath(selected, tag: draft.path, to: name.lowercased())
            {
                retargetSidebar(.tag(moved))
            }
            sync.noteChanged()
        }
        if draft.iconChanged { tagIcons.choose(draft.icon, for: name) }
        activeEditor?.tagSymbolsChanged()
    }

    // MARK: Delete

    func askDeleteTag(_ path: String) {
        tagToDelete = TagDeletion(path: path, noteCount: tagNode(path)?.count ?? 0)
    }

    func confirmDeleteTag() {
        guard let deletion = tagToDelete else { return }
        tagToDelete = nil
        do {
            try store.deleteTag(deletion.path)
        } catch {
            sync.post("Shuin couldn't delete #\(deletion.path) (\(error.localizedDescription)).")
            return
        }
        tagIcons.deleted(deletion.path)
        if case .tag(let selected) = sidebar, TagEdit.isWithin(selected, tag: deletion.path) { selectSidebar(.all) }
        sync.noteChanged()
    }
}
