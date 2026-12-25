import AppKit
import TaskbarCore

/// Hover previews above taskbar buttons. Shows after a short hover, stays while the pointer
/// is over the button or the previews, and becomes "sticky" (until an outside click) when
/// opened by clicking a multi-window button.
@MainActor
final class ThumbnailController {
    private let model: WindowModel
    private let capturer = ThumbnailCapturer()
    private let panel = ThumbnailPanel()
    private weak var button: TaskButton?
    private var showWork: DispatchWorkItem?
    /// The button a pending (delayed) show is for, so a late exit from another button
    /// doesn't cancel it.
    private weak var pendingShowButton: TaskButton?
    private var hideWork: DispatchWorkItem?
    private(set) var sticky = false
    private var itemsObserver: NSObjectProtocol?

    static let showDelay: TimeInterval = 0.4
    static let hideDelay: TimeInterval = 0.35

    init(model: WindowModel) {
        self.model = model
        panel.onHover = { [weak self] inside in
            if inside { self?.cancelHide() } else { self?.scheduleHide() }
        }
        panel.onDismissed = { [weak self] in
            self?.sticky = false
            self?.button = nil
        }
        panel.onPress = { [weak self] window in
            if let self, window.isMinimized { TaskActions.prepare(window, model: self.model) }
        }
        panel.onActivate = { [weak self] window in self?.activate(window) }
        panel.onClose = { [weak self] window in self?.close(window) }
        itemsObserver = NotificationCenter.default.addObserver(forName: .taskbarItemsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.itemsChanged() }
        }
    }

    var isShowing: Bool { FlyoutManager.shared.isShowing(panel) }

    // MARK: Hover

    func hoverBegan(_ b: TaskButton) {
        cancelHide()
        // Don't pop previews over Start or another flyout.
        if let cur = FlyoutManager.shared.current, cur !== panel { return }
        guard !windows(for: b).isEmpty else {
            if isShowing && !sticky { FlyoutManager.shared.dismiss() }
            return
        }
        if isShowing && !sticky {
            show(for: b, sticky: false) // moving along the bar switches instantly, as in Win10
            return
        }
        guard !isShowing else { return }
        showWork?.cancel()
        pendingShowButton = b
        let work = DispatchWorkItem { [weak self, weak b] in
            MainActor.assumeIsolated {
                guard let self, let b, b.isHovered, !b.isDragging else { return }
                if let cur = FlyoutManager.shared.current, cur !== self.panel { return }
                self.show(for: b, sticky: false)
            }
        }
        showWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.showDelay, execute: work)
    }

    func hoverEnded(_ b: TaskButton) {
        if pendingShowButton === b || pendingShowButton == nil {
            showWork?.cancel()
            showWork = nil
            pendingShowButton = nil
        }
        if isShowing && !sticky && button === b { scheduleHide() }
    }

    private func scheduleHide() {
        guard !sticky else { return }
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.sticky, !self.panel.isPointerInside, self.button?.isHovered != true else { return }
                if self.isShowing { FlyoutManager.shared.dismiss() }
            }
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.hideDelay, execute: work)
    }

    private func cancelHide() {
        hideWork?.cancel()
        hideWork = nil
    }

    /// Click on a multi-window button: pin the previews open, or close them if already pinned.
    func toggleSticky(for b: TaskButton) {
        showWork?.cancel()
        if isShowing && sticky && button === b {
            FlyoutManager.shared.dismiss()
            return
        }
        show(for: b, sticky: true)
    }

    func dismiss() {
        showWork?.cancel()
        if isShowing { FlyoutManager.shared.dismiss() }
    }

    // MARK: Content

    /// The windows a button stands for, read from the model's current item (the button's own
    /// copy may be one refresh behind). Per-window buttons match by window ID.
    private func windows(for b: TaskButton) -> [WindowInfo] {
        guard let item = model.item(forKey: b.slot.itemKey) else { return [] }
        if case .window(let id, let title) = b.slot.kind {
            return item.windows.filter { id != 0 ? $0.id == id : $0.title == title }
        }
        return item.windows
    }

    private func show(for b: TaskButton, sticky: Bool) {
        guard let item = model.item(forKey: b.slot.itemKey), let screen = b.window?.screen else { return }
        let wins = windows(for: b)
        guard !wins.isEmpty else { return }
        self.button = b
        self.sticky = sticky
        panel.anchorView = b
        panel.configure(item: item, windows: wins, previews: capturer.isAvailable, screen: screen)
        panel.place(anchor: b.screenFrame, screen: screen)
        if !isShowing { FlyoutManager.shared.present(panel) }
        loadImages(for: wins, item: item, scale: screen.backingScaleFactor)
    }

    private func loadImages(for wins: [WindowInfo], item: TaskItem, scale: CGFloat) {
        guard capturer.isAvailable else { return }
        let token = panel.generation
        for w in wins where !w.isMinimized && w.id != 0 {
            let size = ThumbnailLayout.fit(w.bounds.size, maxWidth: ThumbnailPanel.imageSize.width, maxHeight: ThumbnailPanel.imageSize.height)
            if let img = capturer.cached(w.id) { panel.setImage(img, for: w.id); continue }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let img = await self.capturer.capture(windowID: w.id, pixelSize: CGSize(width: size.width * scale, height: size.height * scale))
                guard self.panel.generation == token, let img else { return }
                self.panel.setImage(img, for: w.id)
            }
        }
        capturer.purge()
    }

    private func itemsChanged() {
        guard isShowing else { return }
        // Run after the bars have rebuilt their buttons for this change (they observe the same
        // notification), so the anchor's existence and position are current.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.syncWithModel() }
        }
    }

    private func syncWithModel() {
        guard isShowing else { return }
        guard let b = button, b.superview != nil, let screen = b.window?.screen,
              let item = model.item(forKey: b.slot.itemKey) else {
            FlyoutManager.shared.dismiss() // the button or its app went away
            return
        }
        let wins = windows(for: b)
        if wins.isEmpty { FlyoutManager.shared.dismiss(); return }
        if wins.map(\.id) != panel.windowIDs {
            show(for: b, sticky: sticky)
        } else {
            panel.update(windows: wins, appName: item.name) // titles/minimized state, no recapture
            panel.place(anchor: b.screenFrame, screen: screen)
        }
    }

    // MARK: Actions

    private func activate(_ window: WindowInfo) {
        guard let item = model.items.first(where: { $0.pids.contains(window.pid) }) else { return }
        FlyoutManager.shared.dismiss()
        TaskActions.activate(window: window, in: item, model: model)
    }

    private func close(_ window: WindowInfo) {
        if !TaskActions.close(window: window, model: model) {
            NSSound.beep() // no Accessibility: can't press another app's close button
        }
    }
}
