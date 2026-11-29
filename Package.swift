// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "VPSMonitor",
    defaultLocalization: "es",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "VPSMonitor", targets: ["VPSMonitor"]),
        .library(name: "VPSMonitorCore", targets: ["VPSMonitorCore"]),
    ],
    dependencies: [
        // F0: verificar la última versión estable de Citadel y fijarla acá.
        .package(url: "https://github.com/orlandos-nl/Citadel.git", from: "0.9.0"),
    ],
    targets: [
        .target(
            name: "VPSMonitorCore",
            dependencies: [
                .product(name: "Citadel", package: "Citadel"),
            ],
            resources: [
                .copy("Resources/collector.sh"),
            ]
        ),
        .executableTarget(
            name: "VPSMonitor",
            dependencies: ["VPSMonitorCore"]
        ),
        .testTarget(
            name: "VPSMonitorCoreTests",
            dependencies: ["VPSMonitorCore"],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
