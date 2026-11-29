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
            name: "SSHCompat",
            dependencies: [
                .product(name: "Citadel", package: "Citadel"),
            ],
            swiftSettings: [.unsafeFlags(["-suppress-warnings"])]
        ),
        .target(
            name: "OjitoCore",
            dependencies: [
                "SSHCompat",
                .product(name: "Citadel", package: "Citadel"),
            ],
            resources: [
                .copy("Resources/collector.sh"),
                .copy("Resources/recorder.sh"),
            ]
        ),
        .testTarget(
            name: "OjitoCoreTests",
            dependencies: ["OjitoCore", "SSHCompat"],
            resources: [
                .copy("Fixtures"),
            ]
        ),
    ]
)
