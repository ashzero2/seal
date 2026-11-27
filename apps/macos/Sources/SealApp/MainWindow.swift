import AppKit
import SealEditor
import SwiftUI

// The main window, built in AppKit rather than with a SwiftUI WindowGroup + NavigationSplitView.
// NavigationSplitView reserves a toolbar strip above every column that no modifier fully removes;
// here the content runs the full height of the window under a transparent title bar, and each
// column draws its own header in the top `Chrome.headerHeight` points, level with the window
// buttons, as in Bear.

enum Chrome {
    /// Height of the top row in every column (sidebar, note list, editor). The window buttons are
    /// centred in it by the window's empty toolbar (see `MainWindowController`).
    static let headerHeight: CGFloat = 52
    /// Room the window buttons need at the left of whichever column is leftmost.
    static let trafficLightsWidth: CGFloat = 84
}

// MARK: App delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var main: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppRuntime.model
        let main = MainWindowController(model: model)
        self.main = main
        main.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
        AppRuntime.didShowWindow(main.window!)
    }

    /// Clicking the Dock icon with the window closed brings it back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { main?.showWindow(nil) }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

// MARK: Window

@MainActor
final class MainWindowController: NSWindowController {
    let columns: ColumnsController

    init(model: AppModel) {
        columns = ColumnsController(model: model)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = "Seal"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // An empty toolbar only to give the title bar the height of our header row, which centres
        // the window buttons in it. It has no items, so it draws nothing.
        let toolbar = NSToolbar(identifier: "SealMainToolbar")
        toolbar.showsBaselineSeparator = false
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.contentMinSize = NSSize(width: 900, height: 540)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .sealEditor
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentViewController = columns
        window.setContentSize(NSSize(width: 1180, height: 760))
        window.center()
        window.setFrameAutosaveName("SealMainWindow")  // restores the saved frame, if there is one
        super.init(window: window)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

// MARK: Columns

/// Sidebar | note list | editor. Plain split items (not `sidebarWithViewController:`): on macOS 26
/// that makes a floating glass sidebar, and we want solid columns that meet at hairlines.
@MainActor
final class ColumnsController: NSSplitViewController {
    private let model: AppModel
    let sidebarItem: NSSplitViewItem
    let listItem: NSSplitViewItem
    let editorItem: NSSplitViewItem
    private var collapseObservations: [NSKeyValueObservation] = []
    /// Whether the sidebar was hidden before focus mode, so leaving focus mode restores it.
    private var sidebarCollapsedBeforeFocus = false

    init(model: AppModel) {
        self.model = model
        sidebarItem = NSSplitViewItem(viewController: Self.host(SidebarView().environment(model)))
        listItem = NSSplitViewItem(viewController: Self.host(NoteListView().environment(model)))
        editorItem = NSSplitViewItem(viewController: Self.host(EditorPane().environment(model)))
        super.init(nibName: nil, bundle: nil)
        let split = ColumnSplitView()
        split.isVertical = true  // side by side; a bare NSSplitView stacks its panes
        splitView = split

        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 300
        sidebarItem.canCollapse = true
        sidebarItem.holdingPriority = .init(260)  // keeps its width while the window resizes

        listItem.minimumThickness = 270
        listItem.maximumThickness = 460
        listItem.canCollapse = true  // focus mode hides it
        listItem.holdingPriority = .init(255)

        editorItem.minimumThickness = 360
        editorItem.holdingPriority = .init(250)   // the editor takes up any change in window width

        for item in [sidebarItem, listItem, editorItem] { addSplitViewItem(item) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A SwiftUI column. No safe area (the header *is* the title bar region) and no sizing
    /// constraints from SwiftUI, so the split view alone decides each column's width.
    private static func host<V: View>(_ view: V) -> NSViewController {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.dividerStyle = .thin
        splitView.autosaveName = "SealColumns"
        if !hasSavedColumnWidths {
            // First launch: 220 | 320 | rest. Later launches restore what the user dragged.
            DispatchQueue.main.async { [self] in
                splitView.setPosition(220, ofDividerAt: 0)
                splitView.setPosition(220 + 1 + 320, ofDividerAt: 1)
            }
        }
        collapseObservations = [
            sidebarItem.observe(\.isCollapsed, options: [.initial, .new]) { [weak self] item, _ in
                let collapsed = item.isCollapsed
                MainActor.assumeIsolated { self?.model.sidebarCollapsed = collapsed }
            },
            listItem.observe(\.isCollapsed, options: [.initial, .new]) { [weak self] item, _ in
                let collapsed = item.isCollapsed
                MainActor.assumeIsolated { self?.model.listCollapsed = collapsed }
            },
        ]
    }

    private var hasSavedColumnWidths: Bool {
        UserDefaults.standard.object(forKey: "NSSplitView Subview Frames SealColumns") != nil
    }

    override func toggleSidebar(_ sender: Any?) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.allowsImplicitAnimation = true
            sidebarItem.animator().isCollapsed.toggle()
        }
    }

    /// Focus mode: the editor alone. Hides the sidebar and the note list together; leaving it
    /// brings the list back and the sidebar only if it was showing before.
    func toggleFocusMode() {
        let entering = !listItem.isCollapsed
        if entering { sidebarCollapsedBeforeFocus = sidebarItem.isCollapsed }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.allowsImplicitAnimation = true
            listItem.animator().isCollapsed = entering
            sidebarItem.animator().isCollapsed = entering || sidebarCollapsedBeforeFocus
        }
    }
}

/// Thin dividers in our own colour (the system separator is too light against the darker columns).
final class ColumnSplitView: NSSplitView {
    override var dividerColor: NSColor { .sealDivider }
}

// MARK: Window dragging

/// Put behind a header: dragging its empty parts moves the window and double-clicking zooms or
/// minimises it (whatever System Settings › Desktop & Dock says), as a real title bar would.
/// Needed because the headers sit in the title bar region but are ordinary content views.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            if event.clickCount == 2 {
                let action = UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") ?? "Maximize"
                switch action {
                case "Minimize": window.performMiniaturize(nil)
                case "None": break
                default: window.performZoom(nil)
                }
            } else {
                window.performDrag(with: event)
            }
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}
