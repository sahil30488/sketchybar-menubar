// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "sketchybar-menubar",
    platforms: [.macOS(.v13)],
    targets: [
        // Logic with no side effects, so it can be tested without a real menu bar.
        .target(name: "SketchyBarMenubarCore"),
        // Startup, macOS notifications, signals and the sketchybar CLI.
        .executableTarget(
            name: "sketchybar-menubar",
            dependencies: ["SketchyBarMenubarCore"]
        ),
        .testTarget(
            name: "SketchyBarMenubarCoreTests",
            dependencies: ["SketchyBarMenubarCore"]
        ),
    ]
)
