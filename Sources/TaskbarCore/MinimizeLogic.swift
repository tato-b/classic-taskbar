import CoreGraphics
import Foundation

/// The rules behind the minimize animation, without any drawing.
public enum MinimizeAnimation {
    /// How long the window takes to shrink into its button or grow out of it.
    public static let duration: TimeInterval = 0.25
    /// How long a click waits for the pictures before macOS's own animation is used instead.
    public static let maxWait: TimeInterval = 0.08
    /// Pictures taken at mouse-down are too old to use after this.
    public static let maxPictureAge: TimeInterval = 0.4
    /// The cover is removed after this, whatever else happens.
    public static let timeout: TimeInterval = 0.8

    public struct Conditions: Equatable, Sendable {
        public var enabled = true
        public var accessibility = true
        public var screenRecording = true
        public var reduceMotion = false
        public var fullScreen = false
        /// On the current Space (minimizing), or its app isn't hidden (restoring).
        public var reachable = true
        public init() {}

        public var allow: Bool {
            enabled && accessibility && screenRecording && !reduceMotion && !fullScreen && reachable
        }
    }

    /// Where the window ends up: scaled to fit inside its button, centered.
    public static func target(window: CGRect, button: CGRect) -> CGRect {
        guard window.width > 0, window.height > 0 else { return button }
        let scale = min(button.width / window.width, button.height / window.height)
        let size = CGSize(width: window.width * scale, height: window.height * scale)
        return CGRect(x: button.midX - size.width / 2, y: button.midY - size.height / 2, width: size.width, height: size.height)
    }

    public static func sameFrame(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) < 2 && abs(a.minY - b.minY) < 2 && abs(a.width - b.width) < 2 && abs(a.height - b.height) < 2
    }
}

/// Pictures of minimized windows, for growing them back. In memory only, a limited number, and
/// only while the window stays minimized: one that was closed or restored loses its picture.
public struct PictureShelf<Picture> {
    private var entries: [(id: UInt32, picture: Picture, savedAt: Date)] = []
    public let capacity: Int
    /// A window list read just before the window was minimized must not drop the new picture.
    public static var grace: TimeInterval { 1.5 }

    public init(capacity: Int) { self.capacity = capacity }

    public var ids: [UInt32] { entries.map(\.id) }

    public mutating func save(_ picture: Picture, for id: UInt32, at now: Date = Date()) {
        entries.removeAll { $0.id == id }
        entries.append((id, picture, now))
        if entries.count > capacity { entries.removeFirst(entries.count - capacity) }
    }

    public func picture(for id: UInt32) -> Picture? { entries.last { $0.id == id }?.picture }

    public mutating func remove(_ id: UInt32) { entries.removeAll { $0.id == id } }

    public mutating func removeAll() { entries.removeAll() }

    public mutating func keepOnly(minimized: Set<UInt32>, at now: Date = Date()) {
        entries.removeAll { !minimized.contains($0.id) && now.timeIntervalSince($0.savedAt) > Self.grace }
    }
}
