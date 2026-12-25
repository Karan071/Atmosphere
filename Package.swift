// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Atmosphere",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Atmosphere", targets: ["Atmosphere"]),
        .library(name: "AtmosphereCore", targets: ["AtmosphereCore"]),
    ],
    targets: [
        .target(name: "AtmosphereCore", resources: [.copy("Resources/templates.json")]),
        .executableTarget(name: "Atmosphere", dependencies: ["AtmosphereCore"]),
        .testTarget(name: "AtmosphereCoreTests", dependencies: ["AtmosphereCore"]),
    ]
)
