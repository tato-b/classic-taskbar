import AppKit
import TaskbarCore

/// What taskbar clicks do to apps and windows. Uses AX when trusted and falls back to
/// NSRunningApplication / NSWorkspace otherwise.
@MainActor
enum TaskActions {
    // MARK: Launch / activate

    static func launch(_ item: TaskItem, newInstance: Bool = false) {
        guard let url = appURL(for: item) else { NSSound.beep(); return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        config.createsNewApplicationInstance = newInstance
        NSWorkspace.shared.openApplication(at: url, configuration: config) { _, error in
            if let error { NSLog("ClassicTaskbar: launch failed for \(url.path): \(error.localizedDescription)") }
        }
    }

    static func appURL(for item: TaskItem) -> URL? {
        if let path = item.path, FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
        if let id = item.bundleID { return NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) }
        return nil
    }

    /// Brings the app forward the way the Dock does: unhide, restore a minimized window if
    /// nothing else is visible, then activate.
    static func activate(_ item: TaskItem, model: WindowModel) {
        guard item.isRunning else { launch(item); return }
        let apps = model.runningApps(for: item)
        for app in apps where app.isHidden { app.unhide() }

        // An app with no windows needs the Dock-style reopen event (below) to get a new one;
        // making it frontmost through AX would only change the menu bar.
        if AX.isTrusted && !item.windows.isEmpty {
            if item.visibleWindows.isEmpty, let w = item.windows.last(where: { $0.isMinimized }), let el = model.scan.element(for: w) {
                AX.raise(el)
            }
            let pid = apps.first(where: { app in item.windows.contains { $0.pid == app.processIdentifier } })?.processIdentifier
                ?? apps.first?.processIdentifier
            if let pid {
                if AX.setFrontmost(pid) {
                    if let focused = AX.focusedWindow(of: pid) { AX.raise(focused) }
                    return
                }
            }
        }
        // Without AX: LaunchServices activation (also reopens a window like a Dock click).
        if let url = appURL(for: item) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        } else {
            apps.first?.activate()
        }
    }

    /// Raises one exact window (thumbnail click or per-window button).
    static func activate(window: WindowInfo, in item: TaskItem, model: WindowModel) {
        let app = NSRunningApplication(processIdentifier: window.pid)
        if app?.isHidden == true { app?.unhide() }
        if AX.isTrusted, let el = model.scan.element(for: window) {
            AX.raise(el)
            AX.setFrontmost(window.pid)
            // Raise again after activation: some apps reorder their windows on activate.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { AX.raise(el) }
            return
        }
        // A window on another Space, or no AX: activating the app is the best we can do.
        activate(item, model: model)
    }

    // MARK: Minimize / hide

    /// Win10 "click the active button": minimize the focused window (AX) or hide the app.
    static func minimizeOrHide(_ item: TaskItem, model: WindowModel) {
        let apps = model.runningApps(for: item)
        if AX.isTrusted, let front = apps.first(where: { $0.isActive }) ?? apps.first,
           let focused = AX.focusedWindow(of: front.processIdentifier),
           AX.bool(focused, kAXMinimizedAttribute) == false,
           AX.minimize(focused) {
            return
        }
        // No AX, or the focused window can't be minimized (dialogs, panels): hide the app.
        for app in apps { app.hide() }
    }

    static func minimize(window: WindowInfo, model: WindowModel) {
        if AX.isTrusted, let el = model.scan.element(for: window), AX.minimize(el) {
            return
        } else {
            NSRunningApplication(processIdentifier: window.pid)?.hide()
        }
    }

    // MARK: Close / quit

    /// Closes one window via its close button. Returns false when that isn't possible.
    @discardableResult
    static func close(window: WindowInfo, model: WindowModel) -> Bool {
        guard AX.isTrusted, let el = model.scan.element(for: window) else { return false }
        let ok = AX.close(el)
        model.scheduleRefresh(delay: 0.3)
        return ok
    }

    /// "Close all windows": a normal quit, so the app can ask to save documents.
    static func quit(_ item: TaskItem, model: WindowModel) {
        for app in model.runningApps(for: item) { app.terminate() }
    }

    // MARK: New window

    /// Middle-click: a new window where possible. Running apps get Cmd+N (needs AX trust,
    /// since it posts a key event to that app); otherwise launch/activate.
    static func newWindow(_ item: TaskItem, model: WindowModel) {
        guard item.isRunning, let pid = item.pids.first else { launch(item); return }
        if item.bundleID == "com.apple.finder" {
            NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser)
            return
        }
        guard AX.isTrusted else { activate(item, model: model); return }
        AX.setFrontmost(pid)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            KeyPoster.post(keyCode: 45 /* N */, flags: .maskCommand, to: pid)
        }
    }
}

enum KeyPoster {
    /// Posts a key press directly to one process (requires Accessibility).
    static func post(keyCode: CGKeyCode, flags: CGEventFlags, to pid: pid_t) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.postToPid(pid)
        up.postToPid(pid)
    }

    /// Posts a key press to the whole session (used for the system lock shortcut).
    static func postSystem(keyCode: CGKeyCode, flags: CGEventFlags) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else { return }
        down.flags = flags
        up.flags = flags
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }
}
