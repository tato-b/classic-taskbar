import AppKit
import ScreenCaptureKit
import TaskbarCore

/// Makes windows shrink into their taskbar button and grow back out of it.
///
/// macOS always aims its own minimize animation at the Dock and offers no way to change that.
/// So a click on the taskbar covers the screen for a moment with a picture of itself without
/// the window, moves a picture of the window over that, and lets macOS minimize the real window
/// underneath. The real window is never moved or changed in any other way, so whatever goes
/// wrong here, it ends up minimized or restored as usual.
///
/// Whenever something is missing, the click simply does what it does without the animation.
@MainActor
final class MinimizeAnimator {
    static let shared = MinimizeAnimator()

    /// What the animator needs from the outside; tests replace it.
    struct Environment {
        var isEnabled: () -> Bool = { false }
        var accessibility: () -> Bool = { Permissions.accessibility }
        var screenRecording: () -> Bool = { Permissions.screenRecording }
        var reduceMotion: () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        /// The button of a window on one display, in screen coordinates.
        var buttonFrame: (_ window: CGWindowID, _ pid: pid_t, _ screen: NSScreen) -> NSRect? = { _, _, _ in nil }
        var content: () async throws -> SCShareableContent = {
            try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        }
        var backgroundFilter: (SCDisplay, SCShareableContent, _ without: [SCWindow]) -> SCContentFilter = { display, _, without in
            SCContentFilter(display: display, excludingWindows: without)
        }
    }
    var environment = Environment()

    struct Window {
        let id: CGWindowID
        let pid: pid_t
        /// The app's other normal windows. What's neither one of these nor the window itself
        /// (a sheet, a popover) belongs to the window and disappears with it.
        var siblings: Set<CGWindowID> = []
    }

    private enum Direction { case minimize, restore }

    /// A picture of a window, and where it was in CoreGraphics' global coordinates.
    private struct WindowPicture {
        let image: CGImage
        let frame: CGRect
    }

    private struct Pictures {
        var backgrounds: [CGDirectDisplayID: CGImage]
        var window: WindowPicture
    }

    private final class Preparation {
        let window: Window, direction: Direction, startedAt = Date()
        var isDone = false
        var pictures: Pictures?
        var onDone: (() -> Void)?
        init(window: Window, direction: Direction) { self.window = window; self.direction = direction }
    }

    private final class Run {
        let window: Window, direction: Direction
        let reverse: () -> Void
        var isReversed = false
        var action: (() -> Bool)?
        var covers: [CoverPanel] = []
        var startedAt = Date()
        var lastBounds: CGRect?
        var steadyPolls = 0
        init(window: Window, direction: Direction, action: @escaping () -> Bool, reverse: @escaping () -> Void) {
            self.window = window; self.direction = direction; self.action = action; self.reverse = reverse
        }
    }

    private var preparation: Preparation?
    private var run: Run?
    private var shelf = PictureShelf<WindowPicture>(capacity: 8)

