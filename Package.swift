// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "screen-transit",
    platforms: [.macOS(.v12)],
    targets: [
        .target(
            name: "ScreenTransitCore",
            path: "Sources/ScreenTransitCore",
            linkerSettings: [
                .linkedFramework("IOBluetooth")
            ]
        ),
        .executableTarget(
            name: "screen-transit",
            dependencies: ["ScreenTransitCore"],
            path: "Sources/screen-transit",
            plugins: ["GenerateVersion"]
        ),
        .plugin(
            name: "GenerateVersion",
            capability: .buildTool(),
            path: "Plugins/GenerateVersion"
        ),
        .testTarget(
            name: "ScreenTransitCoreTests",
            dependencies: ["ScreenTransitCore"],
            path: "Tests/ScreenTransitCoreTests"
        )
    ]
)
