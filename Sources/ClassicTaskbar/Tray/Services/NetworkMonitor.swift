import CoreWLAN
import Foundation
import Network
import TaskbarCore

/// Network status from NWPathMonitor (event-driven). Wi-Fi signal strength comes from
/// CoreWLAN; the network name (SSID) is not shown because macOS requires Location
/// permission for it.
final class NetworkMonitor {
    private let monitor = NWPathMonitor()
    private(set) var kind: NetworkKind = .none
    private(set) var interfaceName: String?
    private var onChange: (() -> Void)?

    func start(_ onChange: @escaping () -> Void) {
        self.onChange = onChange
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self else { return }
                self.update(path)
                self.onChange?()
            }
        }
        monitor.start(queue: DispatchQueue(label: "ClassicTaskbar.network"))
    }

    private func update(_ path: NWPath) {
        interfaceName = path.availableInterfaces.first?.name
        guard path.status == .satisfied else { kind = .none; return }
        if path.usesInterfaceType(.wifi) { kind = .wifi }
        else if path.usesInterfaceType(.wiredEthernet) { kind = .wired }
        else { kind = .other }
    }

    /// Current Wi-Fi RSSI in dBm, or nil when Wi-Fi is off or unknown.
    static func wifiRSSI() -> Int? {
        guard let iface = CWWiFiClient.shared().interface(), iface.powerOn() else { return nil }
        let r = iface.rssiValue()
        return r == 0 ? nil : r
    }

    /// One-shot read for `--dump-windows`: waits briefly for the first path update.
    static func snapshot(timeout: TimeInterval = 1.0) -> (NetworkKind, String?) {
        let m = NWPathMonitor()
        let sem = DispatchSemaphore(value: 0)
        var result: (NetworkKind, String?) = (.none, nil)
        m.pathUpdateHandler = { path in
            var k: NetworkKind = .none
            if path.status == .satisfied {
                k = path.usesInterfaceType(.wifi) ? .wifi : path.usesInterfaceType(.wiredEthernet) ? .wired : .other
            }
            result = (k, path.availableInterfaces.first?.name)
            sem.signal()
        }
        m.start(queue: DispatchQueue(label: "ClassicTaskbar.network.snapshot"))
        _ = sem.wait(timeout: .now() + timeout)
        m.cancel()
        return result
    }
}
