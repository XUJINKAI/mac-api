// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "mac-api",
    platforms: [.macOS(.v27)],
    products: [
        .executable(name: "mac-api", targets: ["MacAPI"]),
        .library(name: "Monitor", type: .dynamic, targets: ["Monitor"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.0.0"),
        .package(url: "https://github.com/hummingbird-project/hummingbird.git", from: "2.0.0")
    ],
    targets: [
        .target(name: "Shared"),
        .target(name: "Monitor", dependencies: ["Shared"]),
        .executableTarget(name: "MacAPI", dependencies: [
            "Shared", "Yams", .product(name: "Hummingbird", package: "hummingbird")
        ]),
        .testTarget(name: "MacAPITests", dependencies: ["MacAPI", "Shared", .product(name: "Hummingbird", package: "hummingbird")])
    ]
)
