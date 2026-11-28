import AppKit
import Foundation

// Self-test for the AppKit window shell: the columns run the full height of the window, the window
// buttons are centred in the header row, clicks in that row reach our views (not the title bar),
// and the sidebar collapses and expands.

extension SelfTest {
    static func windowShell(_ model: AppModel) async {
        step("window shell")
        guard let window = NSApp.windows.first(where: { $0.contentViewController is ColumnsController }),
            let columns = window.contentViewController as? ColumnsController,
            let content = window.contentView,
            let frameView = content.superview
        else { expect(false, "main window with ColumnsController exists"); return }

        let height = frameView.bounds.height
        expect(
            abs(content.frame.maxY - height) < 0.5,
            "content reaches the top of the window: \(content.frame.maxY) of \(height)")

        // Window buttons, measured from the top edge, should sit centred in the header row.
        if let close = window.standardWindowButton(.closeButton), let zoom = window.standardWindowButton(.zoomButton) {
            let rect = close.convert(close.bounds, to: nil)
            let centreFromTop = height - rect.midY
            print(
                "  window buttons centre \(centreFromTop)pt from top, zoom ends at x=\(zoom.convert(zoom.bounds, to: nil).maxX)"
            )
            expect(
                abs(centreFromTop - Chrome.headerHeight / 2) <= 1.5,
                "window buttons centred in the \(Chrome.headerHeight)pt header: centre at \(centreFromTop)")
            expect(
                zoom.convert(zoom.bounds, to: nil).maxX + 8 <= Chrome.trafficLightsWidth,
                "trafficLightsWidth clears the zoom button")
        } else {
            expect(false, "window has standard buttons")
        }

        // A point in the header row of each column must hit our content, not the title bar view.
        let headerY = height - Chrome.headerHeight / 2
        for (name, item) in [
            ("sidebar", columns.sidebarItem), ("list", columns.listItem), ("editor", columns.editorItem),
        ] {
            let view = item.viewController.view
            let f = view.convert(view.bounds, to: nil)
            let point = NSPoint(x: f.midX, y: headerY)
            let hit = frameView.hitTest(frameView.convert(point, from: nil))
            expect(
                hit?.isDescendant(of: view) == true,
                "a click in the \(name) header reaches the column: hit \(hit.map { String(describing: type(of: $0)) } ?? "nil")"
            )
        }

        // Toggle Sidebar collapses the column and the model follows (the list header makes room).
        let menuTitles = NSApp.mainMenu?.items.flatMap { $0.submenu?.items.map(\.title) ?? [] } ?? []
        expect(menuTitles.contains("Hide Sidebar"), "View menu has Hide Sidebar")
        columns.toggleSidebar(nil)
        try? await Task.sleep(nanoseconds: 600_000_000)
        expect(columns.sidebarItem.isCollapsed && model.sidebarCollapsed, "Toggle Sidebar hides it")
        columns.toggleSidebar(nil)
        try? await Task.sleep(nanoseconds: 600_000_000)
        expect(!columns.sidebarItem.isCollapsed && !model.sidebarCollapsed, "and shows it again")

        // Focus mode hides both columns; leaving restores the sidebar only if it was showing.
        let pause = { try? await Task.sleep(nanoseconds: 600_000_000) }
        expect(menuTitles.contains("Focus Mode"), "View menu has Focus Mode")
        columns.toggleFocusMode()
        await pause()
        expect(
            model.isFocusMode && columns.listItem.isCollapsed && columns.sidebarItem.isCollapsed,
            "focus mode leaves only the editor")
        columns.toggleFocusMode()
        await pause()
        expect(!model.listCollapsed && !model.sidebarCollapsed, "leaving focus mode brings both columns back")
        columns.toggleSidebar(nil)
        await pause()
        columns.toggleFocusMode()
        await pause()
        columns.toggleFocusMode()
        await pause()
        expect(
            !model.listCollapsed && model.sidebarCollapsed, "a sidebar hidden before focus mode stays hidden after it")
        columns.toggleSidebar(nil)
        await pause()

        // Note list display options are remembered.
        let saved = (model.listPreviewLines, model.listShowsDate, model.listCompact)
        model.listPreviewLines = 0; model.listShowsDate = false; model.listCompact = true
        let d = UserDefaults.standard
        expect(
            d.integer(forKey: "listPreviewLines") == 0 && !d.bool(forKey: "listShowsDate")
                && d.bool(forKey: "listCompact"),
            "list display options are remembered")
        (model.listPreviewLines, model.listShowsDate, model.listCompact) = saved
    }
}
