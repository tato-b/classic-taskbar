import AppKit
import TaskbarCore

/// The Show Desktop sliver's behavior: hide every visible app (the taskbar is never hidden,
/// it isn't a regular app), then unhide exactly those apps on the next click. Activating or
/// unhiding something else in between resets it, as on Win10.
@MainActor
final class ShowDesktopController {
    private var state = ShowDesktopState()
    private var ignoreEventsUntil = Date.distantPast
    private static let finderID = "com.apple.finder"

    init() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.appEvent(note, unhide: false) }
        }
        ws.addObserver(forName: NSWorkspace.didUnhideApplicationNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated { self?.appEvent(note, unhide: true) }
        }
        ws.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            MainActor.assumeIsolated {
                if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
                    self?.state.appTerminated(app.processIdentifier)
                }
            }
        }
    }

    var isShowingDesktop: Bool { state.isShowingDesktop }

    func toggle() {
        FlyoutManager.shared.dismiss()
        let me = ProcessInfo.processInfo.processIdentifier
        let visible = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isHidden && $0.processIdentifier != me
        }
        // Hide Finder last so macOS doesn't bounce focus through it mid-way.
        let ordered = visible.filter { $0.bundleIdentifier != Self.finderID } + visible.filter { $0.bundleIdentifier == Self.finderID }
        let active = NSWorkspace.shared.frontmostApplication?.processIdentifier
        ignoreEventsUntil = Date().addingTimeInterval(0.8)
        switch state.toggle(visiblePIDs: ordered.map(\.processIdentifier), activePID: active) {
        case .none:
            break
        case .hide(let pids):
            for pid in pids { NSRunningApplication(processIdentifier: pid)?.hide() }
        case .restore(let pids, let reactivate):
            for pid in pids { NSRunningApplication(processIdentifier: pid)?.unhide() }
            if let pid = reactivate {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                    if AX.isTrusted { AX.setFrontmost(pid) } else { NSRunningApplication(processIdentifier: pid)?.activate() }
                }
            }
        }
    }

    private func appEvent(_ note: Notification, unhide: Bool) {
        guard state.isShowingDesktop, Date() > ignoreEventsUntil,
              let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
        // Finder takes focus when everything else hides; that alone isn't user activity.
        if !unhide && app.bundleIdentifier == Self.finderID { return }
        state.reset()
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
