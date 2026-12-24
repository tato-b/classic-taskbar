import AppKit
import TaskbarCore

/// Scans the application folders for the Start menu. Runs off the main thread and caches
/// the result; a rescan happens on open when the cache is older than a minute.
final class AppCatalog: @unchecked Sendable {
    private let lock = NSLock()
    private var cached: [AppEntry] = []
    private var scannedAt: Date?
    private var scanning = false

    var entries: [AppEntry] {
        lock.lock(); defer { lock.unlock() }
        return cached
    }

    /// Calls `completion` on the main queue with fresh entries (immediately if the cache is fresh).
    func load(maxAge: TimeInterval = 60, completion: @escaping @Sendable ([AppEntry]) -> Void) {
        lock.lock()
        let fresh = scannedAt.map { Date().timeIntervalSince($0) < maxAge } ?? false
        let current = cached
        let busy = scanning
        if !fresh && !busy { scanning = true }
        lock.unlock()
        if fresh { DispatchQueue.main.async { completion(current) }; return }
        if busy { return }
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            let list = AppCatalog.scan()
            lock.lock()
            cached = list
            scannedAt = Date()
            scanning = false
            lock.unlock()
            DispatchQueue.main.async { completion(list) }
        }
    }

    static func scan() -> [AppEntry] {
        let fm = FileManager.default
        var out: [AppEntry] = []
        func add(_ url: URL) {
            let bundle = Bundle(url: url)
            let id = bundle?.bundleIdentifier
            // Skip background-only helpers that happen to live in app folders.
            if let info = bundle?.infoDictionary, (info["LSBackgroundOnly"] as? Bool) == true { return }
            out.append(AppEntry(name: DefaultPins.displayName(for: url), path: url.path, bundleID: id))
        }
        for root in AppCatalogLogic.searchRoots(home: NSHomeDirectory()) {
            guard let items = try? fm.contentsOfDirectory(at: URL(fileURLWithPath: root), includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) else { continue }
            for url in items {
                if url.pathExtension == "app" { add(url); continue }
                // One level into plain folders (e.g. "/Applications/Some Suite/App.app").
                let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
                guard isDir, url.path != "/Applications/Utilities" else { continue }
                if let sub = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                    for s in sub where s.pathExtension == "app" { add(s) }
                }
            }
        }
        // Finder lives outside the scanned folders but belongs in Start.
        add(URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app"))
        return AppCatalogLogic.dedupe(out)
    }
}
