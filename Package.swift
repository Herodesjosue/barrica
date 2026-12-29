// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Barrica",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "BarricaKit", targets: ["BarricaKit"]),
        .executable(name: "barrica", targets: ["barrica"]),
        .executable(name: "BarricaApp", targets: ["BarricaApp"]),
        .executable(name: "BarricaGameHost", targets: ["BarricaGameHost"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.5.0"),
    ],
    targets: [
        .target(name: "BarricaKit"),
        .executableTarget(
            name: "barrica",
            dependencies: [
                "BarricaKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]
        ),
        .executableTarget(name: "BarricaApp", dependencies: ["BarricaKit"]),
        .executableTarget(name: "BarricaGameHost"),
        .testTarget(name: "BarricaKitTests", dependencies: ["BarricaKit"]),
    ]
)
