// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GraftKit",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v13)],
    products: [.library(name: "GraftKit", targets: ["GraftKit"])],
    targets: [
        .target(name: "GraftKit", resources: [.process("Resources")]),
        .testTarget(name: "GraftKitTests", dependencies: ["GraftKit"])
    ]
)
