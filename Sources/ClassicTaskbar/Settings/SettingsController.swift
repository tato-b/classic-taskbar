import AppKit
import TaskbarCore

extension Notification.Name {
    static let taskbarSettingsChanged = Notification.Name("ClassicTaskbar.settingsChanged")
    static let taskbarPinnedChanged = Notification.Name("ClassicTaskbar.pinnedChanged")
}

/// Owns the settings and pinned list, saves them as JSON on every change and tells the bars.
@MainActor
final class SettingsController {
    let store: SettingsStore
    /// In read-only mode (used by `--dump-windows`) nothing is ever written to disk.
    let readOnly: Bool
    private(set) var settings: TaskbarSettings
    private(set) var pinned: [PinnedApp]

    init(store: SettingsStore = SettingsStore(directory: SettingsStore.defaultDirectory(appName: AppInfo.name)), readOnly: Bool = false) {
        self.store = store
        self.readOnly = readOnly
        self.settings = store.loadSettings()
        if let saved = store.loadPinned() {
            self.pinned = saved
        } else {
            self.pinned = DefaultPins.make()
            if !readOnly { try? store.save(pinned: pinned) }
        }
    }

    func update(_ change: (inout TaskbarSettings) -> Void) {
        var s = settings
        change(&s)
        guard s != settings else { return }
        settings = s
        if !readOnly {
            do { try store.save(s) } catch { NSLog("ClassicTaskbar: could not save settings: \(error)") }
        }
        NotificationCenter.default.post(name: .taskbarSettingsChanged, object: self)
    }

    func setPinned(_ list: [PinnedApp]) {
        guard list != pinned else { return }
        pinned = list
        if !readOnly {
            do { try store.save(pinned: list) } catch { NSLog("ClassicTaskbar: could not save pinned apps: \(error)") }
        }
        NotificationCenter.default.post(name: .taskbarPinnedChanged, object: self)
    }

    func isPinned(key: String) -> Bool { pinned.contains { $0.key == key } }

    func pin(_ app: PinnedApp) {
        guard !isPinned(key: app.key) else { return }
        setPinned(pinned + [app])
    }

    func unpin(key: String) {
        setPinned(pinned.filter { $0.key != key })
    }
}

enum DefaultPins {
    /// First-run pins: Finder, Safari, Ghostty (if installed) and System Settings.
    @MainActor
    static func make() -> [PinnedApp] {
        let ids = ["com.apple.finder", "com.apple.Safari", "com.mitchellh.ghostty", "com.apple.systempreferences"]
        return ids.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return PinnedApp(bundleID: id, path: url.path, name: displayName(for: url))
        }
    }

    static func displayName(for url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
