// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ActivityAPI",
    platforms: [.macOS(.v15)],
    products: [.library(name: "ActivityAPI", targets: ["ActivityAPI"])],
    dependencies: [.package(path: "../IslandCore")],
    targets: [
        .target(name: "ActivityAPI", dependencies: ["IslandCore"])
    ],
    swiftLanguageModes: [.v6]
)
