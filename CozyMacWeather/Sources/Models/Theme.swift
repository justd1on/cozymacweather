import SwiftUI

/// A look the user picks in Theme Studio. Rain is free; everything else is part of CozyMacWeather Unlimited.
/// Only Rain and Christmas are designed so far — the numbered slots are placeholders shown as "Coming Soon".
enum Theme: String, CaseIterable, Identifiable {
    case rain, christmas
    case theme3, theme4, theme5, theme6, theme7, theme8, theme9, theme10, theme11, theme12

    var id: Self { self }
    var number: Int { Self.allCases.firstIndex(of: self)! + 1 }
    var isFree: Bool { self == .rain }
    var isAvailable: Bool { weather != nil }

    /// The particle effect behind the theme; nil while the theme is still being designed.
    var weather: WeatherMode? {
        switch self {
        case .rain: .rain
        case .christmas: .snow
        default: nil
        }
    }

    var title: String {
        switch self {
        case .rain: "Rain"
        case .christmas: "Christmas"
        default: "Theme \(number)"
        }
    }

    var tagline: String {
        switch self {
        case .rain: "A calm shower, with drops running down your windows."
        case .christmas: "Snow that piles up on your windows and Dock, desktop toys, a festive frame — and Santa."
        default: "We're still dreaming this one up."
        }
    }

    var symbol: String {
        switch self {
        case .rain: "cloud.rain.fill"
        case .christmas: "snowflake"
        default: "questionmark"
        }
    }

    /// Bundled wallpaper (Resources/Wallpapers) set on every display when the theme is chosen.
    var wallpaper: String? {
        switch self {
        case .rain: "rain.jpg"
        case .christmas: "christmas.jpg"
        default: nil
        }
    }

    /// Falling particles drawn over previews of this theme.
    var effectScene: ThemeArt.Scene? {
        switch self {
        case .rain: .rainfall
        case .christmas: .snowfall
        default: nil
        }
    }

    /// Things the user can place on the desktop in Theme Studio.
    var decorationItems: [DecorationItem] {
        switch self {
        case .christmas: [
            DecorationItem(sprite: "npcs_props/tree_0", title: "Pine", height: 90),
            DecorationItem(sprite: "npcs_props/tree_1", title: "Snowy Pine", height: 90),
            DecorationItem(sprite: "npcs_props/cabin_small", title: "Cottage", height: 110),
            DecorationItem(sprite: "npcs_props/cabin_large", title: "Cabin", height: 100),
            DecorationItem(sprite: "npcs_props/snowman_pot", title: "Snowman", height: 80),
            DecorationItem(sprite: "npcs_props/snowman_beanie", title: "Snowman", height: 80),
            DecorationItem(sprite: "npcs_props/lantern_ground", title: "Lantern", height: 36),
            DecorationItem(sprite: "santa/gift_sack", title: "Gift Sack", height: 44),
            DecorationItem(sprite: "npcs_props/drift_l", title: "Snowdrift", height: 44),
        ]
        default: []
        }
    }

    var scene: ThemeArt.Scene {
        switch self {
        case .rain: .rain
        case .christmas: .cabin
        default: .mystery(number)
        }
    }

    /// Icon tint, top to bottom.
    var colors: [Color] {
        switch self {
        case .rain: [Color(red: 0.36, green: 0.52, blue: 0.72), Color(red: 0.20, green: 0.30, blue: 0.46)]
        case .christmas: [Color(red: 0.86, green: 0.22, blue: 0.24), Color(red: 0.12, green: 0.45, blue: 0.30)]
        default: ThemeArt.mysteryColors(number)
        }
    }
}
