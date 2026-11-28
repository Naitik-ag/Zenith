// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IslandUI",
    platforms: [.macOS(.v15)],
    products: [.library(name: "IslandUI", targets: ["IslandUI"])],
    dependencies: [.package(path: "../IslandCore")],
    targets: [
        .target(name: "IslandUI", dependencies: ["IslandCore"])
    ],
    swiftLanguageModes: [.v6]
)
