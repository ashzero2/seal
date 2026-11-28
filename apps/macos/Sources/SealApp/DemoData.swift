import Foundation
import SealStore

/// Seed notes for `--demo` (in-memory) so the shell has something to show.
enum DemoData {
    static func notes(now: Date = Date()) -> [Note] {
        func ago(_ hours: Double) -> Date { now.addingTimeInterval(-hours * 3600) }
        func note(_ hours: Double, pinned: Bool = false, trashed: Bool = false, _ body: String) -> Note {
            Note(body: body, pinned: pinned, trashed: trashed, createdAt: ago(hours + 24), updatedAt: ago(hours))
        }
        return [
            note(
                0.2, pinned: true,
                """
                # Welcome to Seal

                Notes are plain markdown. Tags live right in the text: #seal/welcome #getting started#

                - **Bold**, *italic*, ~~strike~~ and ==highlight==
                - Press Return in a list to keep going
                - [ ] Click a checkbox to toggle it
                - [x] Nested tags build the sidebar tree
                """),
            note(
                1, pinned: true,
                """
                # Groceries

                #home/shopping

                - [ ] Oat milk
                - [ ] Coffee beans
                - [x] Eggs
                - [ ] Lemons
                """),
            note(
                2,
                """
                # Seal roadmap

                #work/seal #planning

                1. Editor spike
                2. macOS shell
                3. Sync server
                4. Android app

                > Ship the smallest thing that feels great.
                """),
            note(
                3,
                """
                # Sync conflict strategy

                #work/seal/sync

                Server is authoritative. On a 409, merge (base, local, server) with diff-match-patch; if unclean, keep the server copy and create a "Conflicted copy" note.
                """),
            note(
                5,
                """
                # Reading list

                #reading/books #reading/articles

                - [ ] The Pragmatic Programmer
                - [ ] Designing Data-Intensive Applications
                - [x] A Philosophy of Software Design
                """),
            note(
                8,
                """
                # Standup notes

                #work/meetings

                Blocked on review. Pairing with a teammate on the tag tree after lunch.
                """),
            note(
                30,
                """
                # Trip ideas

                #personal/travel

                Lisbon in spring. Check flights and book the train to Porto.
                """),
            note(
                55,
                """
                # Recipe: shakshuka

                #home/cooking #home/shopping

                Onions, peppers, tomatoes, cumin, paprika, eggs. Simmer, then poach the eggs in the sauce.
                """),
            note(
                80,
                """
                # Code snippet

                #work/snippets

                ```swift
                let tags = TextRules.tags(in: body)  // #notatag inside code
                ```
                """),
            note(120, "Untagged scratch note\n\nA thought with no tag."),
            note(
                200,
                """
                # Fitness log

                #personal/health

                - [ ] Run 5k
                - [ ] Stretch
                """),
            note(
                300, trashed: true,
                """
                # Old draft

                #work/archive

                Safe to delete.
                """),
        ]
    }
}
