import AppKit
import TaskbarCore

/// The strip of window cards above a taskbar button.
@MainActor
final class ThumbnailPanel: FlyoutPanel {
    static let cardSize = NSSize(width: 216, height: 158)
    static let imageSize = NSSize(width: 200, height: 118)
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 8

    var onHover: ((Bool) -> Void)?
    var onPress: ((WindowInfo) -> Void)?
    var onActivate: ((WindowInfo) -> Void)?
    var onClose: ((WindowInfo) -> Void)?
    var onDismissed: (() -> Void)?
    private(set) var isPointerInside = false
    private(set) var generation = 0
    private var cards: [ThumbnailCard] = []

    var windowIDs: [UInt32] { cards.map(\.windowInfo.id) }

    init() {
        super.init(size: NSSize(width: 240, height: 180))
        onDismiss = { [weak self] in
            self?.isPointerInside = false
            self?.onDismissed?()
        }
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        body.addTrackingArea(tracking)
    }

    override func mouseEntered(with event: NSEvent) { isPointerInside = true; onHover?(true) }
    override func mouseExited(with event: NSEvent) { isPointerInside = false; onHover?(false) }

    func configure(item: TaskItem, windows allWindows: [WindowInfo], previews: Bool, screen: NSScreen) {
        generation += 1
        cards.forEach { $0.removeFromSuperview() }
        let cols = ThumbnailLayout.columns(count: allWindows.count, itemWidth: Self.cardSize.width, spacing: Self.spacing, screenWidth: screen.frame.width - 16)
        // Never taller than the space above the bar; extra windows stay in the right-click list.
        let maxRows = max(1, Int((screen.frame.height - AppInfo.barHeight - 40) / (Self.cardSize.height + Self.spacing)))
        let windows = Array(allWindows.prefix(maxRows * max(1, cols)))
        let rows = Int(ceil(Double(windows.count) / Double(max(1, cols))))
        let width = CGFloat(cols) * Self.cardSize.width + CGFloat(cols - 1) * Self.spacing + Self.padding * 2
        let height = CGFloat(rows) * Self.cardSize.height + CGFloat(rows - 1) * Self.spacing + Self.padding * 2
        setContentSize(NSSize(width: width, height: height))

        let icon = IconCache.icon(forPath: item.path, bundleID: item.bundleID)
        cards = windows.enumerated().map { i, w in
            let col = i % cols, row = i / cols
            let frame = NSRect(x: Self.padding + CGFloat(col) * (Self.cardSize.width + Self.spacing),
                               y: height - Self.padding - CGFloat(row + 1) * Self.cardSize.height - CGFloat(row) * Self.spacing,
                               width: Self.cardSize.width, height: Self.cardSize.height)
            let card = ThumbnailCard(frame: frame, window: w, appName: item.name, icon: icon, previews: previews,
                                     canClose: AX.isTrusted)
            card.onPress = { [weak self, weak card] in if let card { self?.onPress?(card.windowInfo) } }
            card.onActivate = { [weak self, weak card] in if let card { self?.onActivate?(card.windowInfo) } }
            card.onClose = { [weak self, weak card] in if let card { self?.onClose?(card.windowInfo) } }
            body.addSubview(card)
            return card
        }
    }

    func update(windows: [WindowInfo], appName: String) {
        for (card, w) in zip(cards, windows) where card.windowInfo != w {
            card.windowInfo = w
        }
    }

    func setImage(_ image: CGImage, for id: UInt32) {
        cards.first { $0.windowInfo.id == id }?.preview = NSImage(cgImage: image, size: .zero)
    }
}

/// One window card: icon + title row with a close button, and the preview below.
final class ThumbnailCard: HoverView {
    var windowInfo: WindowInfo {
        didSet {
            toolTip = windowInfo.title.isEmpty ? appName : windowInfo.title
            needsDisplay = true
        }
    }
    private let appName: String
    private let icon: NSImage
    private let previews: Bool
    private let closeButton: CloseButton
    var preview: NSImage? { didSet { needsDisplay = true } }
    var onActivate: (() -> Void)?
    var onClose: (() -> Void)?

    init(frame: NSRect, window: WindowInfo, appName: String, icon: NSImage, previews: Bool, canClose: Bool) {
        self.windowInfo = window
        self.appName = appName
        self.icon = icon
        self.previews = previews
        self.closeButton = CloseButton()
        super.init(frame: frame)
        closeButton.frame = NSRect(x: frame.width - 30, y: frame.height - 30, width: 30, height: 30)
        closeButton.isHidden = true
        closeButton.isEnabled = canClose
        closeButton.toolTip = canClose ? "Close" : "Closing windows needs Accessibility permission"
        closeButton.onClick = { [weak self] _ in self?.onClose?() }
        addSubview(closeButton)
        onClick = { [weak self] _ in self?.onActivate?() }
        onMiddleClick = { [weak self] _ in self?.onClose?() } // Win10: middle-click a preview closes it
        onHoverChange = { [weak self] h in self?.closeButton.isHidden = !h }
        toolTip = window.title.isEmpty ? appName : window.title
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        (isHovered ? Theme.cardHover : Theme.cardBackground).setFill()
        bounds.fill()

        let titleH: CGFloat = 30
        let iconRect = NSRect(x: 8, y: bounds.height - titleH + 7, width: 16, height: 16)
        icon.draw(in: iconRect)
        var title = windowInfo.title.isEmpty ? appName : windowInfo.title
        if windowInfo.isMinimized { title += " (minimized)" }
        let para = NSMutableParagraphStyle()
        para.lineBreakMode = .byTruncatingTail
        let s = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: Theme.text, .paragraphStyle: para])
        s.draw(with: NSRect(x: 30, y: bounds.height - titleH + 8, width: bounds.width - 30 - 32, height: 16), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])

        let area = NSRect(x: 8, y: 8, width: bounds.width - 16, height: bounds.height - titleH - 12)
        if let preview {
            let fit = ThumbnailLayout.fit(preview.size, maxWidth: area.width, maxHeight: area.height)
            let r = NSRect(x: area.midX - fit.width / 2, y: area.midY - fit.height / 2, width: fit.width, height: fit.height)
            preview.draw(in: r.integral)
        } else {
            // No preview (no Screen Recording, minimized, or still loading): a big app icon.
            let s: CGFloat = previews && !windowInfo.isMinimized ? 40 : 56
            icon.draw(in: NSRect(x: area.midX - s / 2, y: area.midY - s / 2, width: s, height: s), from: .zero, operation: .sourceOver, fraction: 0.9)
        }
    }
}

/// The (x) on a preview; turns red on hover like Win10.
final class CloseButton: HoverView {
    var isEnabled = true

    override func draw(_ dirtyRect: NSRect) {
        if isHovered && isEnabled {
            NSColor(srgbRed: 0.91, green: 0.07, blue: 0.14, alpha: 1).setFill()
            bounds.fill()
        }
        let img = NSImage.glyph("xmark", size: 11, weight: .medium)
        if let img {
            let r = NSRect(x: (bounds.width - img.size.width) / 2, y: (bounds.height - img.size.height) / 2, width: img.size.width, height: img.size.height)
            img.draw(in: r.integral, from: .zero, operation: .sourceOver, fraction: isEnabled ? 1 : 0.4)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard isEnabled else { return }
        super.mouseUp(with: event)
    }
}
