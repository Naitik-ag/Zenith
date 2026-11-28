// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Providers",
    platforms: [.macOS(.v15)],
    products: [.library(name: "Providers", targets: ["Providers"])],
    dependencies: [.package(path: "../IslandCore"), .package(path: "../Platform")],
    targets: [
        .target(name: "Providers", dependencies: ["IslandCore", "Platform"])
    ],
    swiftLanguageModes: [.v6]
)
