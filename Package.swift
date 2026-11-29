// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Souffleur",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "SouffleurCore", swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "Souffleur", dependencies: ["SouffleurCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .executableTarget(name: "souffleur-check", dependencies: ["SouffleurCore"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
