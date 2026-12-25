import AppKit
import TaskbarCore

extension Notification.Name {
    static let taskbarItemsChanged = Notification.Name("ClassicTaskbar.itemsChanged")
}

/// The live list of taskbar items. Event-driven: NSWorkspace notifications and per-app AX
/// observers trigger a coalesced rescan. A slow fallback timer runs only while Accessibility
/// isn't granted (there's no other way to notice new windows then).
@MainActor
final class WindowModel {
    let settings: SettingsController
    private(set) var items: [TaskItem] = []
    private(set) var scan = WindowScanResult()
    private var sessionOrder: [String] = []
    private var observers: [pid_t: AppObserver] = [:]
    private var attaching = Set<pid_t>()
    private var pendingRefresh: DispatchWorkItem?
    private var pendingDeadline: DispatchTime?
    private var refreshInFlight = false
    private var refreshAgain = false
    private var fallbackTimer: Timer?
    private var axTrusted = AX.isTrusted
    private let scanQueue = DispatchQueue(label: "ClassicTaskbar.windowScan", qos: .userInitiated)

    init(settings: SettingsController) {
        self.settings = settings
    }

    func start() {
        AX.configureTimeout()
        let ws = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification, NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didUnhideApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
            NSWorkspace.didWakeNotification,
        ]
        for name in names {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                MainActor.assumeIsolated { self?.workspaceEvent(note) }
            }
        }
        NotificationCenter.default.addObserver(forName: .taskbarPinnedChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh(delay: 0) }
        }
        // Fires when any app's Accessibility permission changes, including ours.
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                MainActor.assumeIsolated { self?.accessibilityMaybeChanged() }
            }
        }
        syncObservers()
        updateFallbackTimer()
        scheduleRefresh(delay: 0)
    }

    // MARK: Events

    private func workspaceEvent(_ note: Notification) {
        let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
        switch note.name {
        case NSWorkspace.didLaunchApplicationNotification:
            if let app { attachObserver(app, retry: 2) }
        case NSWorkspace.didTerminateApplicationNotification:
            if let app { observers[app.processIdentifier] = nil }
        default:
            break
        }
        // Activation changes only the highlight, so refresh almost immediately.
        scheduleRefresh(delay: note.name == NSWorkspace.didActivateApplicationNotification ? 0.02 : 0.12)
    }

    func accessibilityMaybeChanged() {
        let now = AX.isTrusted
        guard now != axTrusted else { return }
        axTrusted = now
        observers.removeAll()
        syncObservers()
        updateFallbackTimer()
        scheduleRefresh(delay: 0)
        NotificationCenter.default.post(name: .taskbarPermissionsChanged, object: nil)
    }

    private func updateFallbackTimer() {
        fallbackTimer?.invalidate()
        fallbackTimer = nil
        guard !axTrusted else { return }
        fallbackTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRefresh(delay: 0) }
        }
        fallbackTimer?.tolerance = 1
    }

    private func syncObservers() {
        guard axTrusted else { return }
        for app in WindowScanner.regularApps() where observers[app.processIdentifier] == nil {
            attachObserver(app, retry: 0)
        }
    }

    /// Creating an observer talks to the target app, so it happens on the scan queue: a hung
    /// app must not freeze the bar. The observer itself delivers on the main run loop.
    private func attachObserver(_ app: NSRunningApplication, retry: Int) {
        guard axTrusted, app.activationPolicy == .regular else { return }
        let pid = app.processIdentifier
        guard observers[pid] == nil, !attaching.contains(pid) else { return }
        attaching.insert(pid)
        let onEvent: (String) -> Void = { [weak self] name in
            // Title changes can arrive many times a second; they only need a lazy refresh.
            let delay = name == kAXTitleChangedNotification as String ? 1.0 : 0.08
            MainActor.assumeIsolated { self?.scheduleRefresh(delay: delay) }
        }
        scanQueue.async { [weak self] in
            let obs = AppObserver(pid: pid, onEvent: onEvent)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.attaching.remove(pid)
                    guard self.axTrusted, !app.isTerminated else { return }
                    if let obs {
                        self.observers[pid] = obs
                        self.scheduleRefresh(delay: 0)
                    } else if retry > 0 {
                        // A freshly launched app may not answer AX yet.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                            MainActor.assumeIsolated { self?.attachObserver(app, retry: retry - 1) }
                        }
                    }
                }
            }
        }
    }

    // MARK: Refresh

    /// Coalesces refresh requests. A pending refresh is only ever moved earlier, never pushed
    /// back, so a stream of events (a terminal animating its title) can't starve it.
    func scheduleRefresh(delay: TimeInterval) {
        let deadline = DispatchTime.now() + delay
        if let pending = pendingDeadline, pending <= deadline { return }
        pendingRefresh?.cancel()
        pendingDeadline = deadline
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.pendingDeadline = nil
                self?.refresh()
            }
        }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: deadline, execute: work)
    }

    private func refresh() {
        if refreshInFlight { refreshAgain = true; return }
        refreshInFlight = true
        let apps = WindowScanner.regularApps()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let infos = apps.map { WindowScanner.info(for: $0, frontmostPID: frontPID) }
        let pids = infos.map(\.pid)
        let useAX = axTrusted
        let observerSnapshot = observers
        scanQueue.async { [weak self] in
            let result = WindowScanner.scan(regularPIDs: pids, useAX: useAX)
            if useAX { WindowModel.watchWindows(result, observers: observerSnapshot) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.apply(result, running: infos)
                    self.refreshInFlight = false
                    if self.refreshAgain {
                        self.refreshAgain = false
                        self.scheduleRefresh(delay: 0.05)
                    }
                }
            }
        }
    }

    private func apply(_ result: WindowScanResult, running: [RunningAppInfo]) {
        scan = result
        MinimizeAnimator.shared.windowsChanged(minimized: Set(result.windows.filter(\.isMinimized).map(\.id)))
        let pinnedKeys = Set(settings.pinned.map(\.key))
        var seen = Set<String>()
        let unpinned = running.map(\.key).filter { !pinnedKeys.contains($0) && seen.insert($0).inserted }
        sessionOrder = TaskOrder.updatedSessionOrder(sessionOrder, runningUnpinnedKeys: unpinned)
        let newItems = TaskListBuilder.build(pinned: settings.pinned, running: running, windows: result.windows, sessionOrder: sessionOrder)
        guard newItems != items else { return }
        items = newItems
        NotificationCenter.default.post(name: .taskbarItemsChanged, object: self)
    }

    /// Registers per-window notifications (close, retitle, minimize). Runs on the scan queue
    /// only, which also serializes access to each observer's watched-window set.
    nonisolated private static func watchWindows(_ result: WindowScanResult, observers: [pid_t: AppObserver]) {
        var live: [pid_t: Set<CGWindowID>] = [:]
        for w in result.windows where w.id != 0 {
            live[w.pid, default: []].insert(w.id)
            if let element = result.elementsByID[w.id] { observers[w.pid]?.watch(window: element, id: w.id) }
        }
        for (pid, obs) in observers { obs.forget(windowsNotIn: live[pid] ?? []) }
    }

    // MARK: Previews

    /// Synchronous scan without observers, for `--render-preview`.
    func loadSnapshotNow() {
        let running = currentRunning()
        apply(WindowScanner.scan(regularPIDs: running.map(\.pid), useAX: AX.isTrusted), running: running)
    }

    /// Made-up items for README screenshots (no real windows or titles).
    func loadDemo(items demo: [TaskItem], windows: [WindowInfo]) {
        var r = WindowScanResult()
        r.windows = windows
        scan = r
        items = demo
    }

    // MARK: Ordering

    /// Applies a drag-reorder: pinned order is saved, unpinned order kept for this session.
    func applyVisibleOrder(_ keys: [String]) {
        let split = TaskOrder.split(visibleOrder: keys, pinned: settings.pinned)
        sessionOrder = split.session + sessionOrder.filter { !split.session.contains($0) }
        if split.pinned != settings.pinned {
            settings.setPinned(split.pinned) // triggers a refresh through the notification
        } else {
            items = TaskListBuilder.build(pinned: settings.pinned, running: currentRunning(), windows: scan.windows, sessionOrder: sessionOrder)
            NotificationCenter.default.post(name: .taskbarItemsChanged, object: self)
        }
    }

    private func currentRunning() -> [RunningAppInfo] {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return WindowScanner.regularApps().map { WindowScanner.info(for: $0, frontmostPID: front) }
    }

    func item(forKey key: String) -> TaskItem? { items.first { $0.key == key } }

    func runningApps(for item: TaskItem) -> [NSRunningApplication] {
        item.pids.compactMap { NSRunningApplication(processIdentifier: $0) }
    }
}

