import AppKit
import Observation

enum OverlayLayer: String, CaseIterable, Identifiable {
    case behind, front

    var id: Self { self }
    var title: String { self == .behind ? "Behind everything" : "In front of everything" }

    /// Behind everything: just over the wallpaper, under the Desktop's folders, open windows and all that's built
    /// (that lives in the `.floating` characters window). In front of everything: over that window too.
    var windowLevel: NSWindow.Level {
        switch self {
        case .behind: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        case .front: NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        }
    }
}

@MainActor @Observable
final class WeatherSettings {
    static let shared = WeatherSettings()

    /// The theme on the desktop; nil until the user picks one. Every launch starts with a clean desktop: the
    /// theme is chosen anew each time (its setup — world, snow, characters — is kept by `ThemeStore`).
    var theme: Theme? {
        didSet {
            if theme == nil, changesWallpaper { WallpaperManager.restoreOriginal() } // off: the user's own wallpaper
            Sound.updateMusic()
        }
    }
    /// The wallpapers' look, chosen at the top of the Dashboard. Every launch starts on the cartoon ones; the
    /// painted ones are part of Unlimited.
    var wallpaperStyle: WallpaperStyle = .animated {
        didSet {
            guard wallpaperStyle != oldValue else { return }
            WallpaperManager.prewarmThumbnails(style: effectiveWallpaperStyle)
            if let theme = effectiveTheme { WallpaperManager.apply(theme) }
        }
    }
    var effectiveWallpaperStyle: WallpaperStyle { wallpaperStyle == .theme && LicenseManager.shared.isPro ? .theme : .animated }
    var layer: OverlayLayer { didSet { save(layer.rawValue, "layer") } }
    /// 0…1, scales particle count (0 = only user-drawn clouds snow).
    var intensity: Double { didSet { save(intensity, "intensity") } }
    /// -1 (left) … 1 (right).
    var wind: Double { didSet { save(wind, "wind") } }
    var maxPerformance: Bool { didSet { save(maxPerformance, "maxPerformance") } }
    /// Snow settles on windows / Dock / screen bottom and rain collects on window tops.
    var accumulation: Bool { didSet { save(accumulation, "accumulation") } }
    /// Drifts slowly melt so they never grow over the screen.
    var melting: Bool { didSet { save(melting, "melting") } }
    /// Festive garland with twinkling lights around every display.
    var christmasFrame: Bool { didSet { save(christmasFrame, "christmasFrame") } }
    /// A window filling the screen: the theme dresses the menu bar and the Dock.
    var screenBars: Bool { didSet { save(screenBars, "screenBars") } }
    /// Christmas: the man and woman shovelling snow on the Dock and the screen bottom.
    var shovellers: Bool { didSet { save(shovellers, "shovellers") } }
    /// Sounds of what happens on the desktop, and carols in the background (Christmas).
    var soundEffects: Bool { didSet { save(soundEffects, "soundEffects") } }
    var music: Bool { didSet { save(music, "music"); Sound.updateMusic() } }
    var soundVolume: Double { didSet { save(soundVolume, "soundVolume"); Sound.updateMusic() } }
    /// New Year's Eve: where the user celebrates (a time zone identifier) — the clock in the corner shows that
    /// time and midnight comes there.
    var newYearZone: String { didSet { save(newYearZone, "newYearZone"); Fireworks.timeZone = newYearTimeZone } }
    var newYearTimeZone: TimeZone { TimeZone(identifier: newYearZone) ?? .current }
    /// Santa was knocked into the snow during a visit: he is now a character and no longer flies in.
    var santaUnlocked: Bool { didSet { save(santaUnlocked, "santaUnlocked") } }
    /// Where the unlocked Santa stands; nil = not on the desktop.
    var santaSpot: SantaSpot? {
        didSet {
            if let santaSpot, let data = try? JSONEncoder().encode(santaSpot) { save(data, "santaSpot") }
            else { UserDefaults.standard.removeObject(forKey: "santaSpot") }
        }
    }
    /// Choosing a theme also sets its wallpaper.
    var changesWallpaper: Bool {
        didSet {
            save(changesWallpaper, "changesWallpaper")
            if changesWallpaper { WallpaperManager.protectOnExit() }
            if !changesWallpaper { WallpaperManager.restoreOriginal() }
        }
    }
    /// User pause (hotkey / popover). Not persisted — the app always starts running. Paused, the theme is off:
    /// the user's own wallpaper comes back (and the theme's returns when it plays again).
    var isPaused = false {
        didSet {
            Sound.updateMusic()
            guard isPaused != oldValue, changesWallpaper else { return }
            if isPaused { WallpaperManager.restoreOriginal() } else if let theme = effectiveTheme { WallpaperManager.apply(theme) }
        }
    }
    /// Displays asleep, screen locked or the user session switched away: nothing should render.
    var isSystemPaused = false { didSet { if isSystemPaused != oldValue { Sound.updateMusic() } } }
    /// The pointer is a cloud and the next drag draws a new snow cloud.
    var isDrawingCloud = false
    /// Low Power Mode: 20 FPS and half the particles.
    var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// The theme actually shown (nil = none chosen yet): locked or unfinished themes fall back to free Rain.
    var effectiveTheme: Theme? {
        guard let theme else { return nil }
        return theme.isAvailable && (theme.isFree || LicenseManager.shared.isPro) ? theme : .rain
    }
    var hasTheme: Bool { theme != nil }
    var effectiveMode: WeatherMode { effectiveTheme?.weather ?? .rain }
    /// Christmas extras (desktop toys, the frame) are live.
    var isChristmas: Bool { effectiveTheme == .christmas }
    /// A theme with its own world is on: people, placed things, music and the full-screen backdrop are live.
    var hasWorld: Bool { effectiveTheme?.hasWorld ?? false }

