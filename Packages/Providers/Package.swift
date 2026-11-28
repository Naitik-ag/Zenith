// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Providers",
    platforms: [.macOS(.v15)],
    products: [.library(name: "Providers", targets: ["Providers"])],
    dependencies: [.package(path: "../IslandCore")],
    targets: [
        .target(name: "Providers", dependencies: ["IslandCore"])
    ],
    swiftLanguageModes: [.v6]
)
