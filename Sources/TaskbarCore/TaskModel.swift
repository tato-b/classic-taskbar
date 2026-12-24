import Foundation
import CoreGraphics

/// Builds the identity used to combine pinned entries, running instances and windows
/// into a single taskbar button.
public enum TaskKey {
    public static func make(bundleID: String?, path: String?, pid: Int32?) -> String {
        if let b = bundleID, !b.isEmpty { return "bundle:" + b.lowercased() }
        if let p = path, !p.isEmpty { return "path:" + p }
        return "pid:\(pid ?? 0)"
    }
}

/// A running app with a regular activation policy (the kind that gets a taskbar button).
public struct RunningAppInfo: Equatable, Sendable {
    public var pid: Int32
    public var bundleID: String?
    public var name: String
    public var path: String?
    public var isActive: Bool
    public var isHidden: Bool

    public init(pid: Int32, bundleID: String?, name: String, path: String?, isActive: Bool, isHidden: Bool) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.isActive = isActive
        self.isHidden = isHidden
    }

    public var key: String { TaskKey.make(bundleID: bundleID, path: path, pid: pid) }
}

/// One app window, merged from the Accessibility API and the CoreGraphics window list.
public struct WindowInfo: Equatable, Hashable, Sendable {
    public enum Source: String, Sendable { case ax, cg, both }

    /// CGWindowID, or 0 when the window is known only through Accessibility without an ID.
    public var id: UInt32
    public var pid: Int32
    public var title: String
    public var bounds: CGRect
    public var isMinimized: Bool
    /// Visible on the current Space (not minimized, not hidden, not on another Space).
    public var isOnScreen: Bool
    public var source: Source

    public init(id: UInt32, pid: Int32, title: String, bounds: CGRect, isMinimized: Bool, isOnScreen: Bool, source: Source) {
        self.id = id
        self.pid = pid
        self.title = title
        self.bounds = bounds
        self.isMinimized = isMinimized
        self.isOnScreen = isOnScreen
        self.source = source
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(pid)
        hasher.combine(title)
    }
}

/// A taskbar button's worth of state: one app, pinned and/or running, with its windows.
public struct TaskItem: Equatable, Sendable {
    public var key: String
    public var bundleID: String?
    public var name: String
    public var path: String?
    public var pids: [Int32]
    public var isPinned: Bool
    public var isActive: Bool
    public var isHidden: Bool
    public var windows: [WindowInfo]

    public init(key: String, bundleID: String?, name: String, path: String?, pids: [Int32], isPinned: Bool,
                isActive: Bool, isHidden: Bool, windows: [WindowInfo]) {
        self.key = key
        self.bundleID = bundleID
        self.name = name
        self.path = path
        self.pids = pids
        self.isPinned = isPinned
        self.isActive = isActive
        self.isHidden = isHidden
        self.windows = windows
    }

    public var isRunning: Bool { !pids.isEmpty }
    /// Windows that are neither minimized nor on another Space.
    public var visibleWindows: [WindowInfo] { windows.filter { $0.isOnScreen && !$0.isMinimized } }
    public var hasMultipleWindows: Bool { windows.count > 1 }
}

/// A window as reported by the Accessibility API.
public struct AXWindowRecord: Equatable, Sendable {
    public var windowID: UInt32?
    public var pid: Int32
    public var title: String
    public var subrole: String?
    public var isMinimized: Bool
    public var frame: CGRect

    public init(windowID: UInt32?, pid: Int32, title: String, subrole: String?, isMinimized: Bool, frame: CGRect) {
        self.windowID = windowID
        self.pid = pid
        self.title = title
        self.subrole = subrole
        self.isMinimized = isMinimized
        self.frame = frame
    }

    /// Standard document windows and dialogs get buttons; palettes, sheets and popovers don't.
    /// Tiny windows (helper or overlay windows that still report a standard subrole) are
    /// skipped, using the same size floor as the CoreGraphics filter.
    public var isTaskWindow: Bool {
        guard frame.width >= 100 && frame.height >= 50 else { return false }
        guard let s = subrole else { return true }
        return s == "AXStandardWindow" || s == "AXDialog"
    }
}

/// A window as reported by `CGWindowListCopyWindowInfo`.
public struct CGWindowRecord: Equatable, Sendable {
    public var id: UInt32
    public var pid: Int32
    public var layer: Int
    public var alpha: Double
    public var bounds: CGRect
    public var title: String?
    public var ownerName: String?
    public var isOnScreen: Bool

