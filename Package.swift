// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "GeekAppsAuth",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
        .tvOS(.v16),
    ],
    products: [
        .library(name: "GeekAppsAuth", targets: ["GeekAppsAuth"]),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "GeekAppsAuth",
            dependencies: [],
            path: "Sources/GeekAppsAuth"
        ),
        .testTarget(
            name: "GeekAppsAuthTests",
            dependencies: ["GeekAppsAuth"],
            path: "Tests/GeekAppsAuthTests"
        ),
    ]
)