/// One AXObserver per app, watching window lifecycle events. Created on the scan queue;
/// `watch`/`forget` are only called there, and callbacks arrive on the main run loop.
final class AppObserver: @unchecked Sendable {
    private let observer: AXObserver
    private let element: AXUIElement
    private let box: CallbackBox

    private final class CallbackBox {
        let onEvent: (String) -> Void
        init(_ f: @escaping (String) -> Void) { onEvent = f }
    }

    /// App-level events. Destroyed/title notifications are registered per window instead:
    /// on the app element they fire for every UI element, which is noisy in browsers.
    private static let notifications = [
        kAXWindowCreatedNotification, kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
        kAXApplicationHiddenNotification, kAXApplicationShownNotification,
    ]

    private static let windowNotifications = [
        kAXUIElementDestroyedNotification, kAXTitleChangedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
    ]

    init?(pid: pid_t, onEvent: @escaping (String) -> Void) {
        var obs: AXObserver?
        let callback: AXObserverCallback = { _, _, name, refcon in
            guard let refcon else { return }
            Unmanaged<CallbackBox>.fromOpaque(refcon).takeUnretainedValue().onEvent(name as String)
        }
        guard AXObserverCreate(pid, callback, &obs) == .success, let obs else { return nil }
        self.observer = obs
        self.element = AXUIElementCreateApplication(pid)
        self.box = CallbackBox(onEvent)
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        var any = false
        for n in Self.notifications {
            let err = AXObserverAddNotification(obs, element, n as CFString, refcon)
            if err == .success || err == .notificationAlreadyRegistered { any = true }
        }
        guard any else { return nil }
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
    }

    private var watchedWindows = Set<CGWindowID>()

    /// Window-level events (close, retitle) are delivered only when registered on the window.
    func watch(window: AXUIElement, id: CGWindowID) {
        guard watchedWindows.insert(id).inserted else { return }
        let refcon = Unmanaged.passUnretained(box).toOpaque()
        for n in Self.windowNotifications {
            AXObserverAddNotification(observer, window, n as CFString, refcon)
        }
    }

    func forget(windowsNotIn live: Set<CGWindowID>) {
        watchedWindows.formIntersection(live)
    }

    deinit {
        for n in Self.notifications { AXObserverRemoveNotification(observer, element, n as CFString) }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
    }
}
