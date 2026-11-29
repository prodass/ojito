// swift-tools-version:6.4
import PackageDescription

let package = Package(
    name: "Ojito",
    defaultLocalization: "es",
    platforms: [.macOS(.v27)],
    products: [
        .library(name: "OjitoCore", targets: ["OjitoCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/orlandos-nl/Citadel.git", .upToNextMinor(from: "0.12.1")),
    ],
    targets: [
        .target(
            name: "OjitoCore",
            dependencies: [
                .product(name: "Citadel", package: "Citadel"),
            ],
            resources: [
                .copy("Resources/collector.sh"),
            ]
        ),
        .testTarget(
            name: "OjitoCoreTests",
            dependencies: ["OjitoCore"],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
