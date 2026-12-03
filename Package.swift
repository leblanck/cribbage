// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "Cribbage",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Cribbage", targets: ["CribbageApp"]),
    ],
    targets: [
        .target(name: "CribbageCore"),
        .executableTarget(name: "CribbageApp", dependencies: ["CribbageCore"]),
        .testTarget(name: "CribbageCoreTests", dependencies: ["CribbageCore"]),
    ],
    swiftLanguageModes: [.v5]
)
