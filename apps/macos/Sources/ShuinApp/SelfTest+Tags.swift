import AppKit
import ShuinCore

extension SelfTest {
    /// Renames and deletes demo tags, so it runs last.
    static func tagManagement(_ model: AppModel) async {
        step("tag icons")
        let missing = TagIcons.all.filter { NSImage(systemSymbolName: $0.symbol, accessibilityDescription: nil) == nil }
        expect(missing.isEmpty, "every tag icon is an SF Symbol on this macOS: \(missing.map(\.symbol))")

        model.selectSidebar(.all)
        model.expandAllTags()
        await settle()
        func row(_ key: String) -> SidebarRow? { model.sidebarRows.first { $0.id == "tag:" + key } }
        expect(row("home")?.symbol == "house", "#home gets its default icon: \(row("home")?.symbol ?? "no row")")
        expect(row("home/cooking")?.symbol == "fork.knife", "a subtag gets its own default icon")
        expect(row("shuin")?.symbol == "number", "a tag without a default shows #")
        expect(row("planning")?.tagPath == "planning", "tag rows carry their path for the context menu")
        expect(model.activeEditor?.tagSymbol?("home") == "house", "the editor draws the sidebar's icon")

        model.editTag("planning")
        model.editingTag?.pick(TagIcons.icon(id: "flag"))
        model.saveTagEdit()
        await settle()
        expect(row("planning")?.symbol == "flag", "a chosen icon replaces the default")
        model.editTag("home")
        model.editingTag?.pick(nil)
        model.saveTagEdit()
        expect(row("home")?.symbol == "number", "choosing the plain # overrides a default icon")

        step("rename a tag")
        model.selectSidebar(.tag("personal/travel"))
        await settle()
        let open = model.selectedNoteID
        if let personal = row("personal") { model.toggleGroup(personal) }
        model.editTag("personal")
        model.editingTag?.name = "work"
        expect(
            model.tagDraftNote?.blocksSave == false && model.tagDraftNote?.text.contains("merge") == true,
            "renaming onto an existing tag warns that they merge")
        model.editingTag?.name = "2024"
        expect(model.tagDraftNote?.blocksSave == true, "an all-digit name can't be saved")
        model.editingTag?.name = " life "
        expect(model.tagDraftNote == nil, "a plain rename has nothing to warn about")
        model.saveTagEdit()
        await settle()
        let roots = model.tagTree.map(\.id)
        expect(roots.contains("life") && !roots.contains("personal"), "the tag tree follows the rename: \(roots)")
        expect(model.sidebar == .tag("life/travel"), "the selected subtag follows the rename: \(String(describing: model.sidebar))")
        expect(model.selectedNoteID == open, "the open note stays open through a rename")
        expect(row("life")?.isExpanded == false, "a collapsed tag stays collapsed after its rename")
        expect(
            open.flatMap { model.note($0)?.body.contains("#life/travel") } == true,
            "the note's text has the new tag")

        model.editTag("planning")
        model.editingTag?.name = "roadmap"
        model.saveTagEdit()
        await settle()
        expect(row("roadmap")?.symbol == "flag", "a chosen icon follows its tag's rename")

        step("delete a tag")
        let live = model.counts.all
        model.askDeleteTag("life")
        expect((model.tagToDelete?.noteCount ?? 0) > 0, "the delete prompt counts the tagged notes")
        model.confirmDeleteTag()
        await settle()
        expect(!model.tagTree.contains { $0.id == "life" }, "the deleted tag leaves the sidebar")
        expect(model.counts.all == live, "deleting a tag keeps its notes: \(model.counts.all) of \(live)")
        expect(model.sidebar == .all, "deleting the viewed tag goes back to Notes")
    }
}