    private init() {
        // The covers match one arrangement of displays and one Space.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { MinimizeAnimator.shared.abort() }
        }
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.screensDidSleepNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { MinimizeAnimator.shared.abort() }
            }
        }
    }

    // MARK: Entry points

    /// Call on mouse-down, so that the pictures are ready by the time the button is released.
    func prepareToMinimize(_ window: Window) { prepare(window, .minimize) }
    func prepareToRestore(_ window: Window) { prepare(window, .restore) }

    /// Runs `action`, which minimizes the window and returns false if that failed, animated if
    /// possible. `reverse` is what another click on the button meanwhile should lead to.
    func minimize(_ window: Window, isFullScreen: Bool, action: @escaping () -> Bool, reverse: @escaping () -> Void) {
        start(window, .minimize, blocked: isFullScreen, action: action, reverse: reverse)
    }

    /// Runs `action`, which brings the window back, animated if possible. `frame` is where the
    /// window will appear.
    func restore(_ window: Window, frame: CGRect?, action: @escaping () -> Void, reverse: @escaping () -> Void) {
        // Displays or the window itself may have changed size since the picture was taken.
        let fits = shelf.picture(for: window.id).map { p in frame.map { MinimizeAnimation.sameFrame($0, p.frame) } ?? false } ?? false
        start(window, .restore, blocked: !fits, action: { action(); return true }, reverse: reverse)
    }

    /// A click on the button of a window that is still being animated: true if it was taken care
    /// of. The opposite happens as soon as the current animation ends; one more click undoes that.
    func reverse(_ id: CGWindowID) -> Bool {
        guard let run, run.window.id == id, id != 0 else { return false }
        run.isReversed.toggle()
        return true
    }

    /// Drops the pictures of windows that aren't minimized anymore.
    func windowsChanged(minimized: Set<CGWindowID>) {
        if environment.isEnabled() { shelf.keepOnly(minimized: minimized) } else { shelf.removeAll() }
    }

    var keptPictures: Int { shelf.ids.count }
    var isRunning: Bool { run != nil }

    // MARK: Pictures

    private func prepare(_ window: Window, _ direction: Direction) {
        guard run == nil, window.id != 0, allowed(window, direction, blocked: false) else { return }
        if direction == .restore && shelf.picture(for: window.id) == nil { return }
        let p = Preparation(window: window, direction: direction)
        preparation = p
        Task { @MainActor [weak self] in
            p.pictures = await self?.takePictures(window, direction)
            p.isDone = true
            p.onDone?()
            p.onDone = nil
        }
        // Not used (the press turned into a drag): don't hold on to the pictures.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { if self?.preparation === p { self?.preparation = nil } }
        }
    }

    private func allowed(_ window: Window, _ direction: Direction, blocked: Bool) -> Bool {
        var c = MinimizeAnimation.Conditions()
        c.enabled = environment.isEnabled()
        c.accessibility = environment.accessibility()
        c.screenRecording = environment.screenRecording()
        c.reduceMotion = environment.reduceMotion()
        c.fullScreen = blocked
        c.reachable = direction == .minimize ? Self.visibleBounds(window.id) != nil
            : NSRunningApplication(processIdentifier: window.pid)?.isHidden == false
        return c.allow
    }

    private func takePictures(_ window: Window, _ direction: Direction) async -> Pictures? {
        let shelved = shelf.picture(for: window.id)
        let screens = NSScreen.screens.compactMap { s in DisplayInfo.displayID(for: s).map { (id: $0, screen: s) } }
        guard let content = try? await environment.content() else { return nil }

        // Whatever is above the cover stays visible as it is (the taskbar, the menu bar, a menu
        // that is just closing), so it must not be in the picture as well.
        let target = content.windows.first { $0.windowID == window.id }
        let without = content.windows.filter { w in
            w.windowID == window.id || w.windowLayer >= CoverPanel.coverLevel.rawValue
                || (w.owningApplication?.processID == window.pid && !window.siblings.contains(w.windowID)
                    && target?.frame.insetBy(dx: -4, dy: -4).contains(w.frame) == true)
        }

        var jobs: [(display: CGDirectDisplayID?, filter: SCContentFilter, config: SCStreamConfiguration)] = []
        for s in screens {
            guard let display = content.displays.first(where: { $0.displayID == s.id }) else { return nil }
            let config = Self.config(s.screen.frame.size, scale: s.screen.backingScaleFactor)
            config.sourceRect = CGRect(origin: .zero, size: s.screen.frame.size) // or macOS may crop to what it finds
            jobs.append((s.id, environment.backgroundFilter(display, content, without), config))
        }

        if direction == .minimize {
            guard let target, let home = screens.max(by: { Self.overlap($0.screen, target.frame) < Self.overlap($1.screen, target.frame) }) else { return nil }
            let config = Self.config(target.frame.size, scale: home.screen.backingScaleFactor)
            config.ignoreShadowsSingleWindow = true
            jobs.append((nil, SCContentFilter(desktopIndependentWindow: target), config))
        }

        let tasks = jobs.map { job in
            Task { try? await SCScreenshotManager.captureImage(contentFilter: job.filter, configuration: job.config) }
        }
        var backgrounds: [CGDirectDisplayID: CGImage] = [:], windowImage: CGImage?
        for (job, task) in zip(jobs, tasks) {
            guard let image = await task.value else { return nil }
            if let id = job.display { backgrounds[id] = image } else { windowImage = image }
        }
        if let windowImage, let target {
            return Pictures(backgrounds: backgrounds, window: WindowPicture(image: windowImage, frame: target.frame))
        }
        return shelved.map { Pictures(backgrounds: backgrounds, window: $0) }
    }

    private static func config(_ size: CGSize, scale: CGFloat) -> SCStreamConfiguration {
        let c = SCStreamConfiguration()
        c.width = max(2, Int(size.width * scale))
        c.height = max(2, Int(size.height * scale))
        c.showsCursor = false
        return c
    }

    // MARK: Animation

    private func start(_ window: Window, _ direction: Direction, blocked: Bool, action: @escaping () -> Bool, reverse: @escaping () -> Void) {
        if run != nil { abort() } // another window was clicked meanwhile: just get out of the way
        guard window.id != 0, allowed(window, direction, blocked: blocked) else { _ = action(); return }
        let current = Run(window: window, direction: direction, action: action, reverse: reverse)

        let isFresh = preparation.map {
            $0.window.id == window.id && $0.direction == direction
                && Date().timeIntervalSince($0.startedAt) < MinimizeAnimation.maxPictureAge
        } ?? false
        if !isFresh {
            preparation = nil
            prepare(window, direction)
        }
        guard let p = preparation else { _ = action(); return }
        run = current
        let proceed = { [weak self] in
            guard let self, self.run === current, current.action != nil, current.covers.isEmpty else { return }
            self.preparation = nil
            if let pictures = p.pictures, self.show(pictures, current) { return }
            self.finish(current, animated: false)
        }
        if p.isDone { proceed(); return }
        p.onDone = proceed
        DispatchQueue.main.asyncAfter(deadline: .now() + MinimizeAnimation.maxWait) { MainActor.assumeIsolated(proceed) }
    }

    /// Puts the cover up and starts moving. False if things changed since the pictures were taken.
    private func show(_ pictures: Pictures, _ current: Run) -> Bool {
        let screens = NSScreen.screens
        let frame = pictures.window.frame
        guard pictures.backgrounds.count == screens.count,
              let home = screens.max(by: { Self.overlap($0, frame) < Self.overlap($1, frame) }), Self.overlap(home, frame) > 0,
              let button = environment.buttonFrame(current.window.id, current.window.pid, home), !button.isEmpty else { return false }
        if current.direction == .minimize {
            guard let bounds = Self.visibleBounds(current.window.id), MinimizeAnimation.sameFrame(bounds, frame) else { return false }
        }
        let opened = Self.flip(frame)
        let closed = MinimizeAnimation.target(window: opened, button: button)
        var covers: [CoverPanel] = []
        for screen in screens {
            guard let id = DisplayInfo.displayID(for: screen), let background = pictures.backgrounds[id] else { return false }
            covers.append(CoverPanel(screen: screen, background: background, window: pictures.window.image))
        }

        current.covers = covers
        current.startedAt = Date()
        let minimizing = current.direction == .minimize
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for c in covers {
            c.animate(from: minimizing ? opened : closed, to: minimizing ? closed : opened, minimizing: minimizing)
            c.orderFrontRegardless()
        }
        CATransaction.commit()
        CATransaction.flush()

        // Give the cover a frame to appear; macOS takes about 50 ms before the window moves.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.run === current, let action = current.action else { return }
                current.action = nil
                guard action() else { self.finish(current, animated: false); return }
                if minimizing { self.shelf.save(pictures.window, for: current.window.id) } else { self.shelf.remove(current.window.id) }
                self.poll(current)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + MinimizeAnimation.timeout) { [weak self] in
            MainActor.assumeIsolated { self?.finish(current, animated: true) }
        }
        return true
    }

    /// Waits until macOS is done with the real window, then takes the cover away.
    private func poll(_ current: Run) {
        guard run === current else { return }
        let bounds = Self.visibleBounds(current.window.id)
        let isDone: Bool
        if current.direction == .minimize {
            isDone = bounds == nil
        } else {
            current.steadyPolls = bounds != nil && bounds == current.lastBounds ? current.steadyPolls + 1 : 0
            current.lastBounds = bounds
            isDone = current.steadyPolls >= 3 || !Self.exists(current.window.id)
        }
        if isDone && Date().timeIntervalSince(current.startedAt) >= MinimizeAnimation.duration {
            finish(current, animated: true)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.012) { [weak self] in
            MainActor.assumeIsolated { self?.poll(current) }
        }
    }

    /// Ends a run in any state. The click's own action always happens, exactly once.
    private func finish(_ current: Run, animated: Bool) {
        guard run === current else { return }
        run = nil
        // Fading out hides the difference between the picture and what the window shows by now.
        for c in current.covers { c.remove(fade: animated ? 0.1 : 0) }
        current.covers = []
        if let action = current.action {
            current.action = nil
            _ = action()
        }
        if current.isReversed { DispatchQueue.main.async { MainActor.assumeIsolated(current.reverse) } }
    }

    private func abort() {
        preparation = nil
        if let run { finish(run, animated: false) }
    }

    // MARK: Helpers

    /// The window's bounds if it's on screen now, following macOS's own animation.
    static func visibleBounds(_ id: CGWindowID) -> CGRect? {
        info(id).flatMap { $0.isOnScreen ? $0.bounds : nil }
    }

    private static func exists(_ id: CGWindowID) -> Bool { info(id) != nil }

    private static func info(_ id: CGWindowID) -> CGWindowRecord? {
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]]
        return list?.first.flatMap(CGWindowRecord.init(dictionary:))
    }

    /// Between CoreGraphics' coordinates (from the top) and AppKit's (from the bottom).
    static func flip(_ r: CGRect) -> CGRect {
        CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.height ?? 0) - r.maxY, width: r.width, height: r.height)
    }

    private static func overlap(_ screen: NSScreen, _ cgFrame: CGRect) -> CGFloat {
        let i = screen.frame.intersection(flip(cgFrame))
        return i.isNull ? 0 : i.width * i.height
    }
}

