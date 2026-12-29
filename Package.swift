// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "MorphCursorMac",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "MorphCursorCore", targets: ["MorphCursorCore"]),
        .library(name: "MorphCursorRendering", targets: ["MorphCursorRendering"]),
        .executable(name: "MorphCursor", targets: ["MorphCursorMac"]),
        .executable(name: "MorphCursorUpdater", targets: ["MorphCursorUpdater"]),
        .executable(name: "CoreTests", targets: ["CoreTests"]),
        .executable(name: "RenderingTests", targets: ["RenderingTests"])
    ],
    targets: [
        .target(name: "MorphCursorCore"),
        .target(
            name: "MorphCursorRendering",
            dependencies: ["MorphCursorCore"]
        ),
        .executableTarget(
            name: "MorphCursorMac",
            dependencies: ["MorphCursorCore", "MorphCursorRendering"]
        ),
        .executableTarget(
            name: "MorphCursorUpdater"
        ),
        .executableTarget(
            name: "CoreTests",
            dependencies: ["MorphCursorCore"],
            path: "Tests/CoreTests"
        ),
        .executableTarget(
            name: "RenderingTests",
            dependencies: ["MorphCursorCore", "MorphCursorRendering"],
            path: "Tests/RenderingTests"
        ),
        .testTarget(
            name: "MacTests",
            dependencies: ["MorphCursorMac"]
        )
    ]
)
