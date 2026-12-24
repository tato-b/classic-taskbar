import AppKit
import TaskbarCore

/// The notification area: overflow chevron, network, volume, battery, input language,
/// two-line clock and the notifications button, laid out left to right.
@MainActor
final class TrayView: NSView {
    private let services: AppServices
    private let chevron = GlyphButton(symbol: "chevron.up", size: 11, tooltip: "Show hidden icons")
    private let network = GlyphButton(symbol: "wifi", size: 15)
    private let volume = GlyphButton(symbol: "speaker.wave.2.fill", size: 14)
    private let battery = GlyphButton(symbol: "battery.100", size: 17)
    private let input = TextButton()
    private let clock = TextButton()
    private let notifications = GlyphButton(symbol: "text.bubble", size: 15, tooltip: "Notifications")
    private var observers: [NSObjectProtocol] = []

    init(services: AppServices) {
        self.services = services
        super.init(frame: .zero)
        input.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        input.secondaryFont = NSFont.systemFont(ofSize: 9, weight: .regular)
        clock.font = Theme.clockFont
        clock.secondaryFont = Theme.clockFont
        for v in [chevron, network, volume, battery, input, clock, notifications] as [HoverView] { addSubview(v) }

        chevron.onClick = { [weak self] _ in self?.showOverflowMenu() }
        network.onClick = { _ in TrayActions.openNetworkSettings() }
        volume.onClick = { [weak self] _ in self?.toggleVolumeFlyout() }
        volume.onScroll = { [weak self] e in self?.services.tray.scrollVolume(e) }
        volume.onMiddleClick = { [weak self] _ in self?.services.tray.toggleMute() }
        battery.onClick = { [weak self] _ in self?.toggleBatteryFlyout() }
        input.onClick = { [weak self] _ in self?.showInputMenu() }
        input.onScroll = { [weak self] e in self?.cycleInput(e) }
        clock.onClick = { [weak self] _ in self?.toggleCalendar() }
        notifications.onClick = { _ in TrayActions.openNotificationCenter() }

        let nc = NotificationCenter.default
        for name in [Notification.Name.taskbarTrayChanged, .taskbarClockTick, .taskbarSettingsChanged] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            })
        }
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var hiddenKinds: Set<TrayItemKind> { Set(services.settings.settings.hiddenTrayItems) }

    /// Visible items in order, with their widths.
    private var visibleItems: [(HoverView, CGFloat)] {
        let h = hiddenKinds
        var list: [(HoverView, CGFloat)] = []
        if !h.isEmpty { list.append((chevron, 24)) }
        if !h.contains(.network) { list.append((network, 30)) }
        if !h.contains(.volume) { list.append((volume, 30)) }
        if !h.contains(.battery), services.tray.batteryState != nil { list.append((battery, 32)) }
        if !h.contains(.input) { list.append((input, max(36, input.preferredWidth(padding: 6)))) }
        list.append((clock, max(64, clock.preferredWidth(padding: 8))))
        if !h.contains(.notifications) { list.append((notifications, 40)) }
        return list
    }

    var preferredWidth: CGFloat { visibleItems.reduce(0) { $0 + $1.1 } }

    override func layout() {
        super.layout()
        let shown = visibleItems
        let shownSet = Set(shown.map { ObjectIdentifier($0.0) })
        for v in subviews { v.isHidden = !shownSet.contains(ObjectIdentifier(v)) }
        var x: CGFloat = 0
        for (v, w) in shown {
            v.frame = NSRect(x: x, y: 0, width: w, height: bounds.height)
            x += w
        }
    }

    func refresh() {
        let tray = services.tray
        // Network
        let kind = tray.network.kind
        if kind == .wifi {
            network.image = NSImage.glyph("wifi", size: 15, variableValue: NetworkLogic.signalFraction(rssi: tray.wifiRSSI))
        } else {
            network.image = NSImage.glyph(NetworkLogic.symbolName(kind: kind), size: 15)
        }
        network.toolTip = NetworkLogic.tooltip(kind: kind, interfaceName: tray.network.interfaceName)
        // Volume
        if let v = tray.volume {
            volume.image = NSImage.glyph(VolumeMath.symbolName(volume: v.volume, muted: v.muted), size: 14)
            volume.toolTip = VolumeMath.tooltip(volume: v.volume, muted: v.muted, deviceName: v.deviceName)
        } else {
            volume.image = NSImage.glyph("speaker.slash", size: 14)
            volume.toolTip = "No audio output device is installed"
        }
        // Battery
        if let b = tray.batteryState {
            battery.image = NSImage.glyph(b.symbolName, size: 17)
            battery.toolTip = b.tooltip
        }
        // Input language
        if let cur = tray.inputSource {
            let secondary = InputSourceLabel.secondary(for: cur, among: tray.enabledInputs)
            input.lines = [InputSourceLabel.primary(for: cur)] + (secondary.map { [$0] } ?? [])
            input.toolTip = cur.name + "\nTo switch input method, click here."
        }
        // Clock
        let lines = ClockFormat.lines(for: Date(), style: services.settings.settings.clockStyle)
        clock.lines = [lines.time, lines.date]
        let long = DateFormatter()
        long.dateStyle = .full
        long.timeStyle = .none
        clock.toolTip = long.string(from: Date())

        needsLayout = true
        superview?.needsLayout = true
    }

    // MARK: Flyouts and menus

    private var screen: NSScreen? { window?.screen }

    private func toggleVolumeFlyout() {
        guard let screen else { return }
        services.flyouts.toggleVolume(anchor: volume, screen: screen)
    }

    private func toggleBatteryFlyout() {
        guard let screen else { return }
        services.flyouts.toggleBattery(anchor: battery, screen: screen)
    }

    private func toggleCalendar() {
        guard let screen else { return }
        clock.isLit = true
        services.flyouts.toggleCalendar(anchor: clock, screen: screen) { [weak self] in self?.clock.isLit = false }
    }

    private func showInputMenu() {
        FlyoutManager.shared.dismiss()
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        let current = services.tray.inputSource?.id
        for src in services.tray.enabledInputs {
            let label = InputSourceLabel.primary(for: src)
            let item = NSMenuItem(title: "\(label)    \(src.name)", action: #selector(selectInput(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = src.id
            item.state = src.id == current ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let prefs = NSMenuItem(title: "Language preferences…", action: #selector(openKeyboardSettings), keyEquivalent: "")
        prefs.target = self
        menu.addItem(prefs)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: input.bounds.height + 4), in: input)
    }

    @objc private func selectInput(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { services.tray.selectInput(id: id) }
    }

    @objc private func openKeyboardSettings() { TrayActions.openKeyboardSettings() }

    private func cycleInput(_ event: NSEvent) {
        guard abs(event.scrollingDeltaY) > 0.5, !event.hasPreciseScrollingDeltas || abs(event.scrollingDeltaY) > 4,
              let cur = services.tray.inputSource,
              let next = InputSourceLabel.next(after: cur.id, in: services.tray.enabledInputs) else { return }
        services.tray.selectInput(id: next.id)
    }

    private func showOverflowMenu() {
        FlyoutManager.shared.dismiss()
        let tray = services.tray
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        func add(_ title: String, _ symbol: String, _ action: @escaping () -> Void) {
            let item = ClosureMenuItem(title: title, action: action)
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            menu.addItem(item)
        }
        for kind in services.settings.settings.hiddenTrayItems {
            switch kind {
            case .network:
                add(NetworkLogic.tooltip(kind: tray.network.kind, interfaceName: tray.network.interfaceName).components(separatedBy: "\n").first ?? "Network",
                    NetworkLogic.symbolName(kind: tray.network.kind)) { TrayActions.openNetworkSettings() }
            case .volume:
                if let v = tray.volume {
                    add(VolumeMath.tooltip(volume: v.volume, muted: v.muted, deviceName: v.deviceName),
                        VolumeMath.symbolName(volume: v.volume, muted: v.muted)) { [weak self] in self?.services.tray.toggleMute() }
                }
            case .battery:
                if let b = tray.batteryState {
                    add(b.tooltip.components(separatedBy: "\n").first ?? "", b.symbolName) { TrayActions.openBatterySettings() }
                }
            case .input:
                add("Input: \(tray.inputSource?.name ?? "?")", "keyboard") { [weak self] in
                    guard let self, let cur = tray.inputSource, let next = InputSourceLabel.next(after: cur.id, in: tray.enabledInputs) else { return }
                    self.services.tray.selectInput(id: next.id)
                }
            case .notifications:
                add("Notifications", "text.bubble") { TrayActions.openNotificationCenter() }
            }
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: "Taskbar settings…") { [weak self] in self?.services.showSettings() })
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: chevron.bounds.height + 4), in: chevron)
    }
}

/// NSMenuItem that runs a closure, to keep menu code short.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, keyEquivalent: String = "", action handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: keyEquivalent)
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func fire() { handler() }
}