    public init(id: UInt32, pid: Int32, layer: Int, alpha: Double, bounds: CGRect, title: String?, ownerName: String?, isOnScreen: Bool) {
        self.id = id
        self.pid = pid
        self.layer = layer
        self.alpha = alpha
        self.bounds = bounds
        self.title = title
        self.ownerName = ownerName
        self.isOnScreen = isOnScreen
    }

    /// Parses one dictionary from `CGWindowListCopyWindowInfo`. Keys are the documented
    /// `kCGWindow*` names; they are spelled out so this file needs only Foundation.
    public init?(dictionary d: [String: Any]) {
        guard let id = (d["kCGWindowNumber"] as? NSNumber)?.uint32Value,
              let pid = (d["kCGWindowOwnerPID"] as? NSNumber)?.int32Value else { return nil }
        self.id = id
        self.pid = pid
        self.layer = (d["kCGWindowLayer"] as? NSNumber)?.intValue ?? 0
        self.alpha = (d["kCGWindowAlpha"] as? NSNumber)?.doubleValue ?? 1
        if let b = d["kCGWindowBounds"] as? [String: Any] {
            let x = (b["X"] as? NSNumber)?.doubleValue ?? 0
            let y = (b["Y"] as? NSNumber)?.doubleValue ?? 0
            let w = (b["Width"] as? NSNumber)?.doubleValue ?? 0
            let h = (b["Height"] as? NSNumber)?.doubleValue ?? 0
            self.bounds = CGRect(x: x, y: y, width: w, height: h)
        } else {
            self.bounds = .zero
        }
        self.title = d["kCGWindowName"] as? String
        self.ownerName = d["kCGWindowOwnerName"] as? String
        self.isOnScreen = (d["kCGWindowIsOnscreen"] as? NSNumber)?.boolValue ?? false
    }

    /// Normal-level, visible-sized, non-transparent windows. Everything else (menus, overlays,
    /// status items, 1x1 helper windows) is ignored.
    public var looksLikeAppWindow: Bool {
        layer == 0 && alpha > 0.01 && bounds.width >= 100 && bounds.height >= 50
    }
}

public enum WindowMerger {
    /// Combines the two window sources into the list the taskbar shows.
    ///
    /// - `ax`: windows from apps whose Accessibility query succeeded (current Space + minimized).
    /// - `axPIDs`: the apps for which the AX query succeeded, so AX is authoritative for them
    ///   on the current Space.
    /// - `cg`: the full CoreGraphics list (all Spaces).
    /// - `regularPIDs`: apps that get taskbar buttons.
    public static func merge(ax: [AXWindowRecord], axPIDs: Set<Int32>, cg: [CGWindowRecord], regularPIDs: Set<Int32>) -> [WindowInfo] {
        var result: [WindowInfo] = []
        var seenIDs = Set<UInt32>()
        var seenTitles = Set<String>()
        let cgByID = Dictionary(cg.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })

        for w in ax where regularPIDs.contains(w.pid) && w.isTaskWindow {
            let id = w.windowID ?? 0
            if id != 0 {
                if seenIDs.contains(id) { continue }
                seenIDs.insert(id)
            }
            let cgRecord = id != 0 ? cgByID[id] : nil
            let onScreen = !w.isMinimized && (cgRecord?.isOnScreen ?? true)
            var title = w.title
            if title.isEmpty, let t = cgRecord?.title { title = t }
            result.append(WindowInfo(id: id, pid: w.pid, title: title, bounds: cgRecord?.bounds ?? w.frame,
                                     isMinimized: w.isMinimized, isOnScreen: onScreen,
                                     source: cgRecord == nil ? .ax : .both))
            seenTitles.insert("\(w.pid)|\(title)")
        }

        for r in cg where regularPIDs.contains(r.pid) && r.looksLikeAppWindow && !seenIDs.contains(r.id) {
            let title = r.title ?? ""
            if r.isOnScreen {
                // On the current Space AX already listed every real window of a trusted app;
                // anything extra is an overlay or helper window.
                if axPIDs.contains(r.pid) { continue }
            } else {
                // Off-screen windows (other Spaces, minimized, hidden) are only trusted when they
                // have a title; untitled off-screen windows are almost always helpers.
                if title.isEmpty { continue }
                if seenTitles.contains("\(r.pid)|\(title)") { continue }
            }
            seenIDs.insert(r.id)
            seenTitles.insert("\(r.pid)|\(title)")
            result.append(WindowInfo(id: r.id, pid: r.pid, title: title, bounds: r.bounds,
                                     isMinimized: false, isOnScreen: r.isOnScreen, source: .cg))
        }
        return result
    }
}

