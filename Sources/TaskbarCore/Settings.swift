import Foundation

/// How taskbar buttons are grouped, mirroring the Win10 "Combine taskbar buttons" option.
public enum CombineMode: String, Codable, CaseIterable, Sendable {
    case always       // one icon-only button per app (Win10 default)
    case whenFull     // one labeled button per window until the bar is full, then combine
    case never        // one labeled button per window, always

    public var title: String {
        switch self {
        case .always: return "Always, hide labels"
        case .whenFull: return "When taskbar is full"
        case .never: return "Never"
        }
    }
}

public enum ClockStyle: String, Codable, CaseIterable, Sendable {
    case system, h12, h24

    public var title: String {
        switch self {
        case .system: return "Use system setting"
        case .h12: return "12-hour (3:45 PM)"
        case .h24: return "24-hour (15:45)"
        }
    }
}

public enum SearchStyle: String, Codable, CaseIterable, Sendable {
    case box, icon, hidden

    public var title: String {
        switch self {
        case .box: return "Show search box"
        case .icon: return "Show search icon"
        case .hidden: return "Hidden"
        }
    }
}

/// Tray items the user may move into the overflow (chevron) menu.
public enum TrayItemKind: String, Codable, CaseIterable, Sendable {
    case network, bluetooth, volume, battery, input, notifications

    public var title: String {
        switch self {
        case .network: return "Network"
        case .bluetooth: return "Bluetooth"
        case .volume: return "Volume"
        case .battery: return "Battery"
        case .input: return "Input language"
        case .notifications: return "Notifications"
        }
    }
}

/// User settings, stored as JSON. Decoding is tolerant: missing keys fall back to defaults
/// and unknown keys are ignored, so older or newer files never fail to load.
public struct TaskbarSettings: Codable, Equatable, Sendable {
    /// Display UUIDs that get a bar. `nil` means every display.
    public var enabledDisplays: [String]?
    public var combineMode: CombineMode
    public var smallIcons: Bool
    public var clockStyle: ClockStyle
    public var launchAtLogin: Bool
    public var locked: Bool
    public var searchStyle: SearchStyle
    public var showTaskView: Bool
    public var animateMinimize: Bool
    public var hiddenTrayItems: [TrayItemKind]
    public var permissionsExplained: Bool

    public init(
        enabledDisplays: [String]? = nil,
        combineMode: CombineMode = .always,
        smallIcons: Bool = false,
        clockStyle: ClockStyle = .system,
        launchAtLogin: Bool = false,
        locked: Bool = false,
        searchStyle: SearchStyle = .box,
        showTaskView: Bool = true,
        animateMinimize: Bool = true,
        hiddenTrayItems: [TrayItemKind] = [],
        permissionsExplained: Bool = false
    ) {
        self.enabledDisplays = enabledDisplays
        self.combineMode = combineMode
        self.smallIcons = smallIcons
        self.clockStyle = clockStyle
        self.launchAtLogin = launchAtLogin
        self.locked = locked
        self.searchStyle = searchStyle
        self.showTaskView = showTaskView
        self.animateMinimize = animateMinimize
        self.hiddenTrayItems = hiddenTrayItems
        self.permissionsExplained = permissionsExplained
    }

    public static let defaults = TaskbarSettings()

