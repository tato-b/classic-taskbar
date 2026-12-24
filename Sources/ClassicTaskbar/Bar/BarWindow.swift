import AppKit

/// The taskbar window: borderless, always on top, on every Space, never takes focus.
final class BarWindow: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        // Above normal windows and the (auto-hidden) Dock, below menus and our flyouts.
        level = .statusBar
        // No .fullScreenAuxiliary: like Win10, the bar stays out of full-screen apps.
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenDisallowsTiling]
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        isReleasedWhenClosed = false
        becomesKeyOnlyIfNeeded = true
        appearance = Theme.darkAppearance
        acceptsMouseMovedEvents = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// "Type here to search" box. Clicking opens Start with the search field focused.
final class SearchBoxView: HoverView {
    override func draw(_ dirtyRect: NSRect) {
        let box = bounds.insetBy(dx: 0, dy: 0)
        (isHovered ? NSColor(calibratedWhite: 1, alpha: 0.16) : NSColor(calibratedWhite: 1, alpha: 0.11)).setFill()
        box.fill()
        NSColor(calibratedWhite: 1, alpha: 0.12).setStroke()
        NSBezierPath(rect: box.insetBy(dx: 0.5, dy: 0.5)).stroke()
        if let glass = NSImage.glyph("magnifyingglass", size: 14) {
            glass.draw(in: NSRect(x: 12, y: (bounds.height - glass.size.height) / 2, width: glass.size.width, height: glass.size.height).integral)
        }
        let s = NSAttributedString(string: "Type here to search",
                                   attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: Theme.secondaryText])
        s.draw(at: NSPoint(x: 38, y: ((bounds.height - s.size().height) / 2).rounded()))
    }
}