public enum TaskListBuilder {
    /// Pinned apps first (in pinned order), then running unpinned apps in session order,
    /// then anything new in launch order. Instances of the same app combine into one item.
    public static func build(pinned: [PinnedApp], running: [RunningAppInfo], windows: [WindowInfo], sessionOrder: [String]) -> [TaskItem] {
        var items: [TaskItem] = []
        var indexByKey: [String: Int] = [:]

        for p in pinned where indexByKey[p.key] == nil {
            indexByKey[p.key] = items.count
            items.append(TaskItem(key: p.key, bundleID: p.bundleID, name: p.name, path: p.path, pids: [],
                                  isPinned: true, isActive: false, isHidden: false, windows: []))
        }

        var newRunning: [TaskItem] = []
        var newIndex: [String: Int] = [:]
        for app in running {
            let key = app.key
            if let i = indexByKey[key] {
                items[i].pids.append(app.pid)
                items[i].isActive = items[i].isActive || app.isActive
                if items[i].path == nil { items[i].path = app.path }
                items[i].isHidden = items[i].pids.count == 1 ? app.isHidden : (items[i].isHidden && app.isHidden)
            } else if let i = newIndex[key] {
                newRunning[i].pids.append(app.pid)
                newRunning[i].isActive = newRunning[i].isActive || app.isActive
                newRunning[i].isHidden = newRunning[i].isHidden && app.isHidden
            } else {
                newIndex[key] = newRunning.count
                newRunning.append(TaskItem(key: key, bundleID: app.bundleID, name: app.name, path: app.path,
                                           pids: [app.pid], isPinned: false, isActive: app.isActive,
                                           isHidden: app.isHidden, windows: []))
            }
        }

        // Unpinned running apps keep their position for the session.
        let rank = Dictionary(sessionOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let launchIndex = Dictionary(newRunning.enumerated().map { ($1.key, $0) }, uniquingKeysWith: { a, _ in a })
        newRunning.sort { a, b in
            switch (rank[a.key], rank[b.key]) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return launchIndex[a.key]! < launchIndex[b.key]!
            }
        }
        items.append(contentsOf: newRunning)

        // Attach windows to the item that owns their process, oldest window first (IDs grow).
        var itemForPID: [Int32: Int] = [:]
        for (i, item) in items.enumerated() { for pid in item.pids { itemForPID[pid] = i } }
        for w in windows {
            if let i = itemForPID[w.pid] { items[i].windows.append(w) }
        }
        for i in items.indices {
            items[i].windows.sort { a, b in
                if a.id == 0 || b.id == 0 { return a.id != 0 }
                return a.id < b.id
            }
        }
        return items
    }
}

public enum TaskOrder {
    /// Session order after a refresh: keep known running keys in place, append new ones,
    /// drop apps that quit.
    public static func updatedSessionOrder(_ existing: [String], runningUnpinnedKeys: [String]) -> [String] {
        let running = Set(runningUnpinnedKeys)
        var order = existing.filter { running.contains($0) }
        var seen = Set(order)
        for k in runningUnpinnedKeys where !seen.contains(k) {
            order.append(k)
            seen.insert(k)
        }
        return order
    }

    /// Moves `key` to `index` in `order` (index is in the final array's coordinates).
    public static func move(_ order: [String], key: String, to index: Int) -> [String] {
        guard let from = order.firstIndex(of: key) else { return order }
        var o = order
        o.remove(at: from)
        let clamped = max(0, min(index, o.count))
        o.insert(key, at: clamped)
        return o
    }

    /// After a drag, the visible order is split back into the persisted pinned order and the
    /// in-memory session order for unpinned apps.
    public static func split(visibleOrder: [String], pinned: [PinnedApp]) -> (pinned: [PinnedApp], session: [String]) {
        let pinnedByKey = Dictionary(pinned.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        var newPinned: [PinnedApp] = []
        var session: [String] = []
        for k in visibleOrder {
            if let p = pinnedByKey[k] { newPinned.append(p) } else { session.append(k) }
        }
        // Pinned entries not on screen (should not happen) keep their relative order at the end.
        let placed = Set(newPinned.map(\.key))
        newPinned.append(contentsOf: pinned.filter { !placed.contains($0.key) })
        return (newPinned, session)
    }

    /// The drop index for a drag, given the button midpoints and the cursor x.
    public static func dropIndex(midpoints: [CGFloat], cursorX: CGFloat) -> Int {
        var i = 0
        for m in midpoints where cursorX > m { i += 1 }
        return i
    }
}
