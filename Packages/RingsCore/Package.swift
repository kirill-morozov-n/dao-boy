// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "RingsCore",
    defaultLocalization: "ru",
    platforms: [.iOS(.v16), .watchOS(.v9), .macOS(.v13)],
    products: [
        .library(name: "RingsCore", targets: ["RingsCore"]),
    ],
    targets: [
        .target(name: "RingsCore"),
        .testTarget(name: "RingsCoreTests", dependencies: ["RingsCore"]),
    ]
)
