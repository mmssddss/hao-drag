// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "HaoDrag",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "HaoDragCore", targets: ["HaoDragCore"]),
        .executable(name: "HaoDrag", targets: ["HaoDrag"])
    ],
    targets: [
        .target(
            name: "HaoDragCore",
            path: "Sources/HaoDragCore"
        ),
        .executableTarget(
            name: "HaoDrag",
            dependencies: ["HaoDragCore"],
            path: "Sources/HaoDrag"
        ),
        .testTarget(
            name: "HaoDragCoreTests",
            dependencies: ["HaoDragCore"],
            path: "Tests/HaoDragCoreTests"
        )
    ]
)
