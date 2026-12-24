import Foundation
import CoreGraphics

// MARK: - Input language

public struct InputSourceDescriptor: Equatable, Sendable {
    public var id: String
    public var name: String
    public var languages: [String]

    public init(id: String, name: String, languages: [String]) {
        self.id = id
        self.name = name
        self.languages = languages
    }
}

public enum InputSourceLabel {
    /// Win10-style language tag: "ENG" for English, otherwise the two-letter language code
    /// (KA, RU, DE...). Falls back to the layout name when the source declares no language.
    public static func primary(for source: InputSourceDescriptor) -> String {
        let lang = source.languages.first?.lowercased() ?? ""
        let base = lang.split(separator: "-").first.map(String.init) ?? lang
        switch base {
        case "en": return "ENG"
        case "": break
        default: return base.uppercased()
        }
        let last = shortLayoutName(source.id)
        return String(last.prefix(3)).uppercased()
    }

    /// "com.apple.keylayout.US" -> "US", "com.apple.keylayout.Georgian-QWERTY" -> "QWERT".
    public static func shortLayoutName(_ id: String) -> String {
        let last = id.split(separator: ".").last.map(String.init) ?? id
        let afterDash = last.split(separator: "-").last.map(String.init) ?? last
        return String(afterDash.uppercased().prefix(5))
    }

    /// The second line, shown only when another enabled source shares the language tag
    /// (U.S. and ABC are both "ENG"), like Win10's "ENG / US".
    public static func secondary(for source: InputSourceDescriptor, among enabled: [InputSourceDescriptor]) -> String? {
        let p = primary(for: source)
        let clash = enabled.contains { $0.id != source.id && primary(for: $0) == p }
        return clash ? shortLayoutName(source.id) : nil
    }

    /// The source after `currentID` in the enabled list, wrapping around.
    public static func next(after currentID: String, in enabled: [InputSourceDescriptor]) -> InputSourceDescriptor? {
        guard !enabled.isEmpty else { return nil }
        guard let i = enabled.firstIndex(where: { $0.id == currentID }) else { return enabled.first }
        return enabled[(i + 1) % enabled.count]
    }
}

// MARK: - Volume

public enum VolumeMath {
    /// New volume after a scroll; `deltaY` > 0 is up. One notch moves `step`.
    public static func adjusted(_ current: Float, scrollDeltaY: CGFloat, step: Float = 0.02) -> Float {
        guard scrollDeltaY != 0 else { return current }
        let notches = Float(max(-5, min(5, scrollDeltaY)))
        return max(0, min(1, current + notches * step))
    }

    /// SF Symbol for the speaker glyph.
    public static func symbolName(volume: Float, muted: Bool) -> String {
        if muted || volume <= 0.001 { return "speaker.slash.fill" }
        if volume < 0.34 { return "speaker.wave.1.fill" }
        if volume < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }

    public static func tooltip(volume: Float, muted: Bool, deviceName: String?) -> String {
        let device = deviceName.map { "\($0): " } ?? "Speakers: "
        if muted { return device + "Muted" }
        return device + "\(Int((volume * 100).rounded()))%"
    }
}

// MARK: - Battery

public struct BatteryState: Equatable, Sendable {
    public var percent: Int
    public var isCharging: Bool
    public var isPluggedIn: Bool
    public var minutesToEmpty: Int?
    public var minutesToFull: Int?

    public init(percent: Int, isCharging: Bool, isPluggedIn: Bool, minutesToEmpty: Int? = nil, minutesToFull: Int? = nil) {
        self.percent = percent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.minutesToEmpty = minutesToEmpty
        self.minutesToFull = minutesToFull
    }

    public var symbolName: String {
        if isCharging || isPluggedIn { return "battery.100.bolt" }
        switch percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    /// Win10-style tooltip: "87% remaining" or "87% available (plugged in, charging)".
    public var tooltip: String {
        if isPluggedIn {
            var s = "\(percent)% available (plugged in"
            s += isCharging ? ", charging)" : ")"
            if isCharging, let m = minutesToFull, m > 0 { s += "\n" + Self.duration(m) + " until full" }
            return s
        }
        var s = "\(percent)% remaining"
        if let m = minutesToEmpty, m > 0 { s = Self.duration(m) + " (\(percent)%) remaining" }
        return s
    }

    static func duration(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return "\(h) hr \(String(format: "%02d", m)) min"
    }
}

// MARK: - Network

public enum NetworkKind: String, Sendable { case wifi, wired, other, none }

public enum NetworkLogic {
    /// SF Symbol for the network glyph; `rssi` is the Wi-Fi signal in dBm when known.
    public static func symbolName(kind: NetworkKind) -> String {
        switch kind {
        case .wifi: return "wifi"
        case .wired: return "network"
        case .other: return "network"
        case .none: return "wifi.slash"
        }
    }

    /// Signal bars 0...1 from RSSI in dBm, for the variable-value Wi-Fi symbol.
    public static func signalFraction(rssi: Int?) -> Double {
        guard let r = rssi, r != 0 else { return 1 }
        if r >= -55 { return 1 }
        if r >= -67 { return 0.66 }
        if r >= -78 { return 0.33 }
        return 0.1
    }

