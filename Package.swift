// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "CursorBeacon",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "CursorBeaconCore", targets: ["CursorBeaconCore"]),
        .executable(name: "CursorBeacon", targets: ["CursorBeaconApp"]),
    ],
    targets: [
        .target(name: "CursorBeaconCore"),
        .executableTarget(
            name: "CursorBeaconApp",
            dependencies: ["CursorBeaconCore"]
        ),
        .executableTarget(
            name: "CoreProbe",
            dependencies: ["CursorBeaconCore"]
        ),
        .testTarget(
            name: "CursorBeaconCoreTests",
            dependencies: ["CursorBeaconCore"]
        ),
    ]
)
