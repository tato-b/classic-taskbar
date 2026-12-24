import AppKit

/// Click actions for tray items that hand off to macOS.
@MainActor
enum TrayActions {
    private static func openSettings(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:\(pane)") { NSWorkspace.shared.open(url) }
    }

    static func openNetworkSettings() { openSettings("com.apple.wifi-settings-extension") }
    static func openSoundSettings() { openSettings("com.apple.Sound-Settings.extension") }
    static func openBatterySettings() { openSettings("com.apple.Battery-Settings.extension") }
    static func openKeyboardSettings() { openSettings("com.apple.Keyboard-Settings.extension") }
    static func openDateTimeSettings() { openSettings("com.apple.Date-Time-Settings.extension") }
    static func openNotificationSettings() { openSettings("com.apple.Notifications-Settings.extension") }

    /// There is no public API to open Notification Center. With Accessibility trust we press
    /// the menu-bar clock (which opens it, even when the menu bar is made invisible);
    /// otherwise we fall back to the Notifications settings pane.
    static func openNotificationCenter() {
        if AX.isTrusted, pressMenuBarClock() { return }
        openNotificationSettings()
    }

    private static func pressMenuBarClock() -> Bool {
        guard let clock = menuBarClock() else { return false }
        return AX.perform(clock, kAXPressAction)
    }

    /// The Control Center clock item in the menu bar (found, never pressed, by `--dump-windows`).
    static func menuBarClock() -> AXUIElement? {
        guard let cc = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.controlcenter").first else { return nil }
        let app = AX.application(cc.processIdentifier)
        guard let bar: AXUIElement = AX.attribute(app, "AXExtrasMenuBar"),
              let children: [AXUIElement] = AX.attribute(bar, kAXChildrenAttribute) else { return nil }
        return children.first { child in
            let ident = AX.string(child, "AXIdentifier") ?? ""
            return ident == "com.apple.menuextra.clock" || ident.hasSuffix(".clock")
        }
    }

    static func openTaskView() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Mission Control.app"))
    }

    static func openActivityMonitor() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)
        }
    }
}