    public static func tooltip(kind: NetworkKind, interfaceName: String?) -> String {
        switch kind {
        case .wifi: return "Wi-Fi\nInternet access"
        case .wired: return "Ethernet\nInternet access"
        case .other: return (interfaceName ?? "Network") + "\nInternet access"
        case .none: return "Not connected\nNo connections available"
        }
    }
}

// MARK: - Clock

public enum ClockFormat {
    /// Whether the locale prefers a 24-hour clock.
    public static func localeUses24Hour(_ locale: Locale) -> Bool {
        let f = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "h"
        return !f.contains("a") && !f.contains("h") && !f.contains("K")
    }

    public static func uses24Hour(style: ClockStyle, locale: Locale) -> Bool {
        switch style {
        case .h24: return true
        case .h12: return false
        case .system: return localeUses24Hour(locale)
        }
    }

    public static func timeFormat(use24h: Bool, seconds: Bool = false) -> String {
        if use24h { return seconds ? "H:mm:ss" : "H:mm" }
        return seconds ? "h:mm:ss a" : "h:mm a"
    }

    /// The two clock lines: time over short date (e.g. "3:45 PM" / "12/24/2026").
    public static func lines(for date: Date, style: ClockStyle, locale: Locale = .current, timeZone: TimeZone = .current) -> (time: String, date: String) {
        let t = DateFormatter()
        t.locale = locale
        t.timeZone = timeZone
        t.dateFormat = timeFormat(use24h: uses24Hour(style: style, locale: locale))
        let d = DateFormatter()
        d.locale = locale
        d.timeZone = timeZone
        d.setLocalizedDateFormatFromTemplate("yyyyMd")
        return (t.string(from: date), d.string(from: date))
    }

    /// Seconds until the next minute boundary, used to align the minute timer.
    public static func secondsToNextMinute(from date: Date) -> TimeInterval {
        let s = date.timeIntervalSinceReferenceDate
        let next = (s / 60).rounded(.down) * 60 + 60
        return max(0.05, next - s)
    }
}

public struct CalendarDay: Equatable, Sendable {
    public var date: Date
    public var day: Int
    public var inMonth: Bool
    public var isToday: Bool
}

public enum CalendarGrid {
    /// A 6x7 month grid starting on the calendar's first weekday, like the Win10 flyout.
    public static func days(monthOf date: Date, today: Date, calendar: Calendar) -> [CalendarDay] {
        guard let monthStart = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) else { return [] }
        let weekday = calendar.component(.weekday, from: monthStart)
        let leading = (weekday - calendar.firstWeekday + 7) % 7
        guard let gridStart = calendar.date(byAdding: .day, value: -leading, to: monthStart) else { return [] }
        let month = calendar.component(.month, from: monthStart)
        return (0..<42).compactMap { offset in
            guard let d = calendar.date(byAdding: .day, value: offset, to: gridStart) else { return nil }
            return CalendarDay(date: d, day: calendar.component(.day, from: d),
                               inMonth: calendar.component(.month, from: d) == month,
                               isToday: calendar.isDate(d, inSameDayAs: today))
        }
    }

    /// Very short weekday names in display order ("Su", "Mo", ...).
    public static func weekdaySymbols(calendar: Calendar) -> [String] {
        let symbols = calendar.shortWeekdaySymbols.map { String($0.prefix(2)) }
        let start = calendar.firstWeekday - 1
        return Array(symbols[start...] + symbols[..<start])
    }
}

// MARK: - Show Desktop

/// The Show Desktop sliver: the first click hides every visible app, the second restores exactly
/// those apps. The list is only ever cleared by restoring it, so no app stays hidden for good
/// because something else came to the front in between.
public struct ShowDesktopState: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case none
        /// Front to back.
        case hide([Int32])
        /// Back to front, so that unhiding in this order rebuilds the old stacking.
        case restore([Int32], reactivate: Int32?)
    }

    /// Apps this button hid, front to back.
    public private(set) var hiddenPIDs: [Int32] = []
    public private(set) var previouslyActivePID: Int32?

    public init() {}

    /// True if the next click brings the hidden apps back. `openPIDs` are the apps with a window
    /// on the desktop: one that isn't in the list was opened or brought back by the user, so the
    /// next click clears the desktop again. One that is in the list just refused to hide.
    public func isShowingDesktop(openPIDs: [Int32]) -> Bool {
        !hiddenPIDs.isEmpty && openPIDs.allSatisfy(hiddenPIDs.contains)
    }

    /// `visiblePIDs` are all apps to hide, front to back; `openPIDs` is described above.
    public mutating func toggle(visiblePIDs: [Int32], openPIDs: [Int32], activePID: Int32?) -> Action {
        if isShowingDesktop(openPIDs: openPIDs) {
            let action = Action.restore(hiddenPIDs.reversed(), reactivate: previouslyActivePID)
            hiddenPIDs = []
            previouslyActivePID = nil
            return action
        }
        guard !visiblePIDs.isEmpty else { return .none }
        hiddenPIDs = visiblePIDs + hiddenPIDs.filter { !visiblePIDs.contains($0) }
        if let activePID, visiblePIDs.contains(activePID) { previouslyActivePID = activePID }
        return .hide(visiblePIDs)
    }

    /// The user brought an app back on their own.
    public mutating func appUnhidden(_ pid: Int32) { forget(pid) }

    /// An app quit: drop it from the restore list.
    public mutating func appTerminated(_ pid: Int32) { forget(pid) }

    private mutating func forget(_ pid: Int32) {
        hiddenPIDs.removeAll { $0 == pid }
        if previouslyActivePID == pid { previouslyActivePID = nil }
    }
}
