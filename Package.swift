// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Continent",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Continent", targets: ["Continent"]),
    ],
    targets: [
        // Pure logic: geometry, tray state, file copying, settings. Unit tested.
        .target(name: "ContinentCore"),
        // AppKit + SwiftUI app. Swift 5 language mode keeps AppKit callback code simple.
        .executableTarget(
            name: "Continent",
            dependencies: ["ContinentCore"],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(name: "ContinentCoreTests", dependencies: ["ContinentCore"]),
    ]
)
