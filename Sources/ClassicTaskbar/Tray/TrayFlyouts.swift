import AppKit
import TaskbarCore

/// Owns the volume, battery and calendar flyouts (one instance each, reused across bars).
@MainActor
final class TrayFlyouts {
    private let tray: TrayState
    private let settings: SettingsController
    private var volumePanel: VolumeFlyout?
    private var batteryPanel: BatteryFlyout?
    private var calendarPanel: CalendarFlyout?

    init(tray: TrayState, settings: SettingsController) {
        self.tray = tray
        self.settings = settings
    }

    private func toggle(_ panel: FlyoutPanel, anchor: HoverView, screen: NSScreen, onClose: (() -> Void)? = nil) {
        if FlyoutManager.shared.isShowing(panel) { FlyoutManager.shared.dismiss(); return }
        panel.anchorView = anchor
        panel.place(anchor: anchor.screenFrame, screen: screen)
        panel.onDismiss = onClose
        FlyoutManager.shared.present(panel)
    }

    func toggleVolume(anchor: HoverView, screen: NSScreen) {
        let p = volumePanel ?? VolumeFlyout(tray: tray)
        volumePanel = p
        p.refresh()
        toggle(p, anchor: anchor, screen: screen)
    }

    func toggleBattery(anchor: HoverView, screen: NSScreen) {
        let p = batteryPanel ?? BatteryFlyout(tray: tray)
        batteryPanel = p
        p.refresh()
        toggle(p, anchor: anchor, screen: screen)
    }

    func toggleCalendar(anchor: HoverView, screen: NSScreen, onClose: @escaping () -> Void) {
        let p = calendarPanel ?? CalendarFlyout(settings: settings)
        calendarPanel = p
        p.resetToToday()
        toggle(p, anchor: anchor, screen: screen) { [weak p] in
            p?.stopTicking()
            onClose()
        }
        if FlyoutManager.shared.isShowing(p) { p.startTicking() } else { onClose() }
    }
}

// MARK: - Volume

final class VolumeFlyout: FlyoutPanel {
    private let tray: TrayState
    private let deviceLabel = NSTextField(labelWithString: "")
    private let muteButton = GlyphButton(symbol: "speaker.wave.2.fill", size: 16)
    private let slider = FirstMouseSlider(value: 50, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let valueLabel = NSTextField(labelWithString: "")
    private var observer: NSObjectProtocol?

    init(tray: TrayState) {
        self.tray = tray
        super.init(size: NSSize(width: 360, height: 96))
        deviceLabel.frame = NSRect(x: 16, y: 62, width: 328, height: 20)
        deviceLabel.textColor = Theme.text
        deviceLabel.font = .systemFont(ofSize: 13)
        deviceLabel.lineBreakMode = .byTruncatingTail
        muteButton.frame = NSRect(x: 8, y: 14, width: 40, height: 40)
        muteButton.onClick = { [weak self] _ in self?.tray.toggleMute(); self?.refresh() }
        muteButton.toolTip = "Mute / unmute"
        slider.frame = NSRect(x: 56, y: 22, width: 236, height: 24)
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.isContinuous = true
        valueLabel.frame = NSRect(x: 296, y: 20, width: 52, height: 28)
        valueLabel.font = .systemFont(ofSize: 22, weight: .light)
        valueLabel.textColor = Theme.text
        valueLabel.alignment = .right
        for v in [deviceLabel, muteButton, slider, valueLabel] { body.addSubview(v) }
        observer = NotificationCenter.default.addObserver(forName: .taskbarTrayChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.isVisible == true { self?.refresh() } }
        }
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func refresh() {
        guard let v = tray.volume else {
            deviceLabel.stringValue = "No audio output device"
            slider.isEnabled = false
            return
        }
        deviceLabel.stringValue = v.deviceName ?? "Speakers"
        slider.isEnabled = v.settable
        slider.doubleValue = Double(v.volume * 100)
        valueLabel.stringValue = v.settable ? "\(Int((v.volume * 100).rounded()))" : "—"
        muteButton.image = NSImage.glyph(VolumeMath.symbolName(volume: v.volume, muted: v.muted), size: 16)
        slider.toolTip = v.settable ? nil : "This device doesn't let apps change its volume"
    }

    @objc private func sliderMoved() {
        tray.setVolume(Float(slider.doubleValue / 100))
        valueLabel.stringValue = "\(Int(slider.doubleValue.rounded()))"
    }

    override func scrollWheel(with event: NSEvent) { tray.scrollVolume(event); refresh() }
}

// MARK: - Battery

final class BatteryFlyout: FlyoutPanel {
    private let tray: TrayState
    private let icon = NSImageView()
    private let percent = NSTextField(labelWithString: "")
    private let detail = NSTextField(labelWithString: "")

    init(tray: TrayState) {
        self.tray = tray
        super.init(size: NSSize(width: 360, height: 120))
        icon.frame = NSRect(x: 16, y: 58, width: 48, height: 40)
        percent.frame = NSRect(x: 72, y: 58, width: 200, height: 40)
        percent.font = .systemFont(ofSize: 32, weight: .light)
        percent.textColor = Theme.text
        detail.frame = NSRect(x: 16, y: 30, width: 328, height: 20)
        detail.textColor = Theme.secondaryText
        detail.font = .systemFont(ofSize: 12)
        let link = LinkButton(title: "Battery settings") { TrayActions.openBatterySettings(); FlyoutManager.shared.dismiss() }
        link.frame = NSRect(x: 16, y: 6, width: 200, height: 20)
        for v in [icon, percent, detail, link] { body.addSubview(v) }
    }

