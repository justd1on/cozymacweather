// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CozyMacWeather",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CozyMacWeather",
            path: "Sources",
            // Shaders ship as source and compile at runtime, so CLI builds never depend on a metallib.
            // Sprites are cut from assets/raw/ by scripts/slice_assets.py; wallpapers come from scripts/wallpapers/.
            resources: [.copy("Renderer/Shaders.metal"), .copy("Resources/Sprites"), .copy("Resources/Wallpapers"), .copy("Resources/Sounds"), .copy("Resources/Coupons")],
            // `swift run` is how the app is tried during development: optimise it too, or the per-frame snow
            // simulation runs several times slower than in the shipped build. DEBUG features stay on.
            swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]
        )
    ]
)
