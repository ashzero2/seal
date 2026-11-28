import AppKit
import Foundation
import SealEditor
import SealStore

// Self-test additions for the interface logic that does not need a screen: the sidebar's flattened
// rows, keyboard navigation, search state, date formatting, note stats, and the editor's
// formatting / list-indent behaviour.

extension SelfTest {
    static func relativeDates() {
        step("relative dates")
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let now = ISO8601DateFormatter().date(from: "2026-11-27T12:00:00Z")!
        func s(_ secondsAgo: TimeInterval) -> String {
            RelativeDate.string(for: now.addingTimeInterval(-secondsAgo), now: now, calendar: cal)
        }

        expect(s(0) == "Just now" && s(59) == "Just now", "under a minute: \(s(59))")
        expect(s(-30) == "Just now", "a date slightly in the future (clock skew) reads as now: \(s(-30))")
        expect(
            s(60) == "1 minute ago" && s(300) == "5 minutes ago" && s(3599) == "59 minutes ago",
            "minutes: \(s(60)) / \(s(300)) / \(s(3599))")
        expect(
            s(3600) == "1 hour ago" && s(6 * 3600) == "6 hours ago" && s(86_399) == "23 hours ago",
            "hours: \(s(3600)) / \(s(6 * 3600)) / \(s(86_399))")

        // 12:00 now, so 30 hours ago is yesterday 06:00 and 40 hours ago is the day before.
        expect(s(30 * 3600) == "Yesterday", "yesterday: \(s(30 * 3600))")
        let earlier = now.addingTimeInterval(-5 * 86_400)
        expect(
            RelativeDate.string(for: earlier, now: now, calendar: cal)
                == earlier.formatted(.dateTime.day().month(.abbreviated)),
            "same year shows day and month: \(RelativeDate.string(for: earlier, now: now, calendar: cal))")
        let lastYear = ISO8601DateFormatter().date(from: "2025-10-15T12:00:00Z")!
        expect(
            RelativeDate.string(for: lastYear, now: now, calendar: cal).contains("2025"), "other years include the year"
        )

        // The bug this guards against: "yesterday" must be judged against `now`, not the real clock.
        let oldNow = ISO8601DateFormatter().date(from: "2020-03-10T12:00:00Z")!
        let yesterdayThen = oldNow.addingTimeInterval(-30 * 3600)
        expect(
            RelativeDate.string(for: yesterdayThen, now: oldNow, calendar: cal) == "Yesterday",
            "yesterday is relative to the injected now")
    }

    static func noteStats() {
        step("note stats")
        expect(NoteStats(of: "") == NoteStats(of: ""), "empty is stable")
        let empty = NoteStats(of: "")
        expect(
            empty.words == 0 && empty.characters == 0 && empty.readingMinutes == 0,
            "empty note has no words or reading time")
        let s = NoteStats(of: "one two  three\nfour")
        expect(s.words == 4, "words ignore runs of whitespace and newlines: \(s.words)")
        expect(s.characters == "one two  threefour".count, "characters exclude newlines: \(s.characters)")
        expect(s.readingMinutes == 1, "short notes read in one minute")
        expect(
            NoteStats(of: Array(repeating: "word", count: 401).joined(separator: " ")).readingMinutes == 3,
            "401 words is 3 minutes")
    }

    static func editorFormatting() {
        step("editor formatting and list indent")
        let c = EditorController()
        let tv = c.textView
        var changes: [String] = []
        c.onTextChange = { changes.append($0) }

        c.load("hello world")
        tv.setSelectedRange(NSRange(location: 6, length: 5))
        expect(c.apply(.bold), "bold applies")
        expect(
            tv.string == "hello **world**" && tv.selectedRange() == NSRange(location: 8, length: 5),
            "bold wraps and keeps the selection: \(tv.string), \(tv.selectedRange())")
        expect(changes == ["hello **world**"], "a format command reports exactly one user edit: \(changes)")
        expect(c.apply(.bold) && tv.string == "hello world", "applying it again toggles it off")

        c.load("a")
        tv.setSelectedRange(NSRange(location: 1, length: 0))
        expect(c.apply(.todoList) && tv.string == "- [ ] a", "todo list: \(tv.string)")
        expect(!c.apply(.outdent), "outdent with nothing to remove reports no change")

        // Tab nests a list item; Shift-Tab un-nests it; Tab elsewhere is an ordinary tab.
        c.load("- item")
        tv.setSelectedRange(NSRange(location: 6, length: 0))
        tv.insertTab(nil)
        expect(tv.string == "  - item", "Tab indents a list item: \(tv.string.debugDescription)")
        tv.insertBacktab(nil)
        expect(tv.string == "- item", "Shift-Tab outdents it: \(tv.string.debugDescription)")
        c.load("plain text")
        tv.setSelectedRange(NSRange(location: 0, length: 0))
        tv.insertTab(nil)
        expect(tv.string.hasPrefix("\t"), "Tab outside a list inserts a tab: \(tv.string.debugDescription)")

        // A read-only editor (no note selected) ignores commands.
        c.load("x")
        tv.isEditable = false
        expect(!c.apply(.bold), "read-only editor ignores formatting")
    }

