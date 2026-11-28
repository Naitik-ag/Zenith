// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IslandRender",
    platforms: [.macOS(.v15)],
    products: [.library(name: "IslandRender", targets: ["IslandRender"])],
    dependencies: [
        .package(path: "../IslandCore"),
        .package(path: "../IslandUI"),
        .package(path: "../Platform"),
    ],
    targets: [
        .target(name: "IslandRender", dependencies: ["IslandCore", "IslandUI", "Platform"])
    ],
    swiftLanguageModes: [.v6]
)
