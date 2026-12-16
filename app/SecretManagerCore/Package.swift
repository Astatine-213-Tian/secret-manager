// swift-tools-version: 6.2
import PackageDescription

// The features Xcode's Approachable Concurrency setting turns on for the app
// in project.yml; keep them in step.
let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("InferIsolatedConformances"),
]

let package = Package(
    name: "SecretManagerCore",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SecretManagerCore", targets: ["SecretManagerCore"]),
    ],
    targets: [
        .target(name: "SecretManagerCore", swiftSettings: swiftSettings),
        .testTarget(
            name: "SecretManagerCoreTests",
            dependencies: ["SecretManagerCore"],
            swiftSettings: swiftSettings
        ),
    ]
)
