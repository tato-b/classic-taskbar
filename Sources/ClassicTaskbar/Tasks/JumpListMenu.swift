import AppKit
import TaskbarCore

/// The right-click menu on a taskbar button, shaped like a Win10 jump list:
/// window list, app name (launch / new window), Pin/Unpin, Close window, Quit.
@MainActor
enum JumpListMenu {
    static func make(item: TaskItem, window: WindowInfo?, services: AppServices) -> NSMenu {
        let model = services.model
        let menu = NSMenu()
        menu.appearance = Theme.darkAppearance
        menu.autoenablesItems = false

        if item.windows.count > 1 || (item.windows.count == 1 && !item.windows[0].title.isEmpty) {
            let header = NSMenuItem(title: "Windows", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for w in item.windows {
                var title = w.title.isEmpty ? item.name : w.title
                if title.count > 60 { title = String(title.prefix(57)) + "…" }
                if w.isMinimized { title += "  (minimized)" } else if !w.isOnScreen { title += "  (other desktop)" }
                let mi = ClosureMenuItem(title: title) { TaskActions.activate(window: w, in: item, model: model) }
                mi.indentationLevel = 1
                menu.addItem(mi)
            }
            menu.addItem(.separator())
        }

        let appItem = ClosureMenuItem(title: item.name) {
            if item.isRunning { TaskActions.newWindow(item, model: model) } else { TaskActions.launch(item) }
        }
        appItem.image = resized(IconCache.icon(forPath: item.path, bundleID: item.bundleID), 16)
        appItem.toolTip = item.isRunning ? "Open a new window (Cmd+N)" : "Open"
        menu.addItem(appItem)

        let pinned = services.settings.isPinned(key: item.key)
        if pinned {
            menu.addItem(ClosureMenuItem(title: "Unpin from taskbar") { services.settings.unpin(key: item.key) })
        } else if let path = item.path {
            menu.addItem(ClosureMenuItem(title: "Pin to taskbar") {
                services.settings.pin(PinnedApp(bundleID: item.bundleID, path: path, name: item.name))
            })
        }

        if item.isRunning {
            if let w = window ?? (item.windows.count == 1 ? item.windows.first : nil) {
                let close = ClosureMenuItem(title: "Close window") {
                    if !TaskActions.close(window: w, model: model) {
                        // No Accessibility (or no close button). Quitting is only equivalent
                        // when this is the app's only window.
                        if item.windows.count == 1 { TaskActions.quit(item, model: model) } else { NSSound.beep() }
                    }
                }
                menu.addItem(close)
            }
            // Always offer a full quit: closing the last window leaves most Mac apps running.
            menu.addItem(.separator())
            menu.addItem(ClosureMenuItem(title: "Quit \(item.name)") { TaskActions.quit(item, model: model) })
        }
        return menu
    }

    private static func resized(_ image: NSImage, _ size: CGFloat) -> NSImage {
        let img = image.copy() as! NSImage
        img.size = NSSize(width: size, height: size)
        return img
    }
}
