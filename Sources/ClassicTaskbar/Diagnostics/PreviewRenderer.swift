import AppKit
import TaskbarCore

/// `--render-preview <dir> [--demo]`: draws the bar and flyouts into PNG files without
/// showing any window (the windows are created but never ordered on screen) and exits.
/// With `--demo` the taskbar uses made-up apps and window titles instead of the real ones.
@MainActor
enum PreviewRenderer {
    static func run(directory: String, demo: Bool) -> Int32 {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited) // no Dock icon, no menu bar, nothing on screen
        let dir = URL(fileURLWithPath: directory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let services = AppServices(readOnly: true)
        if demo { loadDemo(services) } else { services.model.loadSnapshotNow() }
        services.tray.start()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5)) // let the network monitor report

        var written: [String] = []
        func save(_ view: NSView, _ name: String) {
            let url = dir.appendingPathComponent(name)
            if let data = png(of: view), (try? data.write(to: url)) != nil { written.append(url.path) }
        }

        // Bars at both of the user's display widths.
        for width in [1920, 1512] {
            let window = BarWindow(frame: NSRect(x: 0, y: 0, width: width, height: Int(AppInfo.barHeight)))
            let content = BarContentView(services: services)
            window.contentView = content
            content.frame = NSRect(x: 0, y: 0, width: CGFloat(width), height: AppInfo.barHeight)
            content.applySettings()
            content.strip.update(items: services.model.items, mode: services.settings.settings.combineMode,
                                 small: services.settings.settings.smallIcons)
            save(content, "bar-\(width).png")
        }

        // Labeled (uncombined) mode.
        var labeled = services.settings.settings
        labeled.combineMode = .never
        let strip = TaskStripView(frame: NSRect(x: 0, y: 0, width: 1100, height: AppInfo.barHeight))
        let holder = BarWindow(frame: strip.frame)
        holder.contentView = strip
        strip.update(items: services.model.items, mode: .never, small: false)
        save(strip, "strip-never-combine.png")

        let entries = demo ? demoEntries() : AppCatalog.scan()
        let start = StartMenuPanel(catalog: AppCatalog(), settings: services.settings)
        start.showEntries(entries, query: "")
        save(start.contentView!, "start.png")
        start.showEntries(entries, query: demo ? "ca" : "te")
        save(start.contentView!, "start-search.png")

        let calendar = CalendarFlyout(settings: services.settings)
        calendar.resetToToday()
        save(calendar.contentView!, "calendar.png")

        let volume = VolumeFlyout(tray: services.tray)
        volume.refresh()
        save(volume.contentView!, "volume.png")

        if let item = services.model.items.first(where: { $0.windows.count > 1 }) ?? services.model.items.first(where: { !$0.windows.isEmpty }),
           let screen = NSScreen.screens.first {
            let thumbs = ThumbnailPanel()
            thumbs.configure(item: item, windows: item.windows, previews: false, screen: screen)
            save(thumbs.contentView!, "thumbnails.png")
        }

        written.forEach { print($0) }
        return written.isEmpty ? 1 : 0
    }

    /// Draws a view (via its draw methods) over a mid-gray "wallpaper"; the blur behind the
    /// bar only exists on screen, so the gray stands in for whatever is behind it.
    private static func png(of view: NSView) -> Data? {
        view.layoutSubtreeIfNeeded()
        guard view.bounds.width > 0, view.bounds.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        let size = view.bounds.size
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        out.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: out)
        NSColor(calibratedWhite: 0.42, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        rep.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        return out.representation(using: .png, properties: [:])
    }

    // MARK: Demo data (made up; system apps only, so it works on any Mac)

    private static func demoApp(_ id: String) -> (String, String)? {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
        return (url.path, DefaultPins.displayName(for: url))
    }

    private static func loadDemo(_ services: AppServices) {
        let specs: [(String, Bool, Bool, [String])] = [
            ("com.apple.finder", true, false, ["Downloads", "Documents"]),
            ("com.apple.Safari", true, true, ["Start Page"]),
            ("com.apple.Terminal", true, false, ["~ — zsh"]),
            ("com.apple.systempreferences", true, false, []),
            ("com.apple.mail", false, false, ["Inbox"]),
            ("com.apple.iCal", false, false, ["Calendar"]),
            ("com.apple.Notes", false, false, ["Notes", "Shopping list", "Ideas"]),
        ]
        var items: [TaskItem] = []
        var windows: [WindowInfo] = []
        var pid: Int32 = 90000
        var wid: UInt32 = 5000
        for (id, pinned, active, titles) in specs {
            guard let (path, name) = demoApp(id) else { continue }
            pid += 1
            let wins = titles.map { t -> WindowInfo in
                wid += 1
                return WindowInfo(id: wid, pid: pid, title: t, bounds: CGRect(x: 0, y: 0, width: 1200, height: 800),
                                  isMinimized: false, isOnScreen: true, source: .both)
            }
            windows += wins
            let running = !titles.isEmpty || !pinned
            items.append(TaskItem(key: TaskKey.make(bundleID: id, path: path, pid: nil), bundleID: id, name: name, path: path,
                                  pids: running ? [pid] : [], isPinned: pinned, isActive: active, isHidden: false, windows: wins))
        }
        services.model.loadDemo(items: items, windows: windows)
    }

    private static func demoEntries() -> [AppEntry] {
        AppCatalog.scan().filter { $0.path.hasPrefix("/System/") }
    }
}
