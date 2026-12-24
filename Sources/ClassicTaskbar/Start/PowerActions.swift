import AppKit
import Carbon

/// Lock, sleep, log out, restart and shut down.
///
/// Restart, shut down and log out send the same Apple events to loginwindow that the Apple
/// menu uses ("show restart dialog" etc.), so macOS runs its normal sequence: a confirmation
/// with a countdown, then every app gets a quit request and can ask to save or cancel.
@MainActor
enum PowerActions {
    // AERegistry.h event IDs sent to loginwindow.
    private static let showRestartDialog: AEEventID = 0x72727374  // 'rrst'
    private static let showShutdownDialog: AEEventID = 0x7273646E // 'rsdn'
    private static let logOutWithDialog: AEEventID = 0x6C6F676F   // 'logo'
    private static let sleepNow: AEEventID = 0x736C6570           // 'slep'

    static func restart() { sendToLoginWindow(showRestartDialog) }
    static func shutDown() { sendToLoginWindow(showShutdownDialog) }
    static func logOut() { sendToLoginWindow(logOutWithDialog) }

    static func sleep() {
        if !sendToLoginWindow(sleepNow) {
            run("/usr/bin/pmset", ["sleepnow"])
        }
    }

    /// Locks the screen. Tries the login framework's lock call, then the system Ctrl+Cmd+Q
    /// shortcut, then display sleep (which locks if "require password" is immediate).
    static func lock() {
        typealias LockFn = @convention(c) () -> Void
        if let sym = lockSymbol() {
            unsafeBitCast(sym, to: LockFn.self)()
            return
        }
        if AX.isTrusted {
            KeyPoster.postSystem(keyCode: 12 /* Q */, flags: [.maskCommand, .maskControl])
            return
        }
        run("/usr/bin/pmset", ["displaysleepnow"])
    }

    /// Looks up (never calls) the lock function; `--dump-windows` reports whether it exists.
    static func lockSymbol() -> UnsafeMutableRawPointer? {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY) else { return nil }
        return dlsym(handle, "SACLockScreenImmediate")
    }

    @discardableResult
    private static func sendToLoginWindow(_ eventID: AEEventID) -> Bool {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.loginwindow")
        let event = NSAppleEventDescriptor(eventClass: kCoreEventClass, eventID: eventID, targetDescriptor: target,
                                           returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        do {
            _ = try event.sendEvent(options: [.noReply], timeout: 5)
            return true
        } catch {
            NSLog("ClassicTaskbar: power action failed: \(error.localizedDescription)")
            return false
        }
    }

    private static func run(_ path: String, _ args: [String]) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        try? p.run()
    }
}
