// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "keepsort",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "KeepsortCore", targets: ["KeepsortCore"]),
        .executable(name: "keepsort", targets: ["keepsort"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        .target(name: "KeepsortCore"),
        .executableTarget(
            name: "keepsort",
            dependencies: [
                "KeepsortCore",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .testTarget(name: "KeepsortCoreTests", dependencies: ["KeepsortCore"]),
    ],
    swiftLanguageModes: [.v6]
)
