import AppKit
import TaskbarCore

/// One taskbar on one display.
@MainActor
final class BarController: NSObject {
    let screen: NSScreen
    let displayUUID: String
    private let services: AppServices
    private let window: BarWindow
    private let content: BarContentView
    private var observers: [NSObjectProtocol] = []

    init(screen: NSScreen, services: AppServices) {
        self.screen = screen
        self.displayUUID = DisplayInfo.uuid(for: screen) ?? "\(DisplayInfo.displayID(for: screen) ?? 0)"
        self.services = services
        self.window = BarWindow(frame: BarController.barFrame(for: screen))
        self.content = BarContentView(services: services)
        super.init()
        content.strip.buttonDelegate = self
        content.onStart = { [weak self] in self?.toggleStart(initialText: nil) }
        content.onSearch = { [weak self] in self?.toggleStart(initialText: "") }
        content.onEmptyRightClick = { [weak self] event in self?.showBarMenu(event) }
        window.contentView = content

        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .taskbarItemsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadTasks() }
        })
        observers.append(nc.addObserver(forName: .taskbarSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        })
        reloadTasks()
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    static func barFrame(for screen: NSScreen) -> NSRect {
        let f = screen.frame
        return NSRect(x: f.minX, y: f.minY, width: f.width, height: AppInfo.barHeight)
    }

    func show() {
        window.setFrame(Self.barFrame(for: screen), display: true)
        window.orderFrontRegardless()
    }

    func close() {
        window.orderOut(nil)
        window.close()
    }

    /// Re-applies the frame after a resolution or arrangement change.
    func reposition(on newScreen: NSScreen) {
        window.setFrame(Self.barFrame(for: newScreen), display: true)
        content.needsLayout = true
    }

    private func settingsChanged() {
        content.applySettings()
        reloadTasks()
    }

    private func reloadTasks() {
        let s = services.settings.settings
        content.strip.update(items: services.model.items, mode: s.combineMode, small: s.smallIcons)
    }

    // MARK: Start

    private func toggleStart(initialText: String?) {
        services.thumbnails.dismiss()
        content.startButton.isLit = true
        services.start.toggle(screen: screen, anchor: initialText == nil ? content.startButton : content.searchAnchor,
                              initialText: initialText) { [weak self] in
            self?.content.startButton.isLit = false
        }
        if !services.start.isOpen { content.startButton.isLit = false }
    }

    // MARK: Empty-space menu

    private func showBarMenu(_ event: NSEvent) {
        FlyoutManager.shared.dismiss()
        let s = services.settings
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        menu.addItem(ClosureMenuItem(title: "Task Manager") { TrayActions.openActivityMonitor() })
        menu.addItem(.separator())
        let searchMenu = NSMenu()
        for style in SearchStyle.allCases {
            let item = ClosureMenuItem(title: style.title) { s.update { $0.searchStyle = style } }
            item.state = s.settings.searchStyle == style ? .on : .off
            searchMenu.addItem(item)
        }
        let searchItem = NSMenuItem(title: "Search", action: nil, keyEquivalent: "")
        searchItem.submenu = searchMenu
        menu.addItem(searchItem)
        let taskView = ClosureMenuItem(title: "Show Task View button") { s.update { $0.showTaskView.toggle() } }
        taskView.state = s.settings.showTaskView ? .on : .off
        menu.addItem(taskView)
        menu.addItem(.separator())
        let desktop = ClosureMenuItem(title: services.showDesktop.isShowingDesktop ? "Show open windows" : "Show the desktop") { [weak self] in
            self?.services.showDesktop.toggle()
        }
        menu.addItem(desktop)
        menu.addItem(.separator())
        let lock = ClosureMenuItem(title: "Lock the taskbar") { s.update { $0.locked.toggle() } }
        lock.state = s.settings.locked ? .on : .off
        menu.addItem(lock)
        menu.addItem(ClosureMenuItem(title: "Taskbar settings") { [weak self] in self?.services.showSettings() })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Quit \(AppInfo.displayName)") { [weak self] in self?.services.quit() })
        NSMenu.popUpContextMenu(menu, with: event, for: content)
    }
}

// MARK: - Task buttons

extension BarController: TaskButtonDelegate {
    func taskButtonClicked(_ button: TaskButton, event: NSEvent) {
        let model = services.model
        guard let item = model.item(forKey: button.slot.itemKey) else { return }

        if let window = button.slotWindow {
            // Uncombined: the button is one window.
            services.thumbnails.dismiss()
            let isFocused = item.isActive && window.isOnScreen && !window.isMinimized && focusedWindowID(item) == window.id
            if isFocused { TaskActions.minimize(window: window, model: model) }
            else { TaskActions.activate(window: window, in: item, model: model) }
            return
        }

        guard item.isRunning else {
            services.thumbnails.dismiss()
            TaskActions.launch(item)
            return
        }
        if item.windows.count > 1 {
            if event.modifierFlags.contains(.control) {
                cycleWindows(item)                       // Ctrl+click cycles windows, as on Win10
            } else {
                services.thumbnails.toggleSticky(for: button)
            }
            return
        }
        services.thumbnails.dismiss()
        let showing = !item.isHidden && (!item.visibleWindows.isEmpty)
        if item.isActive && showing {
            TaskActions.minimizeOrHide(item, model: model)
        } else {
            TaskActions.activate(item, model: model)
        }
    }

    private func focusedWindowID(_ item: TaskItem) -> UInt32? {
        guard AX.isTrusted else { return nil }
        for pid in item.pids {
            if let w = AX.focusedWindow(of: pid), let id = AX.windowID(w) { return id }
        }
        return nil
    }

    private func cycleWindows(_ item: TaskItem) {
        let wins = item.windows
        guard !wins.isEmpty else { return }
        let current = item.isActive ? focusedWindowID(item) : nil
        let idx = current.flatMap { id in wins.firstIndex { $0.id == id } }.map { ($0 + 1) % wins.count } ?? 0
        TaskActions.activate(window: wins[idx], in: item, model: services.model)
    }

    func taskButtonMiddleClicked(_ button: TaskButton) {
        guard let item = services.model.item(forKey: button.slot.itemKey) else { return }
        services.thumbnails.dismiss()
        TaskActions.newWindow(item, model: services.model)
    }

    func taskButtonRightClicked(_ button: TaskButton, event: NSEvent) {
        guard let item = services.model.item(forKey: button.slot.itemKey) else { return }
        services.thumbnails.dismiss()
        FlyoutManager.shared.dismiss()
        let menu = JumpListMenu.make(item: item, window: button.slotWindow, services: services)
        NSMenu.popUpContextMenu(menu, with: event, for: button)
    }

    func taskButtonHoverChanged(_ button: TaskButton, hovering: Bool) {
        if hovering { services.thumbnails.hoverBegan(button) } else { services.thumbnails.hoverEnded(button) }
    }

    func taskButtonDragBegan(_ button: TaskButton) -> Bool {
        guard !services.settings.settings.locked else { return false }
        services.thumbnails.dismiss()
        return true
    }

    func taskButtonDragMoved(_ button: TaskButton, toX x: CGFloat) {
        content.strip.dragMoved(button, toX: x)
    }

    func taskButtonDragEnded(_ button: TaskButton) {
        let order = content.strip.dragEnded(button)
        services.model.applyVisibleOrder(order)
    }
}
