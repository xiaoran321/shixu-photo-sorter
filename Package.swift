// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "Shixu",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "Shixu", targets: ["Shixu"]),
        .library(name: "PhotoSorterCore", targets: ["PhotoSorterCore"])
    ],
    targets: [
        .target(name: "PhotoSorterCore"),
        .target(
            name: "ShixuUI",
            dependencies: ["PhotoSorterCore"]
        ),
        .executableTarget(
            name: "Shixu",
            dependencies: ["PhotoSorterCore", "ShixuUI"]
        ),
        .executableTarget(
            name: "SnapshotTool",
            dependencies: ["PhotoSorterCore", "ShixuUI"],
            path: "Tools/Snapshot"
        ),
        .testTarget(
            name: "PhotoSorterCoreTests",
            dependencies: ["PhotoSorterCore"]
        ),
        .testTarget(
            name: "ShixuUITests",
            dependencies: ["PhotoSorterCore", "ShixuUI"]
        )
    ]
)
