// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Reicast",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "ReicastCore", targets: ["ReicastCore"]),
        .executable(name: "Reicast", targets: ["Reicast"])
    ],
    targets: [
        .target(
            name: "ReicastCore",
            path: "Sources/ReicastCore"
        ),
        .executableTarget(
            name: "Reicast",
            dependencies: ["ReicastCore"],
            path: "Sources/Reicast",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI")
            ]
        ),
        .testTarget(
            name: "ReicastCoreTests",
            dependencies: ["ReicastCore"],
            path: "Tests/ReicastCoreTests"
        )
    ]
)
