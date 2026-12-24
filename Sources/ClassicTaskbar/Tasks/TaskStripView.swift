import AppKit
import TaskbarCore

/// The row of taskbar buttons between Task View and the tray. Rebuilds from the model,
/// reusing button views so hover state survives refreshes, and handles drag-reordering.
@MainActor
final class TaskStripView: NSView {
    weak var buttonDelegate: TaskButtonDelegate?
    private(set) var buttons: [TaskButton] = []
    private var items: [TaskItem] = []
    private var mode: CombineMode = .always
    private var small = false
    private var dropIndex: Int?

    override var isFlipped: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func update(items: [TaskItem], mode: CombineMode, small: Bool) {
        self.items = items
        self.mode = mode
        self.small = small
        rebuild()
    }

    private static func slotID(_ s: TaskSlot) -> String {
        switch s.kind {
        case .app: return s.itemKey
        case .window(let id, let title): return "\(s.itemKey)#\(id)#\(id == 0 ? title : "")"
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize.width != frame.width
        super.setFrameSize(newSize)
        if changed { rebuild() }
    }

    private func rebuild() {
        guard !buttons.contains(where: \.isDragging) else { return } // don't yank a button mid-drag
        let slots = TaskLayout.slots(items: items, mode: mode, availableWidth: bounds.width, small: small)
        let byKey = Dictionary(items.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var existing = Dictionary(buttons.map { (Self.slotID($0.slot), $0) }, uniquingKeysWith: { a, _ in a })
        var newButtons: [TaskButton] = []
        for slot in slots {
            guard let item = byKey[slot.itemKey] else { continue }
            let id = Self.slotID(slot)
            let b: TaskButton
            if let old = existing.removeValue(forKey: id) {
                old.update(slot: slot, item: item)
                b = old
            } else {
                b = TaskButton(slot: slot, item: item)
                b.delegate = buttonDelegate
                addSubview(b)
            }
            b.small = small
            newButtons.append(b)
        }
        for (_, gone) in existing { gone.removeFromSuperview() }
        buttons = newButtons
        layoutButtons(animated: false)
    }

    private func layoutButtons(animated: Bool, skipping dragged: TaskButton? = nil) {
        var x: CGFloat = 0
        var gapPlaced = false
        let others = buttons.filter { $0 !== dragged }
        for (i, b) in others.enumerated() {
            if let d = dragged, let di = dropIndex, di == i, !gapPlaced {
                x += d.slot.width
                gapPlaced = true
            }
            let f = NSRect(x: x, y: 0, width: b.slot.width, height: bounds.height)
            if animated { b.animator().frame = f } else { b.frame = f }
            x += b.slot.width
        }
    }

    func button(forItemKey key: String) -> TaskButton? { buttons.first { $0.slot.itemKey == key } }

    // MARK: Drag reorder (called by the bar controller)

    func dragMoved(_ button: TaskButton, toX x: CGFloat) {
        let maxX = max(0, bounds.width - button.frame.width)
        button.setFrameOrigin(NSPoint(x: max(0, min(x, maxX)), y: 0))
        addSubview(button, positioned: .above, relativeTo: nil)
        let others = buttons.filter { $0 !== button }
        var mids: [CGFloat] = []
        var cx: CGFloat = 0
        for b in others { mids.append(cx + b.slot.width / 2); cx += b.slot.width }
        // Pinned buttons always come first, so keep the drop inside the dragged button's group.
        let pinnedCount = others.filter { $0.item.isPinned }.count
        var newIndex = TaskOrder.dropIndex(midpoints: mids, cursorX: button.frame.midX)
        newIndex = button.item.isPinned ? min(newIndex, pinnedCount) : max(newIndex, pinnedCount)
        if newIndex != dropIndex {
            dropIndex = newIndex
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.12
                layoutButtons(animated: true, skipping: button)
            }
        }
    }

    /// Returns the new visible order of item keys.
    func dragEnded(_ button: TaskButton) -> [String] {
        var order = buttons.filter { $0 !== button }
        let idx = min(dropIndex ?? order.count, order.count)
        order.insert(button, at: idx)
        dropIndex = nil
        buttons = order
        layoutButtons(animated: false)
        var seen = Set<String>()
        return order.map(\.slot.itemKey).filter { seen.insert($0).inserted }
    }
}
