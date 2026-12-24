import AppKit
import TaskbarCore

/// A Win10-style flyout: a dark, borderless, rectangular panel that sits on top of the bar.
/// Only the Start menu takes keyboard focus; the others never do.
class FlyoutPanel: NSPanel {
    let keyable: Bool
    let tintView = FillView(color: Theme.flyoutTint, borderColor: NSColor(calibratedWhite: 1, alpha: 0.08))
    /// Called after the panel closes for any reason.
    var onDismiss: (() -> Void)?
    /// Views (in bar windows) whose clicks should not auto-dismiss this flyout, so the
    /// anchor button can toggle it closed itself.
    weak var anchorView: NSView?

    init(size: NSSize, keyable: Bool = false) {
        self.keyable = keyable
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle, .fullScreenAuxiliary]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        appearance = Theme.darkAppearance
        becomesKeyOnlyIfNeeded = !keyable

        let blur = NSVisualEffectView(frame: NSRect(origin: .zero, size: size))
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.autoresizingMask = [.width, .height]
        tintView.frame = blur.bounds
        tintView.autoresizingMask = [.width, .height]
        blur.addSubview(tintView)
        contentView = blur
    }

    override var canBecomeKey: Bool { keyable }

    /// Cmd+Tab, Spotlight or Mission Control take focus without a click: close Start then too.
    override func resignKey() {
        super.resignKey()
        if keyable, FlyoutManager.shared.current === self {
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if FlyoutManager.shared.current === self, !self.isKeyWindow { FlyoutManager.shared.dismiss() }
            } }
        }
    }
    override var canBecomeMain: Bool { false }

    /// Content goes here.
    var body: NSView { tintView }

    override func cancelOperation(_ sender: Any?) { FlyoutManager.shared.dismiss() }

    /// Places the panel above the bar on `screen`, horizontally centered on `anchor` (screen
    /// coordinates) or left-aligned to `alignLeft`.
    func place(anchor: NSRect, screen: NSScreen, alignLeft: CGFloat? = nil) {
        let o = FlyoutPlacement.origin(anchorMidX: anchor.midX, size: frame.size, screenFrame: screen.frame,
                                       barHeight: AppInfo.barHeight, alignLeftTo: alignLeft)
        setFrameOrigin(o)
    }
}

/// Keeps at most one flyout open and closes it on outside clicks or Esc.
@MainActor
final class FlyoutManager {
    static let shared = FlyoutManager()
    private(set) var current: FlyoutPanel?
    private var globalMonitor: Any?
    private var localMonitor: Any?
    private var keyMonitor: Any?

    func isShowing(_ panel: FlyoutPanel?) -> Bool { panel != nil && current === panel && panel!.isVisible }

    func present(_ panel: FlyoutPanel) {
        if current !== panel { dismiss() }
        current = panel
        if panel.keyable {
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
        installMonitors()
    }

    func dismiss() {
        guard let p = current else { return }
        current = nil
        removeMonitors()
        p.orderOut(nil)
        p.onDismiss?()
    }

    private func installMonitors() {
        removeMonitors()
        // Clicks in other apps (global monitors for mouse events need no permission).
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { _ in
            MainActor.assumeIsolated { FlyoutManager.shared.dismiss() }
        }
        // Clicks in our own windows outside the flyout (except on its anchor, which toggles).
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { event in
            MainActor.assumeIsolated {
                let mgr = FlyoutManager.shared
                guard let panel = mgr.current else { return }
                if event.window === panel { return }
                if let w = event.window, w is FlyoutPanel, w.parent === panel { return }
                if let anchor = panel.anchorView, anchor.window === event.window {
                    let p = anchor.convert(event.locationInWindow, from: nil)
                    if anchor.bounds.contains(p) { return }
                }
                mgr.dismiss()
            }
            return event
        }
        // Esc while focus is elsewhere; only possible with Accessibility trust.
        if AX.isTrusted {
            keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { event in
                if event.keyCode == 53 { MainActor.assumeIsolated { FlyoutManager.shared.dismiss() } }
            }
        }
    }

    private func removeMonitors() {
        for m in [globalMonitor, localMonitor, keyMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(m) }
        globalMonitor = nil
        localMonitor = nil
        keyMonitor = nil
    }
}
