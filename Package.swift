// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "ClassicTaskbar",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ClassicTaskbar", targets: ["ClassicTaskbar"])
    ],
    targets: [
        // Pure logic with no AppKit dependency, so it can be checked by `--self-test`.
        .target(
            name: "TaskbarCore",
            path: "Sources/TaskbarCore"
        ),
        // The AppKit app: bars, Start menu, tray, thumbnails, settings.
        .executableTarget(
            name: "ClassicTaskbar",
            dependencies: ["TaskbarCore"],
            path: "Sources/ClassicTaskbar"
        )
    ]
)
