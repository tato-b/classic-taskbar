import AppKit
import TaskbarCore

/// Lays out one bar, left to right:
/// Start | search | Task View | task buttons ... | tray | Show Desktop sliver.
@MainActor
final class BarContentView: NSView {
    private let services: AppServices
    private let blur = NSVisualEffectView()
    private let tint = FillView(color: Theme.barTint)
    let startButton = GlyphButton(symbol: "square.grid.3x3.fill", size: 15, tooltip: "Start")
    private let searchBox = SearchBoxView()
    private let searchIcon = GlyphButton(symbol: "magnifyingglass", size: 15, tooltip: "Search")
    private let taskViewButton = GlyphButton(symbol: "rectangle.split.3x1", size: 15, tooltip: "Task View")
    let strip = TaskStripView()
    private let tray: TrayView
    private let showDesktop = ShowDesktopView()

    var onStart: (() -> Void)?
    var onSearch: (() -> Void)?
    var onEmptyRightClick: ((NSEvent) -> Void)?

    /// The search control currently shown, used to anchor Start when opened from search.
    var searchAnchor: HoverView? {
        if !searchBox.isHidden { return searchBox }
        if !searchIcon.isHidden { return searchIcon }
        return startButton
    }

    static let searchBoxWidth: CGFloat = 260
    /// Below this display width the search box collapses to an icon, as Win10 does.
    static let searchBoxMinScreenWidth: CGFloat = 1600
    static let showDesktopWidth: CGFloat = 6

    init(services: AppServices) {
        self.services = services
        self.tray = TrayView(services: services)
        super.init(frame: .zero)
        wantsLayer = true

        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = Theme.darkAppearance
        addSubview(blur)
        addSubview(tint)
        for v in [startButton, searchBox, searchIcon, taskViewButton, strip, tray, showDesktop] as [NSView] { addSubview(v) }
        strip.clipsToBounds = true // squeezed buttons must never draw over the tray

        startButton.onClick = { [weak self] _ in self?.onStart?() }
        startButton.onRightClick = { [weak self] e in self?.showStartContextMenu(e) }
        searchBox.onClick = { [weak self] _ in self?.onSearch?() }
        searchIcon.onClick = { [weak self] _ in self?.onSearch?() }
        taskViewButton.onClick = { _ in FlyoutManager.shared.dismiss(); TrayActions.openTaskView() }
        showDesktop.onClick = { [weak self] _ in self?.services.showDesktop.toggle() }
        showDesktop.toolTip = "Show desktop"
        applySettings()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func applySettings() {
        let s = services.settings.settings
        // The bar spans its display, so its own width is the display width.
        let barWidth = window?.frame.width ?? bounds.width
        let wide = barWidth >= Self.searchBoxMinScreenWidth
        searchBox.isHidden = !(s.searchStyle == .box && wide)
        searchIcon.isHidden = !(s.searchStyle == .icon || (s.searchStyle == .box && !wide))
        taskViewButton.isHidden = !s.showTaskView
        tray.refresh()
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applySettings()
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { applySettings() }
    }

    override func layout() {
        super.layout()
        blur.frame = bounds
        tint.frame = bounds
        let h = bounds.height
        let small = services.settings.settings.smallIcons
        let square: CGFloat = small ? 40 : 48
        var x: CGFloat = 0
        startButton.frame = NSRect(x: x, y: 0, width: square, height: h)
        x += square
        if !searchBox.isHidden {
            searchBox.frame = NSRect(x: x, y: 0, width: Self.searchBoxWidth, height: h)
            x += Self.searchBoxWidth
        }
        if !searchIcon.isHidden {
            searchIcon.frame = NSRect(x: x, y: 0, width: square, height: h)
            x += square
        }
        if !taskViewButton.isHidden {
            taskViewButton.frame = NSRect(x: x, y: 0, width: square, height: h)
            x += square
        }
        let sd = Self.showDesktopWidth
        showDesktop.frame = NSRect(x: bounds.width - sd, y: 0, width: sd, height: h)
        let trayW = tray.preferredWidth
        tray.frame = NSRect(x: bounds.width - sd - trayW, y: 0, width: trayW, height: h)
        tray.needsLayout = true
        strip.frame = NSRect(x: x + 2, y: 0, width: max(0, tray.frame.minX - x - 8), height: h)
    }

    override func rightMouseDown(with event: NSEvent) {
        onEmptyRightClick?(event)
    }

    private func showStartContextMenu(_ event: NSEvent) {
        // Win10's Win+X menu, mapped to the macOS equivalents.
        FlyoutManager.shared.dismiss()
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        func open(_ id: String) -> () -> Void {
            return {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                    NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
                }
            }
        }
        menu.addItem(ClosureMenuItem(title: "Apps (Finder)", action: { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications")) }))
        menu.addItem(ClosureMenuItem(title: "Activity Monitor", action: open("com.apple.ActivityMonitor")))
        menu.addItem(ClosureMenuItem(title: "Disk Utility", action: open("com.apple.DiskUtility")))
        menu.addItem(ClosureMenuItem(title: "Terminal", action: open("com.apple.Terminal")))
        menu.addItem(ClosureMenuItem(title: "System Settings", action: open("com.apple.systempreferences")))
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Finder", action: open("com.apple.finder")))
        menu.addItem(ClosureMenuItem(title: "Search", action: { [weak self] in self?.onSearch?() }))
        menu.addItem(.separator())
        let power = NSMenu()
        power.addItem(ClosureMenuItem(title: "Lock", action: { PowerActions.lock() }))
        power.addItem(ClosureMenuItem(title: "Sleep", action: { PowerActions.sleep() }))
        power.addItem(ClosureMenuItem(title: "Log out…", action: { PowerActions.logOut() }))
        power.addItem(ClosureMenuItem(title: "Restart…", action: { PowerActions.restart() }))
        power.addItem(ClosureMenuItem(title: "Shut down…", action: { PowerActions.shutDown() }))
        let powerItem = NSMenuItem(title: "Shut down or log out", action: nil, keyEquivalent: "")
        powerItem.submenu = power
        menu.addItem(powerItem)
        menu.addItem(ClosureMenuItem(title: "Desktop", action: { [weak self] in self?.services.showDesktop.toggle() }))
        NSMenu.popUpContextMenu(menu, with: event, for: startButton)
    }
}
