import Foundation
import CoreGraphics

/// One taskbar button slot produced by the layout.
public struct TaskSlot: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The whole app (combined). Click behavior depends on the window count.
        case app
        /// A single window of the app (uncombined modes).
        case window(UInt32, title: String)
    }

    public var itemKey: String
    public var kind: Kind
    public var width: CGFloat
    public var showsLabel: Bool
    public var label: String

    public init(itemKey: String, kind: Kind, width: CGFloat, showsLabel: Bool, label: String) {
        self.itemKey = itemKey
        self.kind = kind
        self.width = width
        self.showsLabel = showsLabel
        self.label = label
    }
}

public enum TaskLayout {
    public static func iconButtonWidth(small: Bool) -> CGFloat { small ? 34 : 48 }
    public static func labeledButtonWidth(small: Bool) -> CGFloat { small ? 150 : 170 }
    public static let minimumButtonWidth: CGFloat = 24

    /// Lays out the buttons for the given mode inside `availableWidth`.
    public static func slots(items: [TaskItem], mode: CombineMode, availableWidth: CGFloat, small: Bool) -> [TaskSlot] {
        switch mode {
        case .always:
            return fit(combined(items, small: small, labeled: false), availableWidth: availableWidth)
        case .never:
            return fit(perWindow(items, small: small), availableWidth: availableWidth)
        case .whenFull:
            let windows = perWindow(items, small: small)
            if totalWidth(windows) <= availableWidth { return windows }
            let labeledApps = combined(items, small: small, labeled: true)
            if totalWidth(labeledApps) <= availableWidth { return labeledApps }
            return fit(combined(items, small: small, labeled: false), availableWidth: availableWidth)
        }
    }

    public static func totalWidth(_ slots: [TaskSlot]) -> CGFloat {
        slots.reduce(0) { $0 + $1.width }
    }

    static func combined(_ items: [TaskItem], small: Bool, labeled: Bool) -> [TaskSlot] {
        items.map { item in
            let showLabel = labeled && item.isRunning
            return TaskSlot(itemKey: item.key, kind: .app,
                            width: showLabel ? labeledButtonWidth(small: small) : iconButtonWidth(small: small),
                            showsLabel: showLabel, label: item.name)
        }
    }

    static func perWindow(_ items: [TaskItem], small: Bool) -> [TaskSlot] {
        var out: [TaskSlot] = []
        for item in items {
            if item.windows.isEmpty {
                // Pinned but not running: icon only. Running without windows: labeled with the app name.
                let labeled = item.isRunning
                out.append(TaskSlot(itemKey: item.key, kind: .app,
                                    width: labeled ? labeledButtonWidth(small: small) : iconButtonWidth(small: small),
                                    showsLabel: labeled, label: item.name))
            } else {
                for w in item.windows {
                    let title = w.title.isEmpty ? item.name : w.title
                    out.append(TaskSlot(itemKey: item.key, kind: .window(w.id, title: title),
                                        width: labeledButtonWidth(small: small), showsLabel: true, label: title))
                }
            }
        }
        return out
    }

    /// Shrinks all buttons evenly when they don't fit. Labels are dropped once a button gets
    /// narrower than an icon button.
    static func fit(_ slots: [TaskSlot], availableWidth: CGFloat) -> [TaskSlot] {
        let total = totalWidth(slots)
        guard total > availableWidth, !slots.isEmpty, availableWidth > 0 else { return slots }
        let scale = availableWidth / total
        return slots.map { s in
            var t = s
            t.width = max(minimumButtonWidth, (s.width * scale).rounded(.down))
            if t.width < 60 { t.showsLabel = false }
            return t
        }
    }
}

/// Where a flyout (Start, volume, calendar, thumbnails) goes: above the bar, centered on the
/// anchor where possible, clamped inside the screen.
public enum FlyoutPlacement {
    public static func origin(anchorMidX: CGFloat, size: CGSize, screenFrame: CGRect, barHeight: CGFloat, alignLeftTo: CGFloat? = nil) -> CGPoint {
        var x = alignLeftTo ?? (anchorMidX - size.width / 2)
        x = min(x, screenFrame.maxX - size.width)
        x = max(x, screenFrame.minX)
        let y = screenFrame.minY + barHeight
        return CGPoint(x: x.rounded(), y: y.rounded())
    }
}

public enum ThumbnailLayout {
    /// Aspect-fits a window into the thumbnail box.
    public static func fit(_ size: CGSize, maxWidth: CGFloat, maxHeight: CGFloat) -> CGSize {
        guard size.width > 0, size.height > 0 else { return CGSize(width: maxWidth, height: maxHeight * 0.6) }
        let scale = min(maxWidth / size.width, maxHeight / size.height)
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    /// Columns for the thumbnail strip: as many as fit on the screen, up to `count`.
    public static func columns(count: Int, itemWidth: CGFloat, spacing: CGFloat, screenWidth: CGFloat) -> Int {
        guard count > 0 else { return 0 }
        let maxCols = max(1, Int((screenWidth - spacing) / (itemWidth + spacing)))
        return min(count, maxCols)
    }
}
