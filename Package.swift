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
        .target(name: "AudioGuard"),
        .target(name: "AtmosphereCore", dependencies: ["AudioGuard"], resources: [.copy("Resources/templates.json"), .copy("Resources/Scenes"), .copy("Resources/Sounds")]),
        .executableTarget(
            name: "Atmosphere", dependencies: ["AtmosphereCore"],
            // SwiftPM stamps the binary with the deployment target as its SDK version, and macOS then
            // draws the old controls. Declare SDK 26 to get Liquid Glass; macOS 14 is still the minimum.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-platform_version", "-Xlinker", "macos",
                                           "-Xlinker", "14.0", "-Xlinker", "26.0"])]
        ),
        .testTarget(name: "AtmosphereCoreTests", dependencies: ["AtmosphereCore", "AudioGuard"]),
    ]
)