/// Covers one display with a picture of it and moves a window's picture across. Clicks go
/// through it, and it disappears on its own even if the app hangs.
private final class CoverPanel: NSPanel {
    /// Above normal and floating windows and the Dock, below the menu bar and the taskbar.
    static let coverLevel = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
    private static let shadowOpacity: Float = 0.45
    private let windowLayer = CALayer()

    init(screen: NSScreen, background: CGImage, window: CGImage) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = Self.coverLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)
        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        let root = CALayer()
        view.layer = root
        view.wantsLayer = true
        contentView = view
        let picture = CALayer()
        picture.frame = view.bounds
        picture.contents = background
        root.addSublayer(picture)
        windowLayer.contents = window
        windowLayer.minificationFilter = .trilinear
        // Close to the shadow macOS gives the front window; the picture comes without it.
        windowLayer.shadowOpacity = Self.shadowOpacity
        windowLayer.shadowRadius = 18
        windowLayer.shadowOffset = CGSize(width: 0, height: -10)
        root.addSublayer(windowLayer)
        root.masksToBounds = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Frames are in screen coordinates.
    func animate(from: CGRect, to: CGRect, minimizing: Bool) {
        let a = from.offsetBy(dx: -frame.minX, dy: -frame.minY), b = to.offsetBy(dx: -frame.minX, dy: -frame.minY)
        windowLayer.frame = b
        windowLayer.opacity = minimizing ? 0 : 1
        let position = CABasicAnimation(keyPath: "position")
        position.fromValue = CGPoint(x: a.midX, y: a.midY)
        let bounds = CABasicAnimation(keyPath: "bounds")
        bounds.fromValue = CGRect(origin: .zero, size: a.size)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = minimizing ? [1, 1, 0] : [0, 1, 1]
        fade.keyTimes = minimizing ? [0, 0.75, 1] : [0, 0.2, 1]
        let shadow = CABasicAnimation(keyPath: "shadowOpacity")
        shadow.fromValue = minimizing ? Self.shadowOpacity : 0
        shadow.toValue = minimizing ? 0 : Self.shadowOpacity
        let group = CAAnimationGroup()
        group.animations = [position, bounds, fade, shadow]
        group.duration = MinimizeAnimation.duration
        group.timingFunction = CAMediaTimingFunction(name: minimizing ? .easeInEaseOut : .easeOut)
        windowLayer.add(group, forKey: "move")

        // The cover is really transparent, and only this animation, which runs outside the app,
        // makes it visible. When its time is up the cover is gone, no matter what the app does.
        guard let root = contentView?.layer else { return }
        root.opacity = 0
        let visible = CABasicAnimation(keyPath: "opacity")
        visible.fromValue = 1
        visible.toValue = 1
        visible.duration = MinimizeAnimation.timeout + 0.2
        root.add(visible, forKey: "visible")
    }

    func remove(fade: TimeInterval) {
        guard fade > 0, let root = contentView?.layer else { orderOut(nil); return }
        let out = CABasicAnimation(keyPath: "opacity")
        out.fromValue = root.presentation()?.opacity ?? 1
        out.toValue = 0
        out.duration = fade
        CATransaction.begin()
        root.add(out, forKey: "visible")
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + fade + 0.02) { MainActor.assumeIsolated { self.orderOut(nil) } }
    }
}
