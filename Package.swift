// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacPulse",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "MacPulseKit"),
        .executableTarget(name: "MacPulse", dependencies: ["MacPulseKit"]),
        .testTarget(name: "MacPulseKitTests", dependencies: ["MacPulseKit"]),
    ],
    swiftLanguageModes: [.v5]
)
