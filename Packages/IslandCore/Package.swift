// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "IslandCore",
    platforms: [.macOS(.v15)],
    products: [.library(name: "IslandCore", targets: ["IslandCore"])],
    dependencies: [],
    targets: [
        .target(name: "IslandCore", dependencies: [])
    ],
    swiftLanguageModes: [.v6]
)
