import AppKit

/// Base for everything clickable on the bar: hover/pressed backgrounds, first-mouse clicks
/// (the bar never takes focus), and left/right/middle/scroll callbacks.
class HoverView: NSView {
    var onPress: (() -> Void)?
    var onClick: ((NSEvent) -> Void)?
    var onRightClick: ((NSEvent) -> Void)?
    var onMiddleClick: ((NSEvent) -> Void)?
    var onScroll: ((NSEvent) -> Void)?
    var onHoverChange: ((Bool) -> Void)?

    private(set) var isHovered = false { didSet { if oldValue != isHovered { needsDisplay = true; onHoverChange?(isHovered) } } }
    var isPressed = false { didSet { if oldValue != isPressed { needsDisplay = true } } }
    /// Draws the "open flyout / active" background.
    var isLit = false { didSet { if oldValue != isLit { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private var hoverArea: NSTrackingArea?

    /// Replaces only our own tracking area (the tooltip manager keeps its own) and resyncs
    /// the hover state, since moving a view under a still pointer sends no exit event.
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
        if let window, !isHiddenOrHasHiddenAncestor {
            let inside = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
            if !inside && isHovered { isHovered = false; isPressed = false }
        } else if isHovered {
            isHovered = false
        }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; isPressed = false }

    override func mouseDown(with event: NSEvent) {
        isPressed = true
        onPress?()
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        isPressed = false
        if inside { onClick?(event) }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let r = onRightClick { r(event) } else { super.rightMouseDown(with: event) }
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2, let m = onMiddleClick { m(event) } else { super.otherMouseUp(with: event) }
    }

    override func scrollWheel(with event: NSEvent) {
        if let s = onScroll { s(event) } else { super.scrollWheel(with: event) }
    }

    func backgroundColor() -> NSColor? {
        if isPressed { return Theme.pressed }
        if isLit { return isHovered ? Theme.activeHover : Theme.activeBackground }
        if isHovered { return Theme.hover }
        return nil
    }

    override func draw(_ dirtyRect: NSRect) {
        if let bg = backgroundColor() {
            bg.setFill()
            bounds.fill()
        }
    }

    /// The view's frame in screen coordinates, for anchoring flyouts.
    var screenFrame: NSRect {
        guard let window else { return .zero }
        return window.convertToScreen(convert(bounds, to: nil))
    }
}

/// A square bar button showing one white glyph (Start, Task View, search icon, tray icons).
final class GlyphButton: HoverView {
    var image: NSImage? { didSet { needsDisplay = true } }

    init(symbol: String, size: CGFloat = 15, tooltip: String? = nil) {
        super.init(frame: .zero)
        image = NSImage.glyph(symbol, size: size)
        toolTip = tooltip
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let image else { return }
        let s = image.size
        let r = NSRect(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2, width: s.width, height: s.height)
        image.draw(in: r.integral)
    }
}

/// A bar item that draws one or two centered lines of text (clock, input language).
final class TextButton: HoverView {
    var lines: [String] = [] { didSet { needsDisplay = true } }
    var font: NSFont = Theme.clockFont
    var secondaryFont: NSFont?

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let fonts = lines.indices.map { i -> NSFont in i == 0 ? font : (secondaryFont ?? font) }
        let attrs = zip(lines, fonts).map { line, f in
            NSAttributedString(string: line, attributes: [.font: f, .foregroundColor: Theme.text])
        }
        let lineGap: CGFloat = 1
        let total = attrs.reduce(0) { $0 + $1.size().height } + lineGap * CGFloat(max(0, attrs.count - 1))
        var y = (bounds.height + total) / 2
        for a in attrs {
            let s = a.size()
            y -= s.height
            a.draw(at: NSPoint(x: ((bounds.width - s.width) / 2).rounded(), y: y.rounded()))
            y -= lineGap
        }
    }

    /// Width needed for the text plus horizontal padding.
    func preferredWidth(padding: CGFloat = 8) -> CGFloat {
        let widths = lines.enumerated().map { i, line in
            NSAttributedString(string: line, attributes: [.font: i == 0 ? font : (secondaryFont ?? font)]).size().width
        }
        return ceil((widths.max() ?? 0) + padding * 2)
    }
}
