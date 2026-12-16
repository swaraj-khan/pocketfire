// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PocketfireKit",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "ModelHub", targets: ["ModelHub"]),
    ],
    targets: [
        .target(
            name: "ModelHub",
            resources: [.process("Resources")]
        ),
        .target(
            name: "DesignSystem",
            dependencies: ["ModelHub"]
        ),
        .testTarget(
            name: "ModelHubTests",
            dependencies: ["ModelHub"]
        ),
    ]
)
