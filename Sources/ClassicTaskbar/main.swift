import AppKit

// Command-line modes for verification without a GUI:
//   --self-test     pure-logic checks, exit code 0 on success
//   --dump-windows  print the taskbar buttons and tray state the bar would show, then exit
//   --version       print the version
//   --render-preview <dir> [--demo]  draw the bar and flyouts to PNGs (no window is shown)
let arguments = CommandLine.arguments.dropFirst()

if arguments.contains("--self-test") {
    exit(SelfTest.run())
}

if arguments.contains("--version") {
    print("\(AppInfo.displayName) \(AppInfo.version)")
    exit(0)
}

if arguments.contains("--dump-windows") {
    let code = MainActor.assumeIsolated { DumpWindows.run() }
    exit(code)
}

if let i = arguments.firstIndex(of: "--render-icon"), arguments.index(after: i) < arguments.endIndex {
    let path = arguments[arguments.index(after: i)]
    exit(MainActor.assumeIsolated { IconRenderer.renderIconset(to: path) })
}

if let i = arguments.firstIndex(of: "--render-preview"), arguments.index(after: i) < arguments.endIndex {
    let path = arguments[arguments.index(after: i)]
    let demo = arguments.contains("--demo")
    exit(MainActor.assumeIsolated { PreviewRenderer.run(directory: path, demo: demo) })
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    // Accessory: no Dock icon and no menu bar (Info.plist also sets LSUIElement).
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) {
        app.run()
    }
}
