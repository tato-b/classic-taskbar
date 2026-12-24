import AppKit
import TaskbarCore

/// Opens and closes the Start menu on the right display.
@MainActor
final class StartMenuController {
    private let catalog = AppCatalog()
    private let settings: SettingsController
    private lazy var panel = StartMenuPanel(catalog: catalog, settings: settings)
    private var onClose: (() -> Void)?

    init(settings: SettingsController) {
        self.settings = settings
        catalog.load { _ in } // warm the cache so the first open is instant
    }

    var isOpen: Bool { FlyoutManager.shared.isShowing(panel) }

    /// Toggles Start on `screen`, left-aligned to the bar's left edge like Win10.
    func toggle(screen: NSScreen, anchor: HoverView?, initialText: String? = nil, onClose: (() -> Void)? = nil) {
        if isOpen && (initialText ?? "").isEmpty {
            FlyoutManager.shared.dismiss()
            return
        }
        show(screen: screen, anchor: anchor, initialText: initialText, onClose: onClose)
    }

    func show(screen: NSScreen, anchor: HoverView?, initialText: String?, onClose: (() -> Void)?) {
        let previous = self.onClose
        self.onClose = onClose
        if isOpen { previous?() }
        panel.anchorView = anchor
        panel.prepare(initialText: initialText)
        panel.place(anchor: anchor?.screenFrame ?? screen.frame, screen: screen, alignLeft: screen.frame.minX)
        panel.onDismiss = { [weak self] in
            self?.onClose?()
            self?.onClose = nil
        }
        FlyoutManager.shared.present(panel)
        panel.focusSearch()
    }

    /// The screen under the mouse, for the keyboard shortcut.
    static func screenUnderMouse() -> NSScreen? {
        let p = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main
    }
}
