import AppKit
import Observation

struct DecorationItem: Identifiable {
    let sprite: String  // path under Resources/Sprites, without .png
    let title: String
    let height: Double  // default height in points
    var id: String { sprite }
}

/// A sprite the user placed on one display in Theme Studio.
struct Decoration: Codable, Identifiable, Equatable {
    var id = UUID()
    var sprite: String
    /// `NSScreen.localizedName` of the display it sits on.
    var screen: String
    /// Bottom-centre of the sprite as fractions of the display: x from the left, y from the bottom.
    var x: Double
    var y: Double
    var height: Double
}

/// Everything the user set up for one theme. Saved per theme, so switching back restores it exactly.
struct ThemeConfig: Codable, Equatable {
    var intensity = 0.5
    var wind = 0.15
    var accumulation = true
    var melting = true
    var christmasFrame = true
    var decorations: [Decoration] = []
}

/// Saved theme setups and the theme on the desktop.
@MainActor @Observable
final class ThemeStore {
    static let shared = ThemeStore()

    private(set) var configs: [String: ThemeConfig] = [:]

    private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("themes.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.file),
           let saved = try? JSONDecoder().decode([String: ThemeConfig].self, from: data) {
            configs = saved
        }
    }

    func config(_ theme: Theme) -> ThemeConfig { configs[theme.rawValue] ?? ThemeConfig() }

    /// The setup currently on the desktop (a locked theme falls back to Rain's).
    var live: ThemeConfig { config(WeatherSettings.shared.effectiveTheme) }

    /// Puts `theme` on the desktop: its saved setup and its wallpaper.
    func activate(_ theme: Theme) {
        WeatherSettings.shared.theme = theme
        apply(config(theme))
        WallpaperManager.apply(theme)
    }

    func save(_ config: ThemeConfig, for theme: Theme) {
        configs[theme.rawValue] = config
        if let data = try? JSONEncoder().encode(configs) { try? data.write(to: Self.file, options: .atomic) }
        if WeatherSettings.shared.effectiveTheme == theme { apply(config) }
    }

    private func apply(_ config: ThemeConfig) {
        let s = WeatherSettings.shared
        s.intensity = config.intensity
        s.wind = config.wind
        s.accumulation = config.accumulation
        s.melting = config.melting
        s.christmasFrame = config.christmasFrame
    }
}
