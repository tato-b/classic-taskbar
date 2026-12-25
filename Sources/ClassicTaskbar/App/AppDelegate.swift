import AppKit
import TaskbarCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var services: AppServices!
    private var bars: [String: BarController] = [:]
    private var startHotKey: HotKey?
    private var rebuildWork: DispatchWorkItem?
    private var lastDisplayKey = ""

    func applicationDidFinishLaunching(_ notification: Notification) {
        if anotherInstanceIsRunning() {
            NSLog("ClassicTaskbar: another instance is already running; exiting.")
            NSApp.terminate(nil)
            return
        }
        services = AppServices()
        let animator = MinimizeAnimator.shared
        animator.environment.isEnabled = { [services] in services!.settings.settings.animateMinimize }
        animator.environment.buttonFrame = { [weak self] window, pid, screen in
            self?.bars.values.first { $0.screen.frame == screen.frame }?.taskButtonFrame(window: window, pid: pid)
        }
        services.model.start()
        services.tray.start()
        rebuildBars()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRebuild() }
        }
        NotificationCenter.default.addObserver(forName: .taskbarSettingsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuildBarsIfDisplaySetChanged() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleRebuild() }
        }

        startHotKey = HotKey.controlEscape { [weak self] in
            MainActor.assumeIsolated { self?.toggleStartFromKeyboard() }
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated { self?.services.permissionsWindow.showIfNeededOnce() }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Re-opening the app (double-click in Finder while running) shows the settings window,
    /// since there is no menu bar icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        services?.showSettings()
        return false
    }

    private func anotherInstanceIsRunning() -> Bool {
        guard let id = Bundle.main.bundleIdentifier else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { $0.processIdentifier != me }
    }

    // MARK: Bars per display

    private func scheduleRebuild() {
        rebuildWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.rebuildBars() } }
        rebuildWork = work
        // Displays report several changes in a row while (re)connecting; settle first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    private func displayKey() -> String {
        let s = services.settings.settings
        return NSScreen.screens.map { screen in
            let uuid = DisplayInfo.uuid(for: screen) ?? "?"
            return "\(uuid)=\(s.barEnabled(forDisplay: uuid))@\(NSStringFromRect(screen.frame))"
        }.joined(separator: "|")
    }

    private func rebuildBarsIfDisplaySetChanged() {
        if displayKey() != lastDisplayKey { rebuildBars() }
    }

    private func rebuildBars() {
        FlyoutManager.shared.dismiss()
        lastDisplayKey = displayKey()
        let settings = services.settings.settings
        var wanted: [String: NSScreen] = [:]
        for screen in NSScreen.screens {
            guard let uuid = DisplayInfo.uuid(for: screen), settings.barEnabled(forDisplay: uuid) else { continue }
            wanted[uuid] = screen
        }
        // If the saved list matches no connected display, fall back to the main display.
        if wanted.isEmpty, let main = NSScreen.screens.first {
            wanted[DisplayInfo.uuid(for: main) ?? "main"] = main
        }
        for (uuid, bar) in bars where wanted[uuid] == nil {
            bar.close()
            bars[uuid] = nil
        }
        for (uuid, screen) in wanted {
            if let bar = bars[uuid] {
                if bar.screen.frame == screen.frame {
                    bar.reposition(on: screen)
                    continue
                }
                bar.close()
            }
            let bar = BarController(screen: screen, services: services)
            bar.show()
            bars[uuid] = bar
        }
    }

    private func toggleStartFromKeyboard() {
        guard let screen = StartMenuController.screenUnderMouse() else { return }
        let uuid = DisplayInfo.uuid(for: screen) ?? ""
        let target = bars[uuid]?.screen ?? bars.values.first?.screen ?? screen
        services.start.toggle(screen: target, anchor: nil)
    }
}
