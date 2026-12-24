import Foundation
import TaskbarCore

/// The tray part of `--dump-windows`: what each tray item would show right now.
@MainActor
enum TrayDump {
    static func print() {
        Swift.print("Tray:")
        let enabled = InputSources.enabled()
        if let cur = InputSources.current() {
            let primary = InputSourceLabel.primary(for: cur)
            let secondary = InputSourceLabel.secondary(for: cur, among: enabled)
            Swift.print("  Input language: \(primary)\(secondary.map { " / \($0)" } ?? "")  (\(cur.name), \(cur.id))")
        }
        Swift.print("  Enabled layouts: " + enabled.map { "\($0.name) [\(InputSourceLabel.primary(for: $0))]" }.joined(separator: ", "))
        if let b = BatteryMonitor.read() {
            Swift.print("  Battery: \(b.tooltip.replacingOccurrences(of: "\n", with: "; "))  glyph \(b.symbolName)")
        } else {
            Swift.print("  Battery: none (item hidden)")
        }
        if let v = AudioVolume().state() {
            Swift.print("  Volume: \(VolumeMath.tooltip(volume: v.volume, muted: v.muted, deviceName: v.deviceName))" +
                        "\(v.settable ? "" : " (device has no volume control)")  glyph \(VolumeMath.symbolName(volume: v.volume, muted: v.muted))")
        } else {
            Swift.print("  Volume: no output device")
        }
        let (kind, iface) = NetworkMonitor.snapshot()
        let rssi = kind == .wifi ? NetworkMonitor.wifiRSSI() : nil
        Swift.print("  Network: \(kind.rawValue)\(iface.map { " via \($0)" } ?? "")\(rssi.map { ", RSSI \($0) dBm" } ?? "")")
        let lines = ClockFormat.lines(for: Date(), style: .system)
        Swift.print("  Clock: \(lines.time) / \(lines.date)")
        Swift.print("")
        Swift.print("Integration checks (looked up, nothing pressed or called):")
        Swift.print("  Notification Center via menu-bar clock (AX): \(AX.isTrusted ? (TrayActions.menuBarClock() != nil ? "found" : "not found, falls back to Notifications settings") : "needs Accessibility")")
        Swift.print("  Lock screen function: \(PowerActions.lockSymbol() != nil ? "available" : "missing, falls back to Ctrl+Cmd+Q / display sleep")")
        Swift.print("  Mission Control app: \(FileManager.default.fileExists(atPath: "/System/Applications/Mission Control.app") ? "present" : "missing")")
        Swift.print("  uBar running: \(UBarCheck.isRunning ? "yes — quit it before trying Classic Taskbar (the bars overlap)" : "no")")
    }
}
