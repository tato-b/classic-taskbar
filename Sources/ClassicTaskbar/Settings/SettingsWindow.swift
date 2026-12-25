import AppKit
import SwiftUI
import TaskbarCore

/// The small "Taskbar settings" window. A regular titled window, so the app activates while
/// it's open (the bar itself never does).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private let services: AppServices
    private var window: NSWindow?
    private let model: SettingsViewModel

    init(services: AppServices) {
        self.services = services
        self.model = SettingsViewModel(services: services)
    }

    func windowWillClose(_ notification: Notification) { ActivationHandoff.restore(closing: notification.object as? NSWindow) }

    func show() {
        model.reload()
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 640),
                             styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
            w.title = "Taskbar settings"
            w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: SettingsView(model: model))
            w.delegate = self
            w.center()
            w.collectionBehavior = [.moveToActiveSpace]
            window = w
        }
        ActivationHandoff.remember()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        window?.orderFrontRegardless()
    }
}

@MainActor
final class SettingsViewModel: ObservableObject {
    private let services: AppServices
    @Published var settings: TaskbarSettings
    @Published var loginStatus = LoginItem.statusText
    @Published var loginError: String?
    @Published var axGranted = Permissions.accessibility
    @Published var screenGranted = Permissions.screenRecording
    private var observers: [NSObjectProtocol] = []

    init(services: AppServices) {
        self.services = services
        self.settings = services.settings.settings
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .taskbarPermissionsChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadPermissions() }
        })
        observers.append(nc.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reload() }
        })
    }

    func reload() {
        settings = services.settings.settings
        loginStatus = LoginItem.statusText
        reloadPermissions()
    }

    func reloadPermissions() {
        axGranted = Permissions.accessibility
        screenGranted = Permissions.screenRecording
    }

    func binding<T>(_ keyPath: WritableKeyPath<TaskbarSettings, T>) -> Binding<T> {
        Binding(get: { self.settings[keyPath: keyPath] },
                set: { value in
                    self.settings[keyPath: keyPath] = value
                    self.services.settings.update { $0[keyPath: keyPath] = value }
                })
    }

    struct DisplayRow: Identifiable {
        let id: String
        let name: String
        let size: String
    }

    var displays: [DisplayRow] {
        NSScreen.screens.compactMap { s in
            guard let uuid = DisplayInfo.uuid(for: s) else { return nil }
            return DisplayRow(id: uuid, name: s.localizedName, size: "\(Int(s.frame.width))×\(Int(s.frame.height))")
        }
    }

    func displayBinding(_ uuid: String) -> Binding<Bool> {
        Binding(get: { self.settings.barEnabled(forDisplay: uuid) },
                set: { on in
                    let all = self.displays.map(\.id)
                    var list = self.settings.enabledDisplays ?? all
                    if on { if !list.contains(uuid) { list.append(uuid) } } else { list.removeAll { $0 == uuid } }
                    // Keep at least one bar; nil (= all displays) when everything is on.
                    guard !list.isEmpty else { return }
                    let value: [String]? = Set(all).isSubset(of: Set(list)) ? nil : list
                    self.settings.enabledDisplays = value
                    self.services.settings.update { $0.enabledDisplays = value }
                })
    }

    func trayBinding(_ kind: TrayItemKind) -> Binding<Bool> {
        Binding(get: { !self.settings.hiddenTrayItems.contains(kind) },
                set: { shown in
                    var list = self.settings.hiddenTrayItems.filter { $0 != kind }
                    if !shown { list.append(kind) }
                    self.settings.hiddenTrayItems = list
                    self.services.settings.update { $0.hiddenTrayItems = list }
                })
    }

    var launchAtLogin: Binding<Bool> {
        Binding(get: { self.settings.launchAtLogin },
                set: { on in
                    self.loginError = LoginItem.set(on)
                    let actual = LoginItem.status == .enabled || LoginItem.status == .requiresApproval
                    self.settings.launchAtLogin = actual
                    self.services.settings.update { $0.launchAtLogin = actual }
                    self.loginStatus = LoginItem.statusText
                })
    }

    var dataFolder: URL { services.settings.store.directory }

    func showPermissions() { services.showPermissions() }
    func quit() { services.quit() }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsViewModel

    var body: some View {
        Form {
            Section("Taskbar") {
                Toggle("Lock the taskbar (disables drag-reordering)", isOn: model.binding(\.locked))
                Toggle("Use small taskbar buttons", isOn: model.binding(\.smallIcons))
                Picker("Combine taskbar buttons", selection: model.binding(\.combineMode)) {
                    ForEach(CombineMode.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Search", selection: model.binding(\.searchStyle)) {
                    ForEach(SearchStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Show Task View button", isOn: model.binding(\.showTaskView))
                Toggle("Minimize windows into their taskbar button", isOn: model.binding(\.animateMinimize))
                Text("For windows minimized and restored from the taskbar. Needs both permissions below.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Displays") {
                ForEach(model.displays) { d in
                    Toggle("\(d.name) (\(d.size))", isOn: model.displayBinding(d.id))
                }
            }
            Section("Notification area") {
                ForEach(TrayItemKind.allCases, id: \.self) { kind in
                    Toggle("Show \(kind.title.lowercased()) icon", isOn: model.trayBinding(kind))
                }
                Text("Hidden icons move into the ^ overflow menu.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Clock") {
                Picker("Time format", selection: model.binding(\.clockStyle)) {
                    ForEach(ClockStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
            Section("Startup") {
                Toggle("Launch at login", isOn: model.launchAtLogin)
                Text("Status: \(model.loginStatus)").font(.caption).foregroundStyle(.secondary)
                if let err = model.loginError {
                    Text(err).font(.caption).foregroundStyle(.red)
                }
            }
            Section("Permissions") {
                HStack {
                    Label("Accessibility", systemImage: model.axGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.axGranted ? .green : .orange)
                    Spacer()
                    if !model.axGranted { Button("Open Settings") { Permissions.openAccessibilitySettings() } }
                }
                HStack {
                    Label("Screen Recording", systemImage: model.screenGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(model.screenGranted ? .green : .orange)
                    Spacer()
                    if !model.screenGranted { Button("Open Settings") { Permissions.openScreenRecordingSettings() } }
                }
                Button("What are these for?") { model.showPermissions() }
            }
            Section {
                HStack {
                    Button("Show data folder") { NSWorkspace.shared.open(model.dataFolder) }
                    Spacer()
                    Text("\(AppInfo.displayName) \(AppInfo.version)").foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit \(AppInfo.displayName)") { model.quit() }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
    }
}

/// Our settings windows activate the app; when they close, focus goes back to the app the
/// user was in, so the taskbar's active-app highlight is right again.
@MainActor
enum ActivationHandoff {
    private static var previous: NSRunningApplication?

    static func remember() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.processIdentifier != ProcessInfo.processInfo.processIdentifier { previous = front }
    }

    /// Called from windowWillClose; does nothing while another of our titled windows stays open.
    static func restore(closing: NSWindow?) {
        let othersOpen = NSApp.windows.contains { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) && !($0 is NSPanel) }
        guard !othersOpen, let app = previous, !app.isTerminated else { return }
        previous = nil
        NSApp.yieldActivation(to: app)
        app.activate()
    }
}
