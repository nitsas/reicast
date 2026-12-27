// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Reicast",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "ReicastCore", targets: ["ReicastCore"])
    ],
    targets: [
        .target(
            name: "ReicastCore",
            path: "Sources/ReicastCore"
        ),
        .testTarget(
            name: "ReicastCoreTests",
            dependencies: ["ReicastCore"],
            path: "Tests/ReicastCoreTests"
        )
    ]
)
