import AppKit
import TaskbarCore

/// The Show Desktop sliver's behavior: hide every app with something on the desktop, then unhide
/// exactly those apps on the next click, in the same order and with the same one in front.
@MainActor
final class ShowDesktopController {
    private var state = ShowDesktopState()
    private var ignoreUnhidesUntil = Date.distantPast
    private var isRestoring = false
    private static let finderID = "com.apple.finder"

    init() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                // Clicking the desktop activates Finder, which unhides it. That isn't the user
                // bringing Finder back, and it must not change what the next click does.
                guard let self, let app = Self.app(in: note), app.bundleIdentifier != Self.finderID,
                      Date() > self.ignoreUnhidesUntil else { return }
                self.state.appUnhidden(app.processIdentifier)
            }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                if let app = Self.app(in: note) { self?.state.appTerminated(app.processIdentifier) }
            }
        }
    }

    var isShowingDesktop: Bool { state.isShowingDesktop(openPIDs: visibleApps().open) }

    func toggle() {
        FlyoutManager.shared.dismiss()
        guard !isRestoring else { return } // a fraction of a second; see restore
        let apps = visibleApps()
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
        ignoreUnhidesUntil = Date().addingTimeInterval(0.8)
        switch state.toggle(visiblePIDs: apps.all, openPIDs: apps.open, activePID: active) {
        case .none:
            break
        case .hide(let pids):
            // Hide Finder last so macOS doesn't bounce focus through it mid-way.
            let running = pids.compactMap { NSRunningApplication(processIdentifier: $0) }
            for app in running where app.bundleIdentifier != Self.finderID { app.hide() }
            for app in running where app.bundleIdentifier == Self.finderID { app.hide() }
        case .restore(let pids, let reactivate):
            restore(pids, reactivate: reactivate)
        }
    }

    /// Apps reappear on their own time, so asking all at once shuffles which one ends up in
    /// front of which. A short pause between them keeps the order.
    private func restore(_ pids: [pid_t], reactivate: pid_t?) {
        isRestoring = true
        let step = 0.02
        for (i, pid) in pids.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + step * Double(i)) {
                NSRunningApplication(processIdentifier: pid)?.unhide()
            }
        }
        let done = step * Double(pids.count) + 0.1
        ignoreUnhidesUntil = Date().addingTimeInterval(done + 0.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + done) { [weak self] in
            if let pid = reactivate {
                if AX.isTrusted { AX.setFrontmost(pid) } else { NSRunningApplication(processIdentifier: pid)?.activate() }
            }
            self?.isRestoring = false
        }
    }

    /// The apps to hide, front to back, and which of them have a window on screen.
    /// Only regular apps: macOS refuses to hide menu bar apps, so their windows stay.
    private func visibleApps() -> (all: [pid_t], open: [pid_t]) {
        let raw = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var order: [pid_t] = []
        for w in raw.compactMap(CGWindowRecord.init(dictionary:)) where w.layer == 0 && w.alpha > 0 && !order.contains(w.pid) {
            order.append(w.pid)
        }
        let candidates = WindowScanner.regularApps().filter { app in
            // Without windows Finder is just the desktop: leave it as the app to land on.
            !app.isHidden && (app.bundleIdentifier != Self.finderID || order.contains(app.processIdentifier))
        }.map(\.processIdentifier)
        let open = order.filter(candidates.contains)
        return (open + candidates.filter { !order.contains($0) }, open)
    }

    private static func app(in note: Notification) -> NSRunningApplication? {
        note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    }
}

/// The ~5 px strip at the far right edge.
final class ShowDesktopView: HoverView {
    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            Theme.hover.setFill()
            bounds.fill()
        }
        NSColor(calibratedWhite: 1, alpha: 0.28).setFill()
        NSRect(x: 0, y: 6, width: 1, height: bounds.height - 12).fill()
    }
}
