import AppKit
import CoreBluetooth
import IOBluetooth

/// Bluetooth state and paired devices through IOBluetooth (public API).
///
/// Turning the radio on or off has no public API. We look up
/// `IOBluetoothPreferenceGetControllerPowerState` / `...SetControllerPowerState` at runtime
/// (the same calls the `blueutil` tool uses); if they are missing, the menu offers
/// Bluetooth settings instead. Neither needs SIP changes.
///
/// macOS asks for Bluetooth permission the first time we touch IOBluetooth, so the icon
/// only reads state once access is granted, and the first read happens on a click.
@MainActor
enum BluetoothService {
    struct Device {
        let name: String
        let connected: Bool
        let device: IOBluetoothDevice
    }

    /// Bluetooth access already granted, so reading state will not show a prompt.
    static var isAuthorized: Bool { CBManager.authorization == .allowedAlways }
    static var isDenied: Bool {
        let a = CBManager.authorization
        return a == .denied || a == .restricted
    }

    private typealias GetPower = @convention(c) () -> Int32
    private typealias SetPower = @convention(c) (Int32) -> Void
    private static let framework = dlopen("/System/Library/Frameworks/IOBluetooth.framework/IOBluetooth", RTLD_LAZY)

    private static let getPower: GetPower? = {
        guard let framework, let sym = dlsym(framework, "IOBluetoothPreferenceGetControllerPowerState") else { return nil }
        return unsafeBitCast(sym, to: GetPower.self)
    }()

    private static let setPower: SetPower? = {
        guard let framework, let sym = dlsym(framework, "IOBluetoothPreferenceSetControllerPowerState") else { return nil }
        return unsafeBitCast(sym, to: SetPower.self)
    }()

    /// nil when unknown (no controller, or no permission yet).
    static var isPoweredOn: Bool? {
        if let getPower { return getPower() != 0 }
        guard let host = IOBluetoothHostController.default() else { return nil }
        return host.powerState == kBluetoothHCIPowerStateON
    }

    static var canTogglePower: Bool { setPower != nil }

    static func setPowered(_ on: Bool) {
        setPower?(on ? 1 : 0)
        // The controller takes a moment to change state; refresh the icon afterwards.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            NotificationCenter.default.post(name: .taskbarTrayChanged, object: nil)
        }
    }

    /// Paired devices, connected ones first, then by name.
    static func pairedDevices() -> [Device] {
        let list = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []
        return list
            .map { Device(name: $0.nameOrAddress ?? "Unknown device", connected: $0.isConnected(), device: $0) }
            .sorted { a, b in
                if a.connected != b.connected { return a.connected }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
    }

    /// Connects or disconnects a device without blocking the bar: opening a connection
    /// uses IOBluetooth's asynchronous form, which reports back to `ConnectionWaiter`.
    static func toggleConnection(_ d: Device) {
        if d.device.isConnected() {
            d.device.closeConnection()
            NotificationCenter.default.post(name: .taskbarTrayChanged, object: nil)
        } else {
            let waiter = ConnectionWaiter()
            ConnectionWaiter.pending.insert(waiter)
            if d.device.openConnection(waiter) != kIOReturnSuccess {
                ConnectionWaiter.pending.remove(waiter)
                NSSound.beep()
            }
        }
    }

    static func openSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.BluetoothSettings") { NSWorkspace.shared.open(url) }
    }
}

/// Target for IOBluetooth's asynchronous `openConnection(_:)`; kept alive until it reports.
final class ConnectionWaiter: NSObject {
    @MainActor static var pending: Set<ConnectionWaiter> = []

    @objc func connectionComplete(_ device: IOBluetoothDevice!, status: IOReturn) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                ConnectionWaiter.pending.remove(self)
                if status != kIOReturnSuccess { NSSound.beep() }
                NotificationCenter.default.post(name: .taskbarTrayChanged, object: nil)
            }
        }
    }
}

extension NSImage {
    /// The Bluetooth rune, drawn as white strokes (SF Symbols has no Bluetooth glyph).
    /// `dimmed` is used when the radio is off.
    static func bluetoothRune(height: CGFloat = 15, dimmed: Bool = false) -> NSImage {
        let size = NSSize(width: (height * 0.6).rounded(), height: height)
        let image = NSImage(size: size, flipped: false) { r in
            func pt(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
                NSPoint(x: r.minX + 1 + x * (r.width - 2), y: r.minY + 0.5 + y * (r.height - 1))
            }
            let path = NSBezierPath()
            path.move(to: pt(0.0, 0.74))   // upper-left arm
            path.line(to: pt(1.0, 0.27))   // down to the lower-right point
            path.line(to: pt(0.5, 0.02))   // bottom
            path.line(to: pt(0.5, 0.98))   // straight up to the top
            path.line(to: pt(1.0, 0.73))   // upper-right point
            path.line(to: pt(0.0, 0.26))   // down to the lower-left arm
            path.lineWidth = 1.3
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            Theme.glyph.withAlphaComponent(dimmed ? 0.4 : 1).setStroke()
            path.stroke()
            return true
        }
        return image
    }
}
