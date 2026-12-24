import AppKit
import TaskbarCore

/// `--dump-windows`: prints the taskbar buttons the bar would show, then exits. Opens no
/// windows, writes no files, requests no permissions.
@MainActor
enum DumpWindows {
    static func run() -> Int32 {
        let settings = SettingsController(readOnly: true)
        let apps = WindowScanner.regularApps()
        let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let infos = apps.map { WindowScanner.info(for: $0, frontmostPID: frontPID) }
        let scan = WindowScanner.scan(regularPIDs: infos.map(\.pid), useAX: AX.isTrusted)
        let items = TaskListBuilder.build(pinned: settings.pinned, running: infos, windows: scan.windows, sessionOrder: [])

        print("\(AppInfo.displayName) \(AppInfo.version) — dump of taskbar buttons")
        print("Permissions: \(Permissions.summary())")
        print("AX window-ID mapping available: \(AX.canMapWindowIDs ? "yes" : "no")")
        print("Settings: \(settings.store.settingsURL.path) (\(FileManager.default.fileExists(atPath: settings.store.settingsURL.path) ? "exists" : "defaults"))")
        print("Combine mode: \(settings.settings.combineMode.rawValue), small icons: \(settings.settings.smallIcons)")
        print("")
        print("Displays:")
        for screen in NSScreen.screens {
            let f = screen.frame
            let uuid = DisplayInfo.uuid(for: screen) ?? "?"
            let enabled = settings.settings.barEnabled(forDisplay: uuid)
            print("  \(screen.localizedName): origin (\(Int(f.minX)),\(Int(f.minY))) size \(Int(f.width))x\(Int(f.height))" +
                  "\(screen == NSScreen.screens.first ? " [primary]" : "") bar: \(enabled ? "yes" : "no") — \(uuid)")
        }
        print("")
        print("Taskbar buttons (\(items.count)):")
        for (i, item) in items.enumerated() {
            var flags: [String] = []
            if item.isPinned { flags.append("pinned") }
            if item.isRunning { flags.append("running") }
            if item.isActive { flags.append("ACTIVE") }
            if item.isHidden { flags.append("hidden") }
            if item.hasMultipleWindows { flags.append("stacked") }
            let pids = item.pids.isEmpty ? "" : " pid \(item.pids.map(String.init).joined(separator: ","))"
            print(String(format: "%2d. ", i + 1) + "\(item.name)  [\(flags.joined(separator: ", "))]\(pids)  \(item.bundleID ?? item.path ?? "")")
            for w in item.windows {
                var wf: [String] = []
                if w.isMinimized { wf.append("minimized") }
                if !w.isOnScreen && !w.isMinimized { wf.append("off-screen/other Space/hidden") }
                wf.append("via \(w.source.rawValue)")
                let title = w.title.isEmpty ? "(no title — needs Screen Recording or Accessibility)" : "\"\(w.title)\""
                print("      - window \(w.id): \(title) \(Int(w.bounds.width))x\(Int(w.bounds.height)) [\(wf.joined(separator: ", "))]")
            }
        }
        print("")
        TrayDump.print()
        return 0
    }
}
