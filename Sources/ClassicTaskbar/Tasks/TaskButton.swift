import AppKit
import TaskbarCore

@MainActor
protocol TaskButtonDelegate: AnyObject {
    func taskButtonPressed(_ button: TaskButton)
    func taskButtonClicked(_ button: TaskButton, event: NSEvent)
    func taskButtonMiddleClicked(_ button: TaskButton)
    func taskButtonRightClicked(_ button: TaskButton, event: NSEvent)
    func taskButtonHoverChanged(_ button: TaskButton, hovering: Bool)
    func taskButtonDragBegan(_ button: TaskButton) -> Bool
    func taskButtonDragMoved(_ button: TaskButton, toX x: CGFloat)
    func taskButtonDragEnded(_ button: TaskButton)
}

/// One taskbar button: app icon (plus label in uncombined modes), running underline,
/// active background and the stacked look for multi-window apps.
final class TaskButton: HoverView {
    weak var delegate: TaskButtonDelegate?
    private(set) var slot: TaskSlot
    private(set) var item: TaskItem
    var small = false { didSet { needsDisplay = true } }
    /// True while the user drags this button.
    private(set) var isDragging = false
    private var mouseDownPoint: NSPoint?
    /// A drag that the bar refused (locked): releasing it must not count as a click.
    private var dragRefused = false
    private var dragOffset: CGFloat = 0

    init(slot: TaskSlot, item: TaskItem) {
        self.slot = slot
        self.item = item
        super.init(frame: .zero)
        updateTooltip()
        onHoverChange = { [weak self] hovering in
            guard let self else { return }
            self.delegate?.taskButtonHoverChanged(self, hovering: hovering)
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func update(slot: TaskSlot, item: TaskItem) {
        let changed = slot != self.slot || item != self.item
        self.slot = slot
        self.item = item
        if changed { updateTooltip(); needsDisplay = true }
    }

    private func updateTooltip() {
        switch slot.kind {
        case .app: toolTip = item.name
        case .window(_, let title): toolTip = title
        }
    }

    /// The window this button stands for in uncombined modes.
    var slotWindow: WindowInfo? {
        guard case .window(let id, let title) = slot.kind else { return nil }
        return item.windows.first { $0.id == id && (id != 0 || $0.title == title) }
    }

    private var looksActive: Bool {
        guard item.isActive, !item.isHidden else { return false }
        if let w = slotWindow { return item.windows.count == 1 || w.isOnScreen } // per-window: best effort
        return !item.visibleWindows.isEmpty || item.windows.isEmpty
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let active = looksActive
        let stacked = slot.kind == .app && item.windows.count > 1
        let bg: NSColor? = isPressed ? Theme.pressed
            : active ? (isHovered ? Theme.activeHover : Theme.activeBackground)
            : (isHovered || isDragging) ? Theme.hover : nil
        if let bg {
            bg.setFill()
            bounds.fill()
            if stacked {
                // A darker seam near the right edge makes the button look like stacked tiles.
                Theme.stackSeparator.setFill()
                NSRect(x: bounds.maxX - 5, y: 0, width: 1, height: bounds.height).fill()
            }
        }

        drawContent()

        guard item.isRunning else { return }
        let fullWidth = active || isHovered
        let inset: CGFloat = fullWidth ? 0 : 4
        let h = Theme.underlineHeight
        Theme.accent.setFill()
        if stacked {
            NSRect(x: inset, y: 0, width: bounds.width - inset - 6, height: h).fill()
            NSRect(x: bounds.width - 4, y: 0, width: 4 - (fullWidth ? 0 : 1), height: h).fill()
        } else {
            NSRect(x: inset, y: 0, width: bounds.width - inset * 2, height: h).fill()
        }
    }

    private func drawContent() {
        let iconSize: CGFloat = small ? 16 : 24
        let icon = IconCache.icon(forPath: item.path, bundleID: item.bundleID)
        let dim = !item.isRunning ? 1.0 : (item.isHidden ? 0.75 : 1.0)
        if slot.showsLabel {
            let x: CGFloat = 8
            let iconRect = NSRect(x: x, y: ((bounds.height - iconSize) / 2).rounded(), width: iconSize, height: iconSize)
            icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: dim)
            let textX = iconRect.maxX + 8
            let para = NSMutableParagraphStyle()
            para.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [.font: Theme.barFont, .foregroundColor: Theme.text, .paragraphStyle: para]
            let str = NSAttributedString(string: slot.label, attributes: attrs)
            let h = str.size().height
            str.draw(with: NSRect(x: textX, y: ((bounds.height - h) / 2).rounded() + 1, width: max(0, bounds.width - textX - 8), height: h),
                     options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
        } else {
            let s = min(iconSize, bounds.width - 6)
            let r = NSRect(x: ((bounds.width - s) / 2).rounded(), y: ((bounds.height - s) / 2).rounded(), width: s, height: s)
            icon.draw(in: r, from: .zero, operation: .sourceOver, fraction: dim)
        }
    }

    // MARK: Mouse


    override func mouseDown(with event: NSEvent) {
        isPressed = true
        dragRefused = false
        mouseDownPoint = superview?.convert(event.locationInWindow, from: nil)
        dragOffset = (mouseDownPoint?.x ?? 0) - frame.minX
        delegate?.taskButtonPressed(self)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, let sv = superview else { return }
        let p = sv.convert(event.locationInWindow, from: nil)
        if !isDragging {
            guard abs(p.x - start.x) > 5 else { return }
            guard delegate?.taskButtonDragBegan(self) == true else {
                mouseDownPoint = nil
                dragRefused = true
                isPressed = false
                return
            }
            isDragging = true
            isPressed = false
            delegate?.taskButtonHoverChanged(self, hovering: false)
        }
        delegate?.taskButtonDragMoved(self, toX: p.x - dragOffset)
    }

    override func mouseUp(with event: NSEvent) {
        isPressed = false
        mouseDownPoint = nil
        if isDragging {
            isDragging = false
            delegate?.taskButtonDragEnded(self)
            needsDisplay = true
            return
        }
        if !dragRefused, bounds.contains(convert(event.locationInWindow, from: nil)) {
            delegate?.taskButtonClicked(self, event: event)
        }
        dragRefused = false
    }

    override func rightMouseDown(with event: NSEvent) {
        delegate?.taskButtonRightClicked(self, event: event)
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 2 { delegate?.taskButtonMiddleClicked(self) }
    }
}
