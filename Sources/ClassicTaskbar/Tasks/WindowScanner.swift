import AppKit
import TaskbarCore

/// What one scan of the window system found. AX elements are kept so a thumbnail click can
/// raise exactly that window later.
struct WindowScanResult: @unchecked Sendable {
    var windows: [WindowInfo] = []
    var elementsByID: [CGWindowID: AXUIElement] = [:]
    /// For AX windows whose ID couldn't be read: "pid|title" -> element.
    var elementsByTitle: [String: AXUIElement] = [:]
    var axPIDs: Set<pid_t> = []

    func element(for window: WindowInfo) -> AXUIElement? {
        if window.id != 0, let e = elementsByID[window.id] { return e }
        return elementsByTitle["\(window.pid)|\(window.title)"]
    }
}

enum WindowScanner {
    /// Reads the CoreGraphics window list (all Spaces, no permission needed for IDs and
    /// bounds; titles need Screen Recording) and, when trusted, each app's AX windows.
    /// Safe to call off the main thread.
    static func scan(regularPIDs: [pid_t], useAX: Bool) -> WindowScanResult {
        var result = WindowScanResult()
        let pidSet = Set(regularPIDs)

        let options: CGWindowListOption = [.optionAll, .excludeDesktopElements]
        let raw = (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []
        let cg = raw.compactMap(CGWindowRecord.init(dictionary:)).filter { pidSet.contains($0.pid) }

        var axRecords: [AXWindowRecord] = []
        if useAX {
            for pid in regularPIDs {
                guard let windows = AX.windows(of: pid) else { continue }
                result.axPIDs.insert(pid)
                for w in windows {
                    let box = AX.record(w, pid: pid)
                    axRecords.append(AXWindowRecord(windowID: box.id, pid: pid, title: box.title, subrole: box.subrole,
                                                    isMinimized: box.minimized, frame: box.frame))
                    if let id = box.id { result.elementsByID[id] = w } else { result.elementsByTitle["\(pid)|\(box.title)"] = w }
                }
            }
        }

        result.windows = WindowMerger.merge(ax: axRecords, axPIDs: result.axPIDs, cg: cg, regularPIDs: pidSet)
        return result
    }

    /// Snapshot of the apps that get taskbar buttons. Main thread (NSWorkspace).
    @MainActor
    static func regularApps() -> [NSRunningApplication] {
        let me = ProcessInfo.processInfo.processIdentifier
        return NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isTerminated
        }
    }

    @MainActor
    static func info(for app: NSRunningApplication, frontmostPID: pid_t?) -> RunningAppInfo {
        RunningAppInfo(pid: app.processIdentifier,
                       bundleID: app.bundleIdentifier,
                       name: app.localizedName ?? app.bundleURL?.deletingPathExtension().lastPathComponent ?? "App",
                       path: app.bundleURL?.path,
                       isActive: app.processIdentifier == frontmostPID,
                       isHidden: app.isHidden)
    }
}
