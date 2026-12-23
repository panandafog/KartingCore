// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KartingCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "KartingCore", targets: ["KartingCore"])],
    targets: [
        .target(name: "KartingCore"),
        .testTarget(name: "KartingCoreTests", dependencies: ["KartingCore"])
    ]
)
