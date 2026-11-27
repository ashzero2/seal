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
        expect(abs(content.frame.maxY - height) < 0.5, "content reaches the top of the window: \(content.frame.maxY) of \(height)")

        // Window buttons, measured from the top edge, should sit centred in the header row.
        if let close = window.standardWindowButton(.closeButton), let zoom = window.standardWindowButton(.zoomButton) {
            let rect = close.convert(close.bounds, to: nil)
            let centreFromTop = height - rect.midY
            print("  window buttons centre \(centreFromTop)pt from top, zoom ends at x=\(zoom.convert(zoom.bounds, to: nil).maxX)")
            expect(abs(centreFromTop - Chrome.headerHeight / 2) <= 1.5,
                   "window buttons centred in the \(Chrome.headerHeight)pt header: centre at \(centreFromTop)")
            expect(zoom.convert(zoom.bounds, to: nil).maxX + 8 <= Chrome.trafficLightsWidth,
                   "trafficLightsWidth clears the zoom button")
        } else {
            expect(false, "window has standard buttons")
        }

        // A point in the header row of each column must hit our content, not the title bar view.
        let headerY = height - Chrome.headerHeight / 2
        for (name, item) in [("sidebar", columns.sidebarItem), ("list", columns.listItem), ("editor", columns.editorItem)] {
            let view = item.viewController.view
            let f = view.convert(view.bounds, to: nil)
            let point = NSPoint(x: f.midX, y: headerY)
            let hit = frameView.hitTest(frameView.convert(point, from: nil))
            expect(hit?.isDescendant(of: view) == true,
                   "a click in the \(name) header reaches the column: hit \(hit.map { String(describing: type(of: $0)) } ?? "nil")")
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
    }
}