    enum CodingKeys: String, CodingKey {
        case enabledDisplays, combineMode, smallIcons, clockStyle, launchAtLogin
        case locked, searchStyle, showTaskView, animateMinimize, hiddenTrayItems, permissionsExplained
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TaskbarSettings.defaults
        enabledDisplays = try? c.decodeIfPresent([String].self, forKey: .enabledDisplays)
        combineMode = (try? c.decodeIfPresent(CombineMode.self, forKey: .combineMode)) ?? d.combineMode
        smallIcons = (try? c.decodeIfPresent(Bool.self, forKey: .smallIcons)) ?? d.smallIcons
        clockStyle = (try? c.decodeIfPresent(ClockStyle.self, forKey: .clockStyle)) ?? d.clockStyle
        launchAtLogin = (try? c.decodeIfPresent(Bool.self, forKey: .launchAtLogin)) ?? d.launchAtLogin
        locked = (try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? d.locked
        searchStyle = (try? c.decodeIfPresent(SearchStyle.self, forKey: .searchStyle)) ?? d.searchStyle
        showTaskView = (try? c.decodeIfPresent(Bool.self, forKey: .showTaskView)) ?? d.showTaskView
        animateMinimize = (try? c.decodeIfPresent(Bool.self, forKey: .animateMinimize)) ?? d.animateMinimize
        // Unknown tray item names (from a newer version) are dropped instead of failing.
        let rawTray = (try? c.decodeIfPresent([String].self, forKey: .hiddenTrayItems)) ?? []
        hiddenTrayItems = rawTray.compactMap(TrayItemKind.init(rawValue:))
        permissionsExplained = (try? c.decodeIfPresent(Bool.self, forKey: .permissionsExplained)) ?? d.permissionsExplained
    }

    /// Whether the display with this UUID should get a bar.
    public func barEnabled(forDisplay uuid: String) -> Bool {
        guard let list = enabledDisplays else { return true }
        return list.contains(uuid)
    }
}

/// A pinned taskbar app. The bundle ID is the identity; the path is a hint for launching
/// and for apps without a bundle ID.
public struct PinnedApp: Codable, Equatable, Hashable, Sendable {
    public var bundleID: String?
    public var path: String
    public var name: String

    public init(bundleID: String?, path: String, name: String) {
        self.bundleID = bundleID
        self.path = path
        self.name = name
    }

    /// The key used to merge a pinned entry with a running app.
    public var key: String { TaskKey.make(bundleID: bundleID, path: path, pid: nil) }
}

public struct PinnedFile: Codable, Equatable, Sendable {
    public var version: Int
    public var apps: [PinnedApp]

    public init(version: Int = 1, apps: [PinnedApp]) {
        self.version = version
        self.apps = apps
    }
}

/// Reads and writes the JSON files in `~/Library/Application Support/<AppName>/`.
public final class SettingsStore {
    public let directory: URL
    public var settingsURL: URL { directory.appendingPathComponent("settings.json") }
    public var pinnedURL: URL { directory.appendingPathComponent("pinned.json") }

    public init(directory: URL) {
        self.directory = directory
    }

    public static func defaultDirectory(appName: String) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent(appName, isDirectory: true)
    }

    public func loadSettings() -> TaskbarSettings {
        guard let data = try? Data(contentsOf: settingsURL) else { return .defaults }
        return SettingsCodec.decodeSettings(data) ?? .defaults
    }

    /// Returns nil when no pinned file exists yet, so the caller can seed defaults.
    public func loadPinned() -> [PinnedApp]? {
        guard let data = try? Data(contentsOf: pinnedURL) else { return nil }
        return SettingsCodec.decodePinned(data)
    }

    public func save(_ settings: TaskbarSettings) throws {
        try write(SettingsCodec.encode(settings), to: settingsURL)
    }

    public func save(pinned: [PinnedApp]) throws {
        try write(SettingsCodec.encode(PinnedFile(apps: pinned)), to: pinnedURL)
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}

public enum SettingsCodec {
    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    public static func decodeSettings(_ data: Data) -> TaskbarSettings? {
        try? JSONDecoder().decode(TaskbarSettings.self, from: data)
    }

    public static func decodePinned(_ data: Data) -> [PinnedApp]? {
        if let file = try? JSONDecoder().decode(PinnedFile.self, from: data) { return file.apps }
        // Accept a bare array too, in case someone edits the file by hand.
        return try? JSONDecoder().decode([PinnedApp].self, from: data)
    }
}
