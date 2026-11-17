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
            resources: [.copy("Renderer/Shaders.metal"), .copy("Resources/Sprites"), .copy("Resources/Wallpapers")]
        )
    ]
)
