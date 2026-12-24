import AppKit
import ApplicationServices

/// Thin helpers over the Accessibility API. Every call fails soft: without permission, or
/// with an unresponsive app, they return nil/false instead of throwing.
enum AX {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the system "grant Accessibility" prompt. Only called from a user click.
    @discardableResult
    static func requestTrust() -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Keeps a hung app from freezing the taskbar: every AX message gives up after this long.
    static func configureTimeout() {
        AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.4)
    }

    static func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    static func string(_ element: AXUIElement, _ name: String) -> String? { attribute(element, name) }
    static func bool(_ element: AXUIElement, _ name: String) -> Bool? { attribute(element, name) }

    static func point(_ element: AXUIElement, _ name: String) -> CGPoint? {
        guard let v: AXValue = axValue(element, name) else { return nil }
        var p = CGPoint.zero
        return AXValueGetValue(v, .cgPoint, &p) ? p : nil
    }

    static func size(_ element: AXUIElement, _ name: String) -> CGSize? {
        guard let v: AXValue = axValue(element, name) else { return nil }
        var s = CGSize.zero
        return AXValueGetValue(v, .cgSize, &s) ? s : nil
    }

    private static func axValue(_ element: AXUIElement, _ name: String) -> AXValue? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let v = value, CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        return (v as! AXValue)
    }

    @discardableResult
    static func set(_ element: AXUIElement, _ name: String, _ value: CFTypeRef) -> Bool {
        AXUIElementSetAttributeValue(element, name as CFString, value) == .success
    }

    @discardableResult
    static func perform(_ element: AXUIElement, _ action: String) -> Bool {
        AXUIElementPerformAction(element, action as CFString) == .success
    }

    static func application(_ pid: pid_t) -> AXUIElement { AXUIElementCreateApplication(pid) }

    /// The app's windows on the current Space plus its minimized windows; nil if the query failed.
    static func windows(of pid: pid_t) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(application(pid), kAXWindowsAttribute as CFString, &value)
        guard err == .success else { return nil }
        return (value as? [AXUIElement]) ?? []
    }

    // MARK: Window IDs

    private typealias GetWindowFn = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError

    /// `_AXUIElementGetWindow` maps an AX window to its CGWindowID. It is undocumented but has
    /// shipped in ApplicationServices for many years and needs no special entitlement or SIP
    /// change (Rectangle, AltTab and others rely on it). Looked up at runtime so a future
    /// removal degrades to title matching instead of a crash.
    private static let getWindowFn: GetWindowFn? = {
        let path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        guard let handle = dlopen(path, RTLD_LAZY), let sym = dlsym(handle, "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(sym, to: GetWindowFn.self)
    }()

    static var canMapWindowIDs: Bool { getWindowFn != nil }

    static func windowID(_ element: AXUIElement) -> CGWindowID? {
        guard let fn = getWindowFn else { return nil }
        var id: CGWindowID = 0
        return fn(element, &id) == .success && id != 0 ? id : nil
    }

    // MARK: Actions

    static func raise(_ window: AXUIElement) {
        if bool(window, kAXMinimizedAttribute) == true {
            set(window, kAXMinimizedAttribute, kCFBooleanFalse)
        }
        set(window, kAXMainAttribute, kCFBooleanTrue)
        perform(window, kAXRaiseAction)
    }

    @discardableResult
    static func setFrontmost(_ pid: pid_t) -> Bool {
        set(application(pid), kAXFrontmostAttribute, kCFBooleanTrue)
    }

    @discardableResult
    static func minimize(_ window: AXUIElement) -> Bool {
        set(window, kAXMinimizedAttribute, kCFBooleanTrue)
    }

    /// Presses the window's close button, the same as clicking the red traffic light.
    @discardableResult
    static func close(_ window: AXUIElement) -> Bool {
        guard let button: AXUIElement = attribute(window, kAXCloseButtonAttribute) else { return false }
        return perform(button, kAXPressAction)
    }

    static func focusedWindow(of pid: pid_t) -> AXUIElement? {
        attribute(application(pid), kAXFocusedWindowAttribute)
    }

    /// Reads one window into the merge record.
    static func record(_ window: AXUIElement, pid: pid_t) -> AXWindowRecordBox {
        let title = string(window, kAXTitleAttribute) ?? ""
        let subrole = string(window, kAXSubroleAttribute)
        let minimized = bool(window, kAXMinimizedAttribute) ?? false
        let origin = point(window, kAXPositionAttribute) ?? .zero
        let size = size(window, kAXSizeAttribute) ?? .zero
        return AXWindowRecordBox(element: window, id: windowID(window), pid: pid, title: title,
                                 subrole: subrole, minimized: minimized, frame: CGRect(origin: origin, size: size))
    }
}

/// An AX window read on the background queue, with its element kept for later actions.
struct AXWindowRecordBox: @unchecked Sendable {
    let element: AXUIElement
    let id: CGWindowID?
    let pid: pid_t
    let title: String
    let subrole: String?
    let minimized: Bool
    let frame: CGRect
}
