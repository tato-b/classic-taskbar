import AppKit
import CoreGraphics

extension Notification.Name {
    static let taskbarPermissionsChanged = Notification.Name("ClassicTaskbar.permissionsChanged")
}

/// Checks (never silently requests) the two permissions the taskbar benefits from.
enum Permissions {
    /// Raise/minimize/close exact windows, minimized windows, window titles, middle-click,
    /// event-driven updates.
    static var accessibility: Bool { AX.isTrusted }

    /// Thumbnails and window titles of windows on other Spaces.
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }

    static var allGranted: Bool { accessibility && screenRecording }

    static let accessibilitySettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    static let screenRecordingSettingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!

    static func openAccessibilitySettings() { NSWorkspace.shared.open(accessibilitySettingsURL) }
    static func openScreenRecordingSettings() { NSWorkspace.shared.open(screenRecordingSettingsURL) }

    /// Shows the system prompt for Screen Recording. Only called from a user click.
    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
    }

    static func summary() -> String {
        "Accessibility: \(accessibility ? "granted" : "not granted"), Screen Recording: \(screenRecording ? "granted" : "not granted")"
    }
}
