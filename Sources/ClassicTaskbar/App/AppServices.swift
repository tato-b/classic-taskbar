import AppKit
import TaskbarCore

/// The shared, app-wide objects every bar uses.
@MainActor
final class AppServices {
    let settings: SettingsController
    let model: WindowModel
    let tray = TrayState()
    let flyouts: TrayFlyouts
    let start: StartMenuController
    let thumbnails: ThumbnailController
    let showDesktop = ShowDesktopController()
    lazy var settingsWindow = SettingsWindowController(services: self)
    lazy var permissionsWindow = PermissionsWindowController(services: self)

    /// `readOnly` (used by `--render-preview`) never writes settings or pinned files.
    init(readOnly: Bool = false) {
        settings = SettingsController(readOnly: readOnly)
        model = WindowModel(settings: settings)
        flyouts = TrayFlyouts(tray: tray, settings: settings)
        start = StartMenuController(settings: settings)
        thumbnails = ThumbnailController(model: model)
    }

    func showSettings() {
        FlyoutManager.shared.dismiss()
        settingsWindow.show()
    }

    func showPermissions() {
        FlyoutManager.shared.dismiss()
        permissionsWindow.show()
    }

    func quit() {
        NSApp.terminate(nil)
    }
}
