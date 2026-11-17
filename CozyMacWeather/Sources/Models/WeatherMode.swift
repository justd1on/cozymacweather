import Foundation

/// Particle effects the renderer knows. Themes (see Theme.swift) pick one; the modes no theme uses yet
/// (blossom, leaves, fireflies, meteors, fog, dandelions) stay ready for the themes still being designed.
enum WeatherMode: String, CaseIterable, Identifiable, Codable {
    case snow, rain, blossom, leaves, fireflies, meteors, fog, dandelions

    var id: Self { self }
    var title: String { rawValue.capitalized }

    var symbol: String {
        switch self {
        case .snow: "snowflake"
        case .rain: "cloud.rain.fill"
        case .blossom: "camera.macro"
        case .leaves: "leaf.fill"
        case .fireflies: "sparkles"
        case .meteors: "moon.stars.fill"
        case .fog: "cloud.fog.fill"
        case .dandelions: "wind"
        }
    }

    /// Index passed to the fragment shader's mode switch.
    var shaderID: UInt32 { UInt32(Self.allCases.firstIndex(of: self)!) }

    /// Particle count at full intensity on a 1440×900 pt display.
    var baseParticles: Int {
        switch self {
        case .snow: 5000
        case .rain: 3000
        case .blossom, .leaves: 400
        case .fireflies: 150
        case .meteors: 40
        case .fog: 60
        case .dandelions: 250
        }
    }
}
