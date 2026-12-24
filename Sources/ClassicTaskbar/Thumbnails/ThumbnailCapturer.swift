import AppKit
import ScreenCaptureKit

/// Window previews through ScreenCaptureKit. Never called without Screen Recording
/// permission (it would trigger the system prompt), and results are cached briefly so
/// moving between buttons doesn't recapture.
@MainActor
final class ThumbnailCapturer {
    private var cache: [CGWindowID: (image: CGImage, at: Date)] = [:]
    private var content: SCShareableContent?
    private var contentAt: Date?
    /// One shared query when several previews ask at once.
    private var contentTask: Task<SCShareableContent, Error>?

    var isAvailable: Bool { Permissions.screenRecording }

    func cached(_ id: CGWindowID) -> CGImage? {
        guard let c = cache[id], Date().timeIntervalSince(c.at) < 3 else { return nil }
        return c.image
    }

    /// Captures one window at `pixelSize`. Returns nil for minimized windows or on failure.
    func capture(windowID: CGWindowID, pixelSize: CGSize) async -> CGImage? {
        guard isAvailable, windowID != 0 else { return nil }
        if let c = cached(windowID) { return c }
        do {
            let content = try await shareableContent()
            guard let window = content.windows.first(where: { $0.windowID == windowID }) else { return nil }
            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = max(2, Int(pixelSize.width))
            config.height = max(2, Int(pixelSize.height))
            config.scalesToFit = true
            config.showsCursor = false
            config.ignoreShadowsSingleWindow = true
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            cache[windowID] = (image, Date())
            return image
        } catch {
            return nil
        }
    }

    private func shareableContent() async throws -> SCShareableContent {
        if let c = content, let at = contentAt, Date().timeIntervalSince(at) < 2 { return c }
        if let running = contentTask { return try await running.value }
        let task = Task { try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false) }
        contentTask = task
        defer { contentTask = nil }
        let c = try await task.value
        content = c
        contentAt = Date()
        return c
    }

    func purge() {
        let now = Date()
        cache = cache.filter { now.timeIntervalSince($0.value.at) < 10 }
    }
}
