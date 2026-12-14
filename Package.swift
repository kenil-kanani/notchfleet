// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchFleet",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotchFleet", targets: ["NotchFleet"]),
        .library(name: "NotchFleetKit", targets: ["NotchFleetKit"]),
    ],
    dependencies: [
        // App updates, signed with EdDSA and served from GitHub Releases.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1")
    ],
    targets: [
        // Logic with no UI: Peek's looks, notch geometry and what needs you. Fully tested.
        .target(name: "NotchFleetKit"),
        // The app: Peek beside the notch, the cards, onboarding and NotchFleet's window.
        .executableTarget(
            name: "NotchFleet",
            dependencies: ["NotchFleetKit", .product(name: "Sparkle", package: "Sparkle")]
        ),
        .testTarget(name: "NotchFleetKitTests", dependencies: ["NotchFleetKit"]),
    ]
)
