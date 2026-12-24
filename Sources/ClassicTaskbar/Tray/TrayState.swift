import AppKit
import TaskbarCore

extension Notification.Name {
    static let taskbarTrayChanged = Notification.Name("ClassicTaskbar.trayChanged")
    static let taskbarClockTick = Notification.Name("ClassicTaskbar.clockTick")
}

/// Shared tray data for all bars. Everything is event-driven except the clock (a timer
/// aligned to minute boundaries) and the Wi-Fi signal strength (re-read every 30 s while
/// on Wi-Fi, since CoreWLAN offers no cheap change notification for RSSI).
@MainActor
final class TrayState {
    let audio = AudioVolume()
    let battery = BatteryMonitor()
    let network = NetworkMonitor()

    private(set) var volume: AudioVolume.State?
    private(set) var batteryState: BatteryState?
    private(set) var wifiRSSI: Int?
    private(set) var inputSource: InputSourceDescriptor?
    private(set) var enabledInputs: [InputSourceDescriptor] = []

    private var clockTimer: Timer?
    private var rssiTimer: Timer?

    func start() {
        audio.start { [weak self] in MainActor.assumeIsolated { self?.refreshVolume() } }
        battery.start { [weak self] in MainActor.assumeIsolated { self?.refreshBattery() } }
        network.start { [weak self] in MainActor.assumeIsolated { self?.networkChanged() } }

        let dnc = DistributedNotificationCenter.default()
        for name in [InputSources.selectedChanged, InputSources.enabledChanged] {
            dnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshInput() }
            }
        }
        // Clock: re-align after wake and when the user changes time, zone or locale.
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleClock(); self?.refreshBattery() }
        }
        for name in [Notification.Name.NSSystemClockDidChange, .NSSystemTimeZoneDidChange, NSLocale.currentLocaleDidChangeNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleClock() }
            }
        }

        refreshVolume()
        refreshBattery()
        refreshInput()
        scheduleClock()
    }

    private func changed() { NotificationCenter.default.post(name: .taskbarTrayChanged, object: self) }

    func refreshVolume() {
        volume = audio.state()
        changed()
    }

    func refreshBattery() {
        batteryState = BatteryMonitor.read()
        changed()
    }

    func refreshInput() {
        inputSource = InputSources.current()
        enabledInputs = InputSources.enabled()
        changed()
    }

    private func networkChanged() {
        wifiRSSI = network.kind == .wifi ? NetworkMonitor.wifiRSSI() : nil
        rssiTimer?.invalidate()
        rssiTimer = nil
        if network.kind == .wifi {
            rssiTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let r = NetworkMonitor.wifiRSSI()
                    if r.map({ NetworkLogic.signalFraction(rssi: $0) }) != self.wifiRSSI.map({ NetworkLogic.signalFraction(rssi: $0) }) {
                        self.wifiRSSI = r
                        self.changed()
                    }
                }
            }
            rssiTimer?.tolerance = 10
        }
        changed()
    }

    private func scheduleClock() {
        clockTimer?.invalidate()
        NotificationCenter.default.post(name: .taskbarClockTick, object: self)
        let t = Timer(fire: Date().addingTimeInterval(ClockFormat.secondsToNextMinute(from: Date()) + 0.05), interval: 60, repeats: true) { _ in
            NotificationCenter.default.post(name: .taskbarClockTick, object: nil)
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        clockTimer = t
    }

    // MARK: Actions

    func setVolume(_ v: Float) { audio.setVolume(v) ; refreshVolume() }
    func toggleMute() { audio.toggleMute(); refreshVolume() }

    func scrollVolume(_ event: NSEvent) {
        guard let v = volume, v.settable else { return }
        let dy = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY / 8 : event.scrollingDeltaY
        let delta = event.isDirectionInvertedFromDevice ? -dy : dy
        setVolume(VolumeMath.adjusted(v.volume, scrollDeltaY: delta))
    }

    func selectInput(id: String) {
        InputSources.select(id: id)
        refreshInput()
    }
}
