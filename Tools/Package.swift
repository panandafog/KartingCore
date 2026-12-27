// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "KartPaceCheck",
    platforms: [.macOS(.v14)],
    dependencies: [.package(name: "KartingCore", path: "..")],
    targets: [
        .executableTarget(name: "KartPaceCheck", dependencies: [.product(name: "KartingCore", package: "KartingCore")],
                          path: ".", sources: ["KartPaceCheck.swift"])
    ]
)
