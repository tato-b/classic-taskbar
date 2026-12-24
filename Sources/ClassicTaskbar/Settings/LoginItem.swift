import Foundation
import ServiceManagement

/// Launch at login through SMAppService. Off by default; only changed when the user flips
/// the switch in Taskbar settings.
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static var isEnabled: Bool { status == .enabled }

    static var statusText: String {
        switch status {
        case .enabled: return "On"
        case .notRegistered: return "Off"
        case .requiresApproval: return "Waiting for approval in System Settings › General › Login Items"
        case .notFound: return "Unavailable (run the app from its .app bundle)"
        @unknown default: return "Unknown"
        }
    }

    /// Returns an error message, or nil on success.
    static func set(_ enabled: Bool) -> String? {
        do {
            if enabled {
                guard status != .enabled else { return nil }
                try SMAppService.mainApp.register()
            } else {
                guard status == .enabled || status == .requiresApproval else { return nil }
                try SMAppService.mainApp.unregister()
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
