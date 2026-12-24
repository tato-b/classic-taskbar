import AppKit
import SwiftUI

/// The one-time explanation of what to grant and why. Shown on first launch when a
/// permission is missing, and from Taskbar settings on demand. Never changes anything by
/// itself: the buttons open System Settings or show the system prompt.
@MainActor
final class PermissionsWindowController: NSObject, NSWindowDelegate {
    private let services: AppServices
    private var window: NSWindow?
    private let status = PermissionStatus()

    init(services: AppServices) {
        self.services = services
        super.init()
    }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 470),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "\(AppInfo.displayName) permissions"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: PermissionsView(onClose: { [weak w] in w?.close() }, status: status))
            w.delegate = self
            w.center()
            w.collectionBehavior = [.moveToActiveSpace]
            window = w
        }
        status.startPolling()
        ActivationHandoff.remember()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        status.stopPolling()
        ActivationHandoff.restore(closing: notification.object as? NSWindow)
    }

    /// First launch only: explain once if something is missing, then never nag again.
    func showIfNeededOnce() {
        guard !services.settings.settings.permissionsExplained else { return }
        services.settings.update { $0.permissionsExplained = true }
        if !Permissions.allGranted || UBarCheck.isRunning { show() }
    }
}

enum UBarCheck {
    static let bundleID = "ca.brawer.uBar"
    static var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty }
}

/// Live permission state for the view. (A plain ObservableObject: the SwiftUI @State macro
/// plugin isn't shipped with the Command Line Tools.)
@MainActor
final class PermissionStatus: ObservableObject {
    @Published var ax = Permissions.accessibility
    @Published var screen = Permissions.screenRecording
    private var timer: Timer?

    func startPolling() {
        timer?.invalidate()
        // Only while the window is open; permission changes have no notification for Screen Recording.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let a = Permissions.accessibility, s = Permissions.screenRecording
                if a != self.ax { self.ax = a }
                if s != self.screen { self.screen = s }
            }
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }
}

struct PermissionsView: View {
    var onClose: () -> Void
    @ObservedObject var status: PermissionStatus
    private var ax: Bool { status.ax }
    private var screen: Bool { status.screen }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("\(AppInfo.displayName) works without these, with fewer features.")
                .font(.headline)
            if UBarCheck.isRunning {
                Label("uBar is running. Both bars sit at the bottom of the screen and will overlap — quit uBar to use this taskbar.",
                      systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            permissionRow(
                title: "Accessibility", granted: ax,
                why: "Raise the exact window you click in a preview, minimize on click, close windows from previews and the right-click menu, list minimized windows and window titles, open a new window on middle-click, and update instantly when windows open or close.",
                open: Permissions.openAccessibilitySettings,
                request: { AX.requestTrust() })
            permissionRow(
                title: "Screen Recording", granted: screen,
                why: "Window thumbnail previews when hovering a taskbar button, and titles of windows on other desktops. Nothing is recorded or saved; previews are captured on hover and kept in memory for a few seconds. macOS may ask you to relaunch the app after granting it.",
                open: Permissions.openScreenRecordingSettings,
                request: { Permissions.requestScreenRecording() })
            Text("Rebuilding the app changes its ad-hoc signature, so macOS may forget these grants after a rebuild. If a granted permission seems ignored, remove the entry in System Settings and add the app again.")
                .font(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Done", action: onClose).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 520)
    }

    @ViewBuilder
    private func permissionRow(title: String, granted: Bool, why: String, open: @escaping () -> Void, request: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(granted ? .green : .secondary)
                Text(title).font(.title3.weight(.semibold))
                Spacer()
                if !granted {
                    Button("Ask macOS", action: request)
                    Button("Open System Settings", action: open)
                }
            }
            Text(why).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}
