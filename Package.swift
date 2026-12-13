// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchFleet",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "NotchFleet", targets: ["NotchFleet"]),
        .library(name: "NotchFleetKit", targets: ["NotchFleetKit"]),
    ],
    targets: [
        // Logic with no UI: Peek's looks, notch geometry and what needs you. Fully tested.
        .target(name: "NotchFleetKit"),
        // The menu bar app: status item, Peek beside the notch and Settings.
        .executableTarget(name: "NotchFleet", dependencies: ["NotchFleetKit"]),
        .testTarget(name: "NotchFleetKitTests", dependencies: ["NotchFleetKit"]),
    ]
)
