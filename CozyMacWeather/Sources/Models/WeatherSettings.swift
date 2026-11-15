import AppKit
import Observation

enum OverlayLayer: String, CaseIterable, Identifiable {
    case behind, front

    var id: Self { self }
    var title: String { self == .behind ? "Behind Windows" : "In Front" }

    var windowLevel: NSWindow.Level {
        switch self {
        case .behind: NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        case .front: .floating
        }
    }
}

@MainActor @Observable
final class WeatherSettings {
    static let shared = WeatherSettings()

    var mode: WeatherMode { didSet { save(mode.rawValue, "mode") } }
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
    /// User pause (hotkey / popover). Not persisted — the app always starts running.
    var isPaused = false
    /// Displays asleep, screen locked or the user session switched away: nothing should render.
    var isSystemPaused = false
    /// The pointer is a cloud and the next drag draws a new snow cloud.
    var isDrawingCloud = false
    /// Low Power Mode: 20 FPS and half the particles.
    var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    /// The mode actually rendered: Pro modes fall back to Snow without a license.
    var effectiveMode: WeatherMode { mode.isPro && !LicenseManager.shared.isPro ? .snow : mode }

    private init() {
        let d = UserDefaults.standard
        mode = WeatherMode(rawValue: d.string(forKey: "mode") ?? "") ?? .snow
        layer = OverlayLayer(rawValue: d.string(forKey: "layer") ?? "") ?? .behind
        intensity = d.object(forKey: "intensity") as? Double ?? 0.5
        wind = d.object(forKey: "wind") as? Double ?? 0.15
        maxPerformance = d.bool(forKey: "maxPerformance")
        accumulation = d.object(forKey: "accumulation") as? Bool ?? true
        melting = d.object(forKey: "melting") as? Bool ?? true
        christmasFrame = d.object(forKey: "christmasFrame") as? Bool ?? true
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
