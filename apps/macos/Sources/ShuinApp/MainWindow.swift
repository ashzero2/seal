import AppKit
import ShuinEditor
import SwiftUI

// NavigationSplitView reserves a toolbar strip no modifier removes; the columns are AppKit instead.

enum Chrome {
    /// Top row of every column; the window's empty toolbar centres the window buttons in it.
    static let headerHeight: CGFloat = 52
    static let gapAfterWindowButtons: CGFloat = 11
}

// MARK: App delegate

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var main: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let model = AppRuntime.model
        model.appearance.apply()
        let main = MainWindowController(model: model)
        self.main = main
        main.showWindow(nil)
        if let width = main.windowButtonsWidth() { model.trafficLightsWidth = width }
        NSApp.activate(ignoringOtherApps: true)
        AppRuntime.didShowWindow(main.window!)
    }

    // Launch and every return to the app: cheap, and Trash past its retention empties promptly.
    func applicationDidBecomeActive(_ notification: Notification) { AppRuntime.model.purgeOldTrash() }

    // Handled here: returning true lets SwiftUI reopen its only scene, Settings, on a Dock click.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { main?.showWindow(nil) }
        return false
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
        window.title = "Shuin"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Empty toolbar: gives the title bar our header height, which centres the window buttons.
        let toolbar = NSToolbar(identifier: "ShuinMainToolbar")
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.contentMinSize = NSSize(width: 900, height: 540)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .shuinEditor
        window.tabbingMode = .disallowed
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.contentViewController = columns
        window.setContentSize(NSSize(width: 1180, height: 760))
        window.center()
        window.setFrameAutosaveName("ShuinMainWindow")
        super.init(window: window)
        themeObserver = NotificationCenter.default.addObserver(
            forName: .shuinThemeChanged, object: nil, queue: .main
        ) { [weak window, weak columns] _ in
            MainActor.assumeIsolated {
                window?.backgroundColor = .shuinEditor
                columns?.splitView.needsDisplay = true
            }
        }
    }

    private var themeObserver: NSObjectProtocol?
    deinit { if let themeObserver { NotificationCenter.default.removeObserver(themeObserver) } }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // The window buttons sit further right on macOS 26 than on 27, so headers clear the measured zoom button.
    func windowButtonsWidth() -> CGFloat? {
        guard let window, let zoom = window.standardWindowButton(.zoomButton) else { return nil }
        window.contentView?.superview?.layoutSubtreeIfNeeded()
        return zoom.convert(zoom.bounds, to: nil).maxX + Chrome.gapAfterWindowButtons
    }
}

// MARK: Columns

/// Plain split items, not `sidebarWithViewController:`, which makes a floating glass sidebar on macOS 26.
@MainActor
final class ColumnsController: NSSplitViewController {
    private let model: AppModel
    let sidebarItem: NSSplitViewItem
    let listItem: NSSplitViewItem
    let editorItem: NSSplitViewItem
    private var collapseObservations: [NSKeyValueObservation] = []
    private var sidebarCollapsedBeforeFocus = false

    init(model: AppModel) {
        self.model = model
        sidebarItem = NSSplitViewItem(viewController: Self.host(Themed { SidebarView() }.environment(model)))
        listItem = NSSplitViewItem(viewController: Self.host(Themed { NoteListView() }.environment(model)))
        editorItem = NSSplitViewItem(viewController: Self.host(Themed { EditorPane() }.environment(model)))
        super.init(nibName: nil, bundle: nil)
        let split = ColumnSplitView()
        split.isVertical = true  // side by side; a bare NSSplitView stacks its panes
        splitView = split

        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 300
        sidebarItem.canCollapse = true
        sidebarItem.holdingPriority = .init(260)

        listItem.minimumThickness = 270
        listItem.maximumThickness = 460
        listItem.canCollapse = true  // focus mode hides it
        listItem.holdingPriority = .init(255)

        editorItem.minimumThickness = 360
        editorItem.holdingPriority = .init(250)  // the editor takes up any change in window width

        for item in [sidebarItem, listItem, editorItem] { addSplitViewItem(item) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// No safe area (the header sits in the title bar region) and no SwiftUI sizing constraints.
    private static func host<V: View>(_ view: V) -> NSViewController {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = []
        host.safeAreaRegions = []
        return host
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        splitView.dividerStyle = .thin
        splitView.autosaveName = "ShuinColumns"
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
        UserDefaults.standard.object(forKey: "NSSplitView Subview Frames ShuinColumns") != nil
    }

    override func toggleSidebar(_ sender: Any?) {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            ctx.allowsImplicitAnimation = true
            sidebarItem.animator().isCollapsed.toggle()
        }
    }

    /// Hides the sidebar and note list together; leaving restores the sidebar only if it was showing.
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
    override var dividerColor: NSColor { .shuinDivider }
}

// MARK: Window dragging

/// Headers are ordinary views in the title bar region, so this restores title-bar drag and double-click.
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
