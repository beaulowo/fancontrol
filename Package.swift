// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FanControl",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .library(name: "FanControlContracts", targets: ["FanControlContracts"]),
        .library(name: "FanControlCore", targets: ["FanControlCore"]),
        .library(name: "FanControlUI", targets: ["FanControlUI"]),
        .executable(name: "FanControlHelper", targets: ["FanControlHelper"]),
        .executable(name: "FanControlProbe", targets: ["FanControlProbe"]),
        .executable(name: "FanControlApp", targets: ["FanControlApp"]),
    ],
    targets: [
        .target(
            name: "FanControlContracts",
            path: "Sources/FanControlContracts"
        ),
        .target(
            name: "FanControlCore",
            dependencies: ["FanControlContracts"],
            path: "Sources/FanControlCore",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .target(
            name: "FanControlUI",
            dependencies: ["FanControlContracts"],
            path: "Sources/FanControlUI"
        ),
        .executableTarget(
            name: "FanControlHelper",
            dependencies: ["FanControlContracts", "FanControlCore"],
            path: "Sources/FanControlHelper",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "FanControlProbe",
            dependencies: ["FanControlContracts", "FanControlCore"],
            path: "Sources/FanControlProbe",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "FanControlApp",
            dependencies: ["FanControlContracts", "FanControlCore", "FanControlUI"],
            path: "Sources/FanControlApp"
        ),
        .testTarget(
            name: "FanControlCoreTests",
            dependencies: ["FanControlContracts", "FanControlCore"],
            path: "Tests/FanControlCoreTests"
        ),
    ]
)
