// swift-tools-version: 6.0
import PackageDescription

// Language mode 5: the private-framework and Core Audio bindings use C callbacks
// and process-wide handles that Swift 6 strict concurrency would only add noise to.
let package = Package(
    name: "Boost",
    platforms: [.macOS("14.2")],
    targets: [
        .target(name: "BrightnessBoostCore", path: "src/BrightnessBoostCore"),
        .target(name: "SoundBoostCore", path: "src/SoundBoostCore"),
        .executableTarget(name: "Boost", dependencies: ["BrightnessBoostCore", "SoundBoostCore"], path: "src/Boost"),
        .testTarget(name: "BrightnessBoostCoreTests", dependencies: ["BrightnessBoostCore"], path: "tests/BrightnessBoostCoreTests"),
        .testTarget(name: "SoundBoostCoreTests", dependencies: ["SoundBoostCore"], path: "tests/SoundBoostCoreTests"),
    ],
    swiftLanguageModes: [.v5]
)