    func refresh() {
        guard let b = tray.batteryState else { return }
        icon.image = NSImage.glyph(b.symbolName, size: 30)
        percent.stringValue = "\(b.percent)%"
        detail.stringValue = b.tooltip.replacingOccurrences(of: "\n", with: " · ")
    }
}

// MARK: - Calendar

final class CalendarFlyout: FlyoutPanel {
    private let settings: SettingsController
    private let timeLabel = NSTextField(labelWithString: "")
    private let dateLink: LinkButton
    private let monthLabel = NSTextField(labelWithString: "")
    private let grid = CalendarGridView()
    private var shownMonth = Date()
    private var ticker: Timer?

    init(settings: SettingsController) {
        self.settings = settings
        dateLink = LinkButton(title: "") { TrayActions.openDateTimeSettings(); FlyoutManager.shared.dismiss() }
        super.init(size: NSSize(width: 360, height: 440))
        timeLabel.frame = NSRect(x: 20, y: 372, width: 320, height: 50)
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 38, weight: .light)
        timeLabel.textColor = Theme.text
        dateLink.frame = NSRect(x: 20, y: 348, width: 320, height: 20)

        let sep = NSBox(frame: NSRect(x: 0, y: 334, width: 360, height: 1))
        sep.boxType = .custom
        sep.fillColor = NSColor(calibratedWhite: 1, alpha: 0.12)
        sep.borderWidth = 0

        monthLabel.frame = NSRect(x: 20, y: 296, width: 220, height: 22)
        monthLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        monthLabel.textColor = Theme.text
        let up = GlyphButton(symbol: "chevron.up", size: 12, tooltip: "Previous month")
        up.frame = NSRect(x: 276, y: 290, width: 32, height: 32)
        up.onClick = { [weak self] _ in self?.shiftMonth(-1) }
        let down = GlyphButton(symbol: "chevron.down", size: 12, tooltip: "Next month")
        down.frame = NSRect(x: 312, y: 290, width: 32, height: 32)
        down.onClick = { [weak self] _ in self?.shiftMonth(1) }

        grid.frame = NSRect(x: 12, y: 12, width: 336, height: 272)
        for v in [timeLabel, dateLink, sep, monthLabel, up, down, grid] as [NSView] { body.addSubview(v) }
    }

    func resetToToday() {
        shownMonth = Date()
        updateTime()
        updateMonth()
    }

    func startTicking() {
        stopTicking()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.updateTime() } }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    func stopTicking() {
        ticker?.invalidate()
        ticker = nil
    }

    private func updateTime() {
        let f = DateFormatter()
        f.dateFormat = ClockFormat.timeFormat(use24h: ClockFormat.uses24Hour(style: settings.settings.clockStyle, locale: .current), seconds: true)
        timeLabel.stringValue = f.string(from: Date())
        let d = DateFormatter()
        d.dateStyle = .full
        dateLink.title = d.string(from: Date())
    }

    private func shiftMonth(_ delta: Int) {
        shownMonth = Calendar.current.date(byAdding: .month, value: delta, to: shownMonth) ?? shownMonth
        updateMonth()
    }

    private func updateMonth() {
        let f = DateFormatter()
        f.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        monthLabel.stringValue = f.string(from: shownMonth)
        grid.days = CalendarGrid.days(monthOf: shownMonth, today: Date(), calendar: .current)
        grid.weekdays = CalendarGrid.weekdaySymbols(calendar: .current)
    }

    override func scrollWheel(with event: NSEvent) {
        guard abs(event.scrollingDeltaY) > 2 || !event.hasPreciseScrollingDeltas, event.scrollingDeltaY != 0 else { return }
        shiftMonth(event.scrollingDeltaY > 0 ? -1 : 1)
    }
}

/// The 6x7 day grid with a weekday header; today gets an accent-colored cell.
final class CalendarGridView: NSView {
    var days: [CalendarDay] = [] { didSet { needsDisplay = true } }
    var weekdays: [String] = [] { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        let cols: CGFloat = 7
        let cellW = bounds.width / cols
        let headerH: CGFloat = 32
        let cellH = (bounds.height - headerH) / 6
        let para = NSMutableParagraphStyle()
        para.alignment = .center

        for (i, wd) in weekdays.enumerated() {
            let r = NSRect(x: CGFloat(i) * cellW, y: bounds.height - headerH + 8, width: cellW, height: 18)
            NSAttributedString(string: wd, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Theme.text, .paragraphStyle: para]).draw(in: r)
        }
        for (i, day) in days.enumerated() {
            let col = CGFloat(i % 7), row = CGFloat(i / 7)
            let cell = NSRect(x: col * cellW, y: bounds.height - headerH - (row + 1) * cellH, width: cellW, height: cellH)
            if day.isToday {
                Theme.accentSolid.setFill()
                cell.insetBy(dx: 2, dy: 2).fill()
            }
            let color = day.isToday ? NSColor.white : (day.inMonth ? Theme.text : NSColor(calibratedWhite: 1, alpha: 0.38))
            let s = NSAttributedString(string: "\(day.day)", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: color, .paragraphStyle: para])
            let h = s.size().height
            s.draw(in: NSRect(x: cell.minX, y: cell.midY - h / 2, width: cell.width, height: h))
        }
    }
}

/// An accent-colored text link that runs a closure.
final class LinkButton: HoverView {
    var title: String { didSet { needsDisplay = true } }
    private let action: () -> Void

    init(title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
        super.init(frame: .zero)
        onClick = { [weak self] _ in self?.action() }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let color = isHovered ? Theme.accent.blended(withFraction: 0.3, of: .white) ?? Theme.accent : Theme.accent
        let s = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: color])
        s.draw(at: NSPoint(x: 0, y: (bounds.height - s.size().height) / 2))
    }
}

/// Sliders in a never-key panel must take the first click.
final class FirstMouseSlider: NSSlider {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
