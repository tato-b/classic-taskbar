import AppKit

enum DisplayInfo {
    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    /// A stable identifier for a display across reboots and reconnects.
    static func uuid(for screen: NSScreen) -> String? {
        guard let id = displayID(for: screen),
              let cf = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else { return nil }
        return CFUUIDCreateString(nil, cf) as String
    }
}
