// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Snowhush",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Snowhush",
            path: "Sources/Snowhush",
            exclude: [
                "AppMover.swift", "Shimmer.swift", "Fireworks.swift", "FireworksLayer.swift",
                "Snowman.swift", "SnowmanRenderer.swift", "SnowballFight.swift", "SnowballRoom.swift"
            ],
            swiftSettings: [.unsafeFlags(["-enforce-exclusivity=unchecked"], .when(configuration: .release))]
        ),
        .testTarget(name: "SnowhushTests", dependencies: ["Snowhush"])
    ]
)