    private init() {
        #if DEBUG // dev aid: `--backgrounds theme` starts on the painted wallpapers
        if let i = CommandLine.arguments.firstIndex(of: "--backgrounds"), i + 1 < CommandLine.arguments.count,
           let style = WallpaperStyle.allCases.first(where: { $0.rawValue.lowercased() == CommandLine.arguments[i + 1].lowercased() }) {
            wallpaperStyle = style
        }
        #endif
        let d = UserDefaults.standard
        d.removeObject(forKey: "theme") // older versions remembered it and started with it on
        theme = nil
        #if DEBUG // dev aid: `-theme christmas` starts with a theme on
        if let i = CommandLine.arguments.firstIndex(of: "-theme"), i + 1 < CommandLine.arguments.count {
            theme = Theme(rawValue: CommandLine.arguments[i + 1])
        }
        #endif
        layer = OverlayLayer(rawValue: d.string(forKey: "layer") ?? "") ?? .front
        intensity = d.object(forKey: "intensity") as? Double ?? 0.5
        wind = d.object(forKey: "wind") as? Double ?? 0.15
        maxPerformance = d.bool(forKey: "maxPerformance")
        accumulation = d.object(forKey: "accumulation") as? Bool ?? true
        melting = d.object(forKey: "melting") as? Bool ?? true
        christmasFrame = d.object(forKey: "christmasFrame") as? Bool ?? false
        screenBars = d.object(forKey: "screenBars") as? Bool ?? true
        changesWallpaper = d.object(forKey: "changesWallpaper") as? Bool ?? true
        shovellers = d.object(forKey: "shovellers") as? Bool ?? true
        soundEffects = d.object(forKey: "soundEffects") as? Bool ?? true
        music = d.object(forKey: "music") as? Bool ?? true
        soundVolume = d.object(forKey: "soundVolume") as? Double ?? 0.6
        let zone = d.string(forKey: "newYearZone") ?? TimeZone.current.identifier
        newYearZone = zone
        Fireworks.timeZone = TimeZone(identifier: zone) ?? .current
        // Until there are accounts, the easter egg is earned anew in every run: each launch Santa is locked again.
        d.removeObject(forKey: "santaUnlocked")
        d.removeObject(forKey: "santaSpot")
        santaUnlocked = false
        santaSpot = d.data(forKey: "santaSpot").flatMap { try? JSONDecoder().decode(SantaSpot.self, from: $0) }
    }

    private func save(_ value: Any, _ key: String) {
        UserDefaults.standard.set(value, forKey: key)
    }
}

/// Runs `body` now and again every time an observable property it read changes.
@MainActor
func track(_ body: @escaping @MainActor () -> Void) {
    withObservationTracking(body) {
        Task { @MainActor in track(body) }
    }
}
