import Foundation
import TaskbarCore

/// Pure-logic checks run with `--self-test`. XCTest isn't available with only the Command
/// Line Tools, so the checks live in the executable and need no GUI or permissions.
enum SelfTest {
    private static var passed = 0
    private static var failed: [String] = []

    private static func check(_ condition: @autoclosure () -> Bool, _ name: String, file: String = #fileID, line: Int = #line) {
        if condition() {
            passed += 1
            print("  PASS  \(name)")
        } else {
            failed.append(name)
            print("  FAIL  \(name)  (\(file):\(line))")
        }
    }

    private static func section(_ title: String) { print("\n[\(title)]") }

    static func run() -> Int32 {
        print("ClassicTaskbar self-test")
        settings()
        taskList()
        windowMerge()
        ordering()
        layout()
        search()
        tray()
        clockAndCalendar()
        showDesktop()
        minimizeAnimation()
        geometry()
        print("\n\(passed) passed, \(failed.count) failed")
        if !failed.isEmpty { print("Failures:\n  " + failed.joined(separator: "\n  ")) }
        return failed.isEmpty ? 0 : 1
    }

    // MARK: Settings

    private static func settings() {
        section("Settings JSON")
        let d = TaskbarSettings.defaults
        check(d.launchAtLogin == false, "launch at login is off by default")
        check(d.combineMode == .always, "default combine mode is 'always combine'")
        check(d.enabledDisplays == nil, "bars on every display by default")
        check(d.animateMinimize, "minimize animation is on by default")

        var s = d
        s.combineMode = .whenFull
        s.animateMinimize = false
        s.clockStyle = .h24
        s.enabledDisplays = ["A", "B"]
        s.hiddenTrayItems = [.battery]
        let data = try! SettingsCodec.encode(s)
        check(SettingsCodec.decodeSettings(data) == s, "settings round-trip")

        let partial = #"{"smallIcons": true, "someFutureKey": 42}"#.data(using: .utf8)!
        let p = SettingsCodec.decodeSettings(partial)
        check(p?.animateMinimize == true, "settings saved by an older version get the animation")
        check(p?.smallIcons == true && p?.combineMode == .always, "missing keys fall back to defaults, unknown keys ignored")

        let badEnum = #"{"combineMode": "sideways", "hiddenTrayItems": ["battery", "hologram"]}"#.data(using: .utf8)!
        let b = SettingsCodec.decodeSettings(badEnum)
        check(b?.combineMode == .always && b?.hiddenTrayItems == [.battery], "unknown enum values are tolerated")

        check(s.barEnabled(forDisplay: "A") && !s.barEnabled(forDisplay: "C"), "per-display enable list")
        check(d.barEnabled(forDisplay: "anything"), "nil display list enables all")

        let pins = [PinnedApp(bundleID: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app", name: "Finder")]
        let pinData = try! SettingsCodec.encode(PinnedFile(apps: pins))
        check(SettingsCodec.decodePinned(pinData) == pins, "pinned round-trip")
        let bare = try! JSONEncoder().encode(pins)
        check(SettingsCodec.decodePinned(bare) == pins, "pinned accepts a bare array")

        // Store against a scratch folder, never the real Application Support folder.
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClassicTaskbar-selftest-\(UUID().uuidString)")
        let store = SettingsStore(directory: dir)
        check(store.loadPinned() == nil, "no pinned file -> nil (seed defaults)")
        check(store.loadSettings() == .defaults, "no settings file -> defaults")
        try? store.save(s)
        try? store.save(pinned: pins)
        check(store.loadSettings() == s && store.loadPinned() == pins, "store writes and reads back")
        try? FileManager.default.removeItem(at: dir)
    }

    // MARK: Task list

    private static func app(_ pid: Int32, _ bundle: String?, _ name: String, active: Bool = false, hidden: Bool = false) -> RunningAppInfo {
        RunningAppInfo(pid: pid, bundleID: bundle, name: name, path: "/Applications/\(name).app", isActive: active, isHidden: hidden)
    }

    private static func win(_ id: UInt32, _ pid: Int32, _ title: String, min: Bool = false, on: Bool = true) -> WindowInfo {
        WindowInfo(id: id, pid: pid, title: title, bounds: CGRect(x: 0, y: 0, width: 800, height: 600),
                   isMinimized: min, isOnScreen: on && !min, source: .both)
    }

    private static func taskList() {
        section("Task list")
        let pinned = [
            PinnedApp(bundleID: "com.apple.finder", path: "/System/Library/CoreServices/Finder.app", name: "Finder"),
            PinnedApp(bundleID: "com.apple.Safari", path: "/Applications/Safari.app", name: "Safari"),
        ]
        let running = [
            app(10, "com.mitchellh.ghostty", "Ghostty", active: true),
            app(11, "com.apple.finder", "Finder"),
            app(12, "com.tinyspeck.slackmacgap", "Slack", hidden: true),
            app(13, "com.mitchellh.ghostty", "Ghostty"), // second instance combines
        ]
        let windows = [win(300, 10, "zsh"), win(200, 13, "vim"), win(100, 11, "Downloads", min: true)]
        let items = TaskListBuilder.build(pinned: pinned, running: running, windows: windows, sessionOrder: [])
        check(items.map(\.name) == ["Finder", "Safari", "Ghostty", "Slack"], "pinned first, then running in launch order")
        check(items[0].isPinned && items[0].isRunning, "pinned + running merge by bundle ID")
        check(!items[1].isRunning && items[1].windows.isEmpty, "pinned but not running")
        check(items[2].pids == [10, 13], "two instances of one app combine")
        check(items[2].isActive, "active app flagged")
        check(items[2].windows.map(\.id) == [200, 300], "windows sorted oldest first")
        check(items[2].hasMultipleWindows, "multi-window detected (stacked look)")
        check(items[0].windows.first?.isMinimized == true && items[0].visibleWindows.isEmpty, "minimized windows kept but not visible")
        check(items[3].isHidden, "hidden app flagged")

        let caseInsensitive = TaskListBuilder.build(
            pinned: [PinnedApp(bundleID: "COM.APPLE.SAFARI", path: "/x", name: "Safari")],
            running: [app(20, "com.apple.Safari", "Safari")], windows: [], sessionOrder: [])
        check(caseInsensitive.count == 1, "bundle ID match is case-insensitive")

        let session = TaskListBuilder.build(pinned: [], running: running, windows: [], sessionOrder: ["bundle:com.tinyspeck.slackmacgap"])
        check(session.first?.name == "Slack", "session order wins over launch order")

        let noBundle = TaskListBuilder.build(pinned: [], running: [RunningAppInfo(pid: 5, bundleID: nil, name: "tool", path: nil, isActive: false, isHidden: false)], windows: [], sessionOrder: [])
        check(noBundle.first?.key == "pid:5", "apps without bundle or path keyed by pid")
    }

    // MARK: Window merge

    private static func windowMerge() {
        section("Window merge (AX + CoreGraphics)")
        let regular: Set<Int32> = [1, 2, 3]
        let ax = [
            AXWindowRecord(windowID: 11, pid: 1, title: "Doc", subrole: "AXStandardWindow", isMinimized: false, frame: CGRect(x: 0, y: 0, width: 800, height: 600)),
            AXWindowRecord(windowID: 12, pid: 1, title: "Mini", subrole: "AXStandardWindow", isMinimized: true, frame: CGRect(x: 0, y: 0, width: 800, height: 600)),
            AXWindowRecord(windowID: 13, pid: 1, title: "Palette", subrole: "AXFloatingWindow", isMinimized: false, frame: CGRect(x: 0, y: 0, width: 200, height: 300)),
        ]
        let cg = [
            CGWindowRecord(id: 11, pid: 1, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Doc", ownerName: "A", isOnScreen: true),
            CGWindowRecord(id: 12, pid: 1, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 800, height: 600), title: "Mini", ownerName: "A", isOnScreen: false),
            CGWindowRecord(id: 14, pid: 1, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 400, height: 400), title: "", ownerName: "A", isOnScreen: true),     // overlay, AX knows app
            CGWindowRecord(id: 15, pid: 1, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 900, height: 700), title: "Other Space", ownerName: "A", isOnScreen: false),
            CGWindowRecord(id: 21, pid: 2, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 900, height: 700), title: nil, ownerName: "B", isOnScreen: true),     // no AX for app 2
            CGWindowRecord(id: 22, pid: 2, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 900, height: 700), title: nil, ownerName: "B", isOnScreen: false),    // untitled offscreen helper
            CGWindowRecord(id: 23, pid: 2, layer: 25, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 900, height: 24), title: "menu", ownerName: "B", isOnScreen: true), // status-level
            CGWindowRecord(id: 24, pid: 2, layer: 0, alpha: 0, bounds: CGRect(x: 0, y: 0, width: 900, height: 700), title: "ghost", ownerName: "B", isOnScreen: true), // transparent
            CGWindowRecord(id: 25, pid: 2, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 20, height: 20), title: "tiny", ownerName: "B", isOnScreen: true),
            CGWindowRecord(id: 31, pid: 9, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 900, height: 700), title: "agent", ownerName: "Agent", isOnScreen: true), // not a regular app
        ]
        let merged = WindowMerger.merge(ax: ax, axPIDs: [1], cg: cg, regularPIDs: regular)
        let ids = merged.map(\.id).sorted()
        check(ids == [11, 12, 15, 21], "merge keeps real windows only (got \(ids))")
        check(merged.first { $0.id == 12 }?.isMinimized == true, "minimized flag from AX")
        check(merged.first { $0.id == 15 }?.isOnScreen == false, "other-Space window marked off-screen")
        check(merged.first { $0.id == 11 }?.source == .both, "AX and CG matched by window ID")

        let d: [String: Any] = ["kCGWindowNumber": 42, "kCGWindowOwnerPID": 7, "kCGWindowLayer": 0, "kCGWindowAlpha": 1.0,
                                "kCGWindowBounds": ["X": 10, "Y": 20, "Width": 300, "Height": 200],
                                "kCGWindowName": "Hello", "kCGWindowIsOnscreen": true]
        let r = CGWindowRecord(dictionary: d)
        check(r?.id == 42 && r?.pid == 7 && r?.bounds == CGRect(x: 10, y: 20, width: 300, height: 200) && r?.title == "Hello" && r?.isOnScreen == true,
              "parses a CGWindowList dictionary")
        check(CGWindowRecord(dictionary: ["kCGWindowLayer": 0]) == nil, "rejects dictionaries without ID/PID")

        let tiny = AXWindowRecord(windowID: 50, pid: 1, title: "", subrole: "AXStandardWindow", isMinimized: false, frame: CGRect(x: 0, y: 0, width: 84, height: 77))
        check(!tiny.isTaskWindow, "tiny 'standard' helper windows are skipped")

        let noID = [AXWindowRecord(windowID: nil, pid: 3, title: "T", subrole: "AXStandardWindow", isMinimized: false, frame: CGRect(x: 0, y: 0, width: 500, height: 500))]
        let cg3 = [CGWindowRecord(id: 40, pid: 3, layer: 0, alpha: 1, bounds: CGRect(x: 0, y: 0, width: 500, height: 500), title: "T", ownerName: "C", isOnScreen: false)]
        check(WindowMerger.merge(ax: noID, axPIDs: [3], cg: cg3, regularPIDs: regular).count == 1, "dedupes by title when the AX window has no ID")
    }

    // MARK: Ordering

    private static func ordering() {
        section("Ordering and drag")
        check(TaskOrder.updatedSessionOrder(["a", "b", "c"], runningUnpinnedKeys: ["c", "d", "a"]) == ["a", "c", "d"], "session order drops quit apps, appends new")
        check(TaskOrder.move(["a", "b", "c", "d"], key: "a", to: 2) == ["b", "c", "a", "d"], "move forward")
        check(TaskOrder.move(["a", "b", "c", "d"], key: "d", to: 0) == ["d", "a", "b", "c"], "move to front")
        check(TaskOrder.move(["a", "b"], key: "a", to: 99) == ["b", "a"], "move clamps index")
        check(TaskOrder.move(["a", "b"], key: "zz", to: 0) == ["a", "b"], "unknown key is a no-op")
        let p1 = PinnedApp(bundleID: "p1", path: "/p1", name: "P1")
        let p2 = PinnedApp(bundleID: "p2", path: "/p2", name: "P2")
        let split = TaskOrder.split(visibleOrder: [p2.key, "bundle:x", p1.key], pinned: [p1, p2])
        check(split.pinned == [p2, p1] && split.session == ["bundle:x"], "split visible order into pinned + session")
        check(TaskOrder.dropIndex(midpoints: [24, 72, 120], cursorX: 80) == 2, "drop index from midpoints")
        check(TaskOrder.dropIndex(midpoints: [24, 72, 120], cursorX: 0) == 0, "drop index at start")
    }

    // MARK: Layout

    private static func layout() {
        section("Taskbar layout")
        let items = TaskListBuilder.build(
            pinned: [PinnedApp(bundleID: "pin", path: "/pin", name: "Pinned")],
            running: [app(1, "a", "A"), app(2, "b", "B")],
            windows: [win(1, 1, "A1"), win(2, 1, "A2"), win(3, 2, "B1")], sessionOrder: [])
        let always = TaskLayout.slots(items: items, mode: .always, availableWidth: 1000, small: false)
        check(always.count == 3 && always.allSatisfy { !$0.showsLabel && $0.width == 48 }, "always: one 48px icon per app")
        let small = TaskLayout.slots(items: items, mode: .always, availableWidth: 1000, small: true)
        check(small.allSatisfy { $0.width == 34 }, "small icons: narrower buttons")
        let never = TaskLayout.slots(items: items, mode: .never, availableWidth: 1000, small: false)
        check(never.count == 4 && never.filter(\.showsLabel).count == 3, "never: one labeled button per window, pinned stays icon")
        let full = TaskLayout.slots(items: items, mode: .whenFull, availableWidth: 1000, small: false)
        check(full.count == 4, "when full: per-window while it fits")
        let tight = TaskLayout.slots(items: items, mode: .whenFull, availableWidth: 400, small: false)
        check(tight.count == 3 && tight.filter(\.showsLabel).count == 2, "when full: combines into labeled apps")
        let tighter = TaskLayout.slots(items: items, mode: .whenFull, availableWidth: 150, small: false)
        check(tighter.count == 3 && tighter.allSatisfy { !$0.showsLabel }, "when full: icons only when even that overflows")
        let squeezed = TaskLayout.slots(items: items, mode: .always, availableWidth: 90, small: false)
        check(TaskLayout.totalWidth(squeezed) <= 90 && squeezed.allSatisfy { $0.width >= TaskLayout.minimumButtonWidth }, "buttons shrink to fit")
    }

    // MARK: Search

    private static func search() {
        section("Start menu catalog and search")
        let entries = [
            AppEntry(name: "Safari", path: "/Applications/Safari.app", bundleID: "com.apple.Safari"),
            AppEntry(name: "System Settings", path: "/System/Applications/System Settings.app", bundleID: "com.apple.systempreferences"),
            AppEntry(name: "Activity Monitor", path: "/System/Applications/Utilities/Activity Monitor.app", bundleID: "com.apple.ActivityMonitor"),
            AppEntry(name: "Visual Studio Code", path: "/Applications/Visual Studio Code.app", bundleID: "com.microsoft.VSCode"),
            AppEntry(name: "1Password", path: "/Applications/1Password.app", bundleID: "com.1password.1password"),
            AppEntry(name: "Écran", path: "/Applications/Ecran.app", bundleID: "x.ecran"),
            AppEntry(name: "Телеграм", path: "/Applications/T.app", bundleID: "x.tg"),
            AppEntry(name: "Messages", path: "/System/Applications/Messages.app", bundleID: "com.apple.MobileSMS"),
            AppEntry(name: "Mail", path: "/System/Applications/Mail.app", bundleID: "com.apple.mail"),
        ]
        let sections = AppCatalogLogic.sections(entries)
        check(sections.first?.letter == "#", "'#' section comes first")
        check(sections.map(\.letter).contains("E") && !sections.map(\.letter).contains("É"), "accented names fold into A–Z")
        check(sections.last?.letter == "Т", "non-Latin scripts after Z")
        check(sections.first { $0.letter == "M" }?.apps.map(\.name) == ["Mail", "Messages"], "names sorted inside a section")

        check(AppSearch.rank(query: "saf", entries: entries).first?.name == "Safari", "prefix match first")
        check(AppSearch.rank(query: "settings", entries: entries).first?.name == "System Settings", "word-prefix match")
        check(AppSearch.rank(query: "vsc", entries: entries).first?.name == "Visual Studio Code", "initials match")
        check(AppSearch.rank(query: "monitor", entries: entries).first?.name == "Activity Monitor", "word match inside name")
        check(AppSearch.rank(query: "ecr", entries: entries).first?.name == "Écran", "diacritic-insensitive")
        check(AppSearch.rank(query: "m", entries: entries).prefix(2).map(\.name) == ["Mail", "Messages"], "ties: shorter name first")
        check(AppSearch.rank(query: "zzzz", entries: entries).isEmpty, "no match -> empty")
        check(!AppSearch.rank(query: "ma", entries: entries).contains { $0.name == "System Settings" }, "loose subsequence hidden when direct matches exist")
        check(AppSearch.rank(query: "sfr", entries: entries).first?.name == "Safari", "subsequence used when nothing else matches")
        check(AppSearch.rank(query: "  ", entries: entries).isEmpty, "blank query -> empty")
        let dupes = AppCatalogLogic.dedupe([entries[0], AppEntry(name: "Safari copy", path: "/Users/x/Applications/Safari.app", bundleID: "com.apple.safari")])
        check(dupes.count == 1 && dupes[0].path == "/Applications/Safari.app", "dedupe by bundle ID keeps the first root")
        check(AppCatalogLogic.searchRoots(home: "/Users/u").last == "/Users/u/Applications", "~/Applications is scanned")
    }

    // MARK: Tray

    private static func tray() {
        section("Tray logic")
        let us = InputSourceDescriptor(id: "com.apple.keylayout.US", name: "U.S.", languages: ["en"])
        let abc = InputSourceDescriptor(id: "com.apple.keylayout.ABC", name: "ABC", languages: ["en"])
        let ka = InputSourceDescriptor(id: "com.apple.keylayout.Georgian-QWERTY", name: "Georgian-QWERTY", languages: ["ka"])
        let ru = InputSourceDescriptor(id: "com.apple.keylayout.Russian", name: "Russian", languages: ["ru"])
        let enabled = [us, ka, abc, ru]
        check(InputSourceLabel.primary(for: us) == "ENG", "U.S. -> ENG")
        check(InputSourceLabel.primary(for: ka) == "KA", "Georgian -> KA")
        check(InputSourceLabel.primary(for: ru) == "RU", "Russian -> RU")
        check(InputSourceLabel.secondary(for: us, among: enabled) == "US", "U.S. and ABC both English -> second line US")
        check(InputSourceLabel.secondary(for: abc, among: enabled) == "ABC", "ABC second line")
        check(InputSourceLabel.secondary(for: ru, among: enabled) == nil, "unique language -> no second line")
        check(InputSourceLabel.next(after: ru.id, in: enabled)?.id == us.id, "cycling wraps around")
        check(InputSourceLabel.primary(for: InputSourceDescriptor(id: "com.x.keylayout.Dvorak", name: "Dvorak", languages: [])) == "DVO", "no language -> layout name")

        check(VolumeMath.adjusted(0.5, scrollDeltaY: 1) == 0.52, "scroll up raises 2%")
        check(VolumeMath.adjusted(0.01, scrollDeltaY: -3) == 0, "volume clamps at 0")
        check(VolumeMath.adjusted(0.99, scrollDeltaY: 100) == 1, "volume clamps at 1")
        check(VolumeMath.symbolName(volume: 0.8, muted: true) == "speaker.slash.fill", "muted glyph")
        check(VolumeMath.symbolName(volume: 0.5, muted: false) == "speaker.wave.2.fill", "mid volume glyph")
        check(VolumeMath.tooltip(volume: 0.42, muted: false, deviceName: "MacBook Pro Speakers") == "MacBook Pro Speakers: 42%", "volume tooltip")

        let b1 = BatteryState(percent: 87, isCharging: false, isPluggedIn: false)
        check(b1.tooltip == "87% remaining" && b1.symbolName == "battery.75", "battery on battery power")
        let b2 = BatteryState(percent: 50, isCharging: true, isPluggedIn: true)
        check(b2.tooltip == "50% available (plugged in, charging)" && b2.symbolName == "battery.100.bolt", "battery charging")
        let b3 = BatteryState(percent: 40, isCharging: false, isPluggedIn: false, minutesToEmpty: 135)
        check(b3.tooltip == "2 hr 15 min (40%) remaining", "battery time remaining")

        check(NetworkLogic.signalFraction(rssi: -50) == 1 && NetworkLogic.signalFraction(rssi: -80) == 0.1, "Wi-Fi bars from RSSI")
        check(NetworkLogic.symbolName(kind: .none) == "wifi.slash", "offline glyph")
    }

    // MARK: Clock and calendar

    private static func clockAndCalendar() {
        section("Clock and calendar")
        let us = Locale(identifier: "en_US")
        let utc = TimeZone(identifier: "UTC")!
        var comps = DateComponents()
        comps.year = 2026; comps.month = 12; comps.day = 24; comps.hour = 15; comps.minute = 5
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = utc
        let date = cal.date(from: comps)!
        let l12 = ClockFormat.lines(for: date, style: .h12, locale: us, timeZone: utc)
        check(l12.time == "3:05 PM", "12-hour time (got \(l12.time))")
        check(l12.date == "12/24/2026", "short date with 4-digit year (got \(l12.date))")
        let l24 = ClockFormat.lines(for: date, style: .h24, locale: us, timeZone: utc)
        check(l24.time == "15:05", "24-hour time")
        check(ClockFormat.uses24Hour(style: .system, locale: Locale(identifier: "en_GB")), "en_GB uses 24h")
        check(!ClockFormat.uses24Hour(style: .system, locale: us), "en_US uses 12h")
        let almost = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 0, minute: 0, second: 50))!
        check(abs(ClockFormat.secondsToNextMinute(from: almost) - 10) < 0.01, "minute timer aligns to the boundary")

        cal.firstWeekday = 1 // Sunday
        let grid = CalendarGrid.days(monthOf: date, today: date, calendar: cal)
        check(grid.count == 42, "6x7 grid")
        check(grid[0].day == 29 && !grid[0].inMonth, "Dec 2026 grid starts Sun Nov 29")
        check(grid[2].day == 1 && grid[2].inMonth, "Dec 1 2026 is a Tuesday")
        check(grid.filter(\.isToday).map(\.day) == [24], "today highlighted once")
        cal.firstWeekday = 2 // Monday
        let mon = CalendarGrid.days(monthOf: date, today: date, calendar: cal)
        check(mon[1].day == 1 && mon[1].inMonth, "Monday-first grid")
        check(CalendarGrid.weekdaySymbols(calendar: cal).first == "Mo", "weekday header follows first weekday")
    }

    // MARK: Show Desktop

    private static func showDesktop() {
        section("Show Desktop")
        func click(_ s: inout ShowDesktopState, _ visible: [Int32], active: Int32? = nil) -> ShowDesktopState.Action {
            s.toggle(visiblePIDs: visible, openPIDs: visible, activePID: active)
        }
        var s = ShowDesktopState()
        check(click(&s, []) == .none && !s.isShowingDesktop(openPIDs: []), "nothing visible -> no-op")
        check(click(&s, [1, 2, 3], active: 2) == .hide([1, 2, 3]), "first click hides visible apps")
        check(s.isShowingDesktop(openPIDs: []), "state remembers")
        s.appTerminated(3)
        check(click(&s, []) == .restore([2, 1], reactivate: 2), "second click restores exactly those apps, back to front")
        check(!s.isShowingDesktop(openPIDs: []), "state cleared after restore")
        _ = click(&s, [4], active: 9)
        check(s.previouslyActivePID == nil, "active app outside the hidden set isn't reactivated")

        s = ShowDesktopState()
        _ = click(&s, [1, 2, 3], active: 1)
        check(click(&s, [3]) == .restore([3, 2, 1], reactivate: 1), "an app that refused to hide doesn't block restoring")
        _ = click(&s, [1, 2, 3], active: 1)
        s.appUnhidden(3)
        check(!s.isShowingDesktop(openPIDs: [3]), "an app the user brought back is hidden by the next click")
        check(click(&s, [3], active: 3) == .hide([3]), "only that app is left to hide")
        check(click(&s, []) == .restore([2, 1, 3], reactivate: 3), "and the apps hidden earlier still come back")
        _ = click(&s, [1, 2])
        check(click(&s, [7], active: 7) == .hide([7]), "a newly opened app is hidden too")
        check(click(&s, []) == .restore([2, 1, 7], reactivate: 7), "nothing is forgotten")
        _ = s.toggle(visiblePIDs: [5, 6], openPIDs: [5], activePID: 5)
        check(s.toggle(visiblePIDs: [8], openPIDs: [], activePID: nil) == .restore([6, 5], reactivate: 5),
              "windowless apps don't stop the second click from restoring")
    }

    // MARK: Minimize animation

    private static func minimizeAnimation() {
        section("Minimize animation")
        typealias A = MinimizeAnimation
        check(A.Conditions().allow, "animates when nothing is in the way")
        let blockers: [(String, (inout A.Conditions) -> Void)] = [
            ("switched off", { $0.enabled = false }), ("no Accessibility", { $0.accessibility = false }),
            ("no Screen Recording", { $0.screenRecording = false }), ("Reduce Motion", { $0.reduceMotion = true }),
            ("full screen", { $0.fullScreen = true }), ("another Space or hidden", { $0.reachable = false }),
        ]
        for (name, block) in blockers {
            var c = A.Conditions()
            block(&c)
            check(!c.allow, "macOS's own animation: \(name)")
        }
        let button = CGRect(x: -1000, y: 0, width: 48, height: 40)
        let wide = A.target(window: CGRect(x: 0, y: 0, width: 960, height: 400), button: button)
        check(wide == CGRect(x: -1000, y: 10, width: 48, height: 20), "a wide window fits the button's width")
        let tall = A.target(window: CGRect(x: 5, y: 5, width: 400, height: 800), button: button)
        check(tall == CGRect(x: -986, y: 0, width: 20, height: 40), "a tall window fits the button's height")
        let window = CGRect(x: 100, y: 100, width: 200, height: 100)
        check(A.sameFrame(window, window.offsetBy(dx: 1, dy: 0)) && !A.sameFrame(window, window.offsetBy(dx: 3, dy: 0)), "a moved window is noticed")
        check(A.timeout < 1 && A.maxWait <= 0.1 && A.duration < A.timeout, "limits are short")

        let t = Date()
        var shelf = PictureShelf<String>(capacity: 2)
        shelf.save("a", for: 1, at: t)
        shelf.save("b", for: 2, at: t)
        shelf.save("b2", for: 2, at: t)
        check(shelf.ids == [1, 2] && shelf.picture(for: 2) == "b2", "a new picture replaces the window's old one")
        shelf.save("c", for: 3, at: t)
        check(shelf.ids == [2, 3] && shelf.picture(for: 1) == nil, "only a limited number is kept, the oldest goes first")
        shelf.keepOnly(minimized: [], at: t.addingTimeInterval(0.5))
        check(shelf.ids == [2, 3], "a window list from just before minimizing doesn't drop pictures")
        shelf.keepOnly(minimized: [3], at: t.addingTimeInterval(2))
        check(shelf.ids == [3], "a closed or restored window loses its picture")
        shelf.remove(3)
        check(shelf.ids.isEmpty, "a used picture is gone")
    }

    // MARK: Geometry

    private static func geometry() {
        section("Geometry")
        let screen = CGRect(x: -1512, y: 0, width: 1512, height: 982)
        let o = FlyoutPlacement.origin(anchorMidX: -1500, size: CGSize(width: 300, height: 400), screenFrame: screen, barHeight: 40)
        check(o == CGPoint(x: -1512, y: 40), "flyout clamps to the left edge of a display at negative x")
        let o2 = FlyoutPlacement.origin(anchorMidX: 1900, size: CGSize(width: 300, height: 400), screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080), barHeight: 40)
        check(o2.x == 1620, "flyout clamps to the right edge")
        check(ThumbnailLayout.fit(CGSize(width: 1600, height: 900), maxWidth: 200, maxHeight: 120) == CGSize(width: 200, height: 113), "thumbnail aspect fit (wide)")
        check(ThumbnailLayout.fit(CGSize(width: 600, height: 1200), maxWidth: 200, maxHeight: 120) == CGSize(width: 60, height: 120), "thumbnail aspect fit (tall)")
        check(ThumbnailLayout.columns(count: 20, itemWidth: 200, spacing: 8, screenWidth: 1512) == 7, "thumbnail columns limited by screen width")
    }
}
