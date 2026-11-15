// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "CozyMacWeather",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "CozyMacWeather",
            path: "Sources",
            // Shipped as source and compiled at runtime, so CLI builds never depend on a metallib.
            resources: [.copy("Renderer/Shaders.metal")]
        )
    ]
)
