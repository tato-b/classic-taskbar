import AppKit

let arguments = CommandLine.arguments.dropFirst()

if arguments.contains("--self-test") {
    exit(SelfTest.run())
}

if arguments.contains("--version") {
    print("\(AppInfo.displayName) \(AppInfo.version)")
    exit(0)
}