    static func sidebarAndNavigation(_ model: AppModel) async {
        step("sidebar rows, keyboard navigation, search state")
        model.selectSidebar(.all)
        await settle()

        var rows = model.sidebarRows
        expect(
            rows.first?.id == "notes" && rows.first?.hasChildren == true && rows.first?.isExpanded == true,
            "Notes leads, expanded")
        expect(
            Array(rows.dropFirst().prefix(4)).map(\.title) == ["Untagged", "Todo", "Today", "Pinned"],
            "smart views under Notes: \(rows.map(\.title).prefix(6))")
        expect(rows.contains { $0.id == "trash" && $0.depth == 0 }, "Trash is top level")
        expect(rows.filter(\.startsSection).count == 1, "exactly one row opens the Tags section")
        let firstTag = rows.first { $0.startsSection }
        expect(firstTag?.symbol == "number" && firstTag?.depth == 0, "tags follow, at depth 0")

        // Collapsing Notes hides its children (and nothing else).
        let before = rows.count
        model.toggleGroup(rows[0])
        rows = model.sidebarRows
        expect(
            rows.count == before - 4 && !rows[0].isExpanded,
            "collapsing Notes hides the four smart views: \(before) -> \(rows.count)")
        model.toggleGroup(rows[0])
        expect(model.sidebarRows.count == before, "expanding restores them")

        // Nested tags: collapsed by default below the top level, and expand/collapse all.
        model.collapseAllTags()
        let collapsedCount = model.sidebarRows.count
        model.expandAllTags()
        let expandedCount = model.sidebarRows.count
        expect(expandedCount > collapsedCount, "expand all shows nested tags: \(collapsedCount) -> \(expandedCount)")
        model.collapseAllTags()
        expect(
            model.sidebarRows.filter { $0.id.hasPrefix("tag:") }.allSatisfy { $0.depth == 0 },
            "collapse all leaves only top-level tags")

        // Counts are opt-in (Bear shows none).
        expect(model.sidebarRows.allSatisfy { $0.count == nil }, "no counts by default")
        model.showCounts = true
        expect(model.sidebarRows.first?.count == model.counts.all, "counts appear when enabled")
        model.showCounts = false

        // Keyboard navigation through the visible sidebar rows and through notes, clamped at the ends.
        model.selectSidebar(.all)
        model.selectAdjacentSidebarRow(1)
        await settle()
        expect(model.sidebar == .untagged, "Down moves to the next row: \(String(describing: model.sidebar))")
        model.selectAdjacentSidebarRow(-1)
        model.selectAdjacentSidebarRow(-1)
        await settle()
        expect(model.sidebar == .all, "Up clamps at the first row")

        model.selectSidebar(.all)
        await settle()
        guard model.notes.count >= 3 else { expect(false, "need three notes"); return }
        model.selectedNoteID = model.notes[0].id
        expect(model.selectAdjacentNote(1) == model.notes[1].id, "Down selects the next note")
        expect(model.selectAdjacentNote(-1) == model.notes[0].id, "Up selects the previous note")
        expect(model.selectAdjacentNote(-1) == model.notes[0].id, "Up clamps at the first note")
        model.selectedNoteID = model.notes.last?.id
        expect(model.selectAdjacentNote(1) == model.notes.last?.id, "Down clamps at the last note")
        model.selectedNoteID = nil
        expect(model.selectAdjacentNote(1) == model.notes.first?.id, "Down with no selection picks the first note")

        // Search: opening is UI state only; closing clears the query and restores the full list.
        let all = model.notes.count
        model.openSearch()
        model.setSearch("conflict")
        await settle()
        expect(
            model.isSearching && model.notes.count < all, "searching narrows the list: \(model.notes.count) of \(all)")
        model.closeSearch()
        await settle()
        expect(
            !model.isSearching && model.search.isEmpty && model.notes.count == all, "closing search restores the list")
    }
}
