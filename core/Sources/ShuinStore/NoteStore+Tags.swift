import Foundation
import GRDB
import ShuinCore

extension NoteStore {
    /// Rewrites `#tag` and its subtags in every note, Trash included. Returns how many notes changed.
    @discardableResult
    public func renameTag(_ tag: String, to name: String) throws -> Int {
        guard TagEdit.normalizedName(name) != nil else { return 0 }
        return try rewriteNotes(tagged: tag) { TagEdit.rename(tag, to: name, in: $0) }
    }

    /// Removes `#tag` and its subtags from every note; the notes stay.
    @discardableResult
    public func deleteTag(_ tag: String) throws -> Int {
        try rewriteNotes(tagged: tag) { TagEdit.remove(tag, from: $0) }
    }

    private func rewriteNotes(tagged tag: String, _ transform: (String) -> String) throws -> Int {
        let key = Self.tagKey(tag)
        let below =
            key.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%")
            .replacingOccurrences(of: "_", with: "\\_") + "/%"
        return try dbWriter.write { db in
            let notes = try Note.fetchAll(
                db,
                sql: """
                    SELECT * FROM note WHERE deleted = 0 AND id IN
                    (SELECT note_id FROM note_tag WHERE key = ? OR key LIKE ? ESCAPE '\\')
                    """,
                arguments: [key, below])
            var changed = 0
            for var note in notes {
                let body = transform(note.body)
                guard body != note.body else { continue }
                // A rename is not "content last edited": keep the dates so lists and Today don't reshuffle.
                try Self.writeBody(db, &note, body, now: note.updatedAt)
                changed += 1
            }
            return changed
        }
    }
}
