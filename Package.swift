// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Edgekeeper",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Edgekeeper",
            path: "Sources/Edgekeeper",
            linkerSettings: [.linkedFramework("IOKit")]
        ),
        .testTarget(
            name: "EdgekeeperTests",
            dependencies: ["Edgekeeper"],
            path: "Tests/EdgekeeperTests"
        ),
    ]
)
