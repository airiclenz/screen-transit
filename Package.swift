// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "screen-transit",
    platforms: [.macOS(.v12)],
    targets: [
        .target(
            name: "ScreenTransitCore",
            path: "sources/screen-transit-core",
            linkerSettings: [
                .linkedFramework("IOBluetooth")
            ]
        ),
        .executableTarget(
            name: "screen-transit",
            dependencies: ["ScreenTransitCore"],
            path: "sources/screen-transit",
            plugins: ["GenerateVersion"]
        ),
        .plugin(
            name: "GenerateVersion",
            capability: .buildTool(),
            path: "plugins/generate-version"
        ),
        .testTarget(
            name: "ScreenTransitCoreTests",
            dependencies: ["ScreenTransitCore"],
            path: "tests/screen-transit-core-tests"
        )
    ]
)
