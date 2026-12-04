import AppKit

/// Bundled files: `Contents/Resources` inside the .app (scripts/build-app.sh copies them there),
/// SwiftPM's resource bundle under `swift run`.
enum AppResource {
    static func url(_ path: String) -> URL? {
        if let url = existing(path, in: Bundle.main) { return url }
        return existing(path, in: Bundle.module) // touched only when needed: it traps inside a packaged .app
    }

    private static func existing(_ path: String, in bundle: Bundle) -> URL? {
        guard let url = bundle.resourceURL?.appendingPathComponent(path),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// A PNG shown at `points` size (the file is drawn at 2x), optionally as a menu bar template.
    static func image(_ path: String, points: CGFloat, template: Bool = false) -> NSImage? {
        guard let url = url(path), let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: points, height: points)
        image.isTemplate = template
        return image
    }
}

/// Which version this is. The developer version (scripts/build-app.sh --dev) is its own app, "CozyMacWeather Dev"
/// (com.cozymacweather.app.dev), so it can run next to the customers' version. Both share the themes and presets
/// (Application Support) and the record of the user's own wallpaper.
enum AppIdentity {
    static let customerID = "com.cozymacweather.app"
    static let devID = "com.cozymacweather.app.dev"
    static var isDev: Bool { Bundle.main.bundleIdentifier == devID }
    /// "CozyMacWeather", or "CozyMacWeather Dev".
    static var name: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "CozyMacWeather" }
    /// What both versions must agree on (the user's own wallpaper): kept with the customers' version's settings.
    nonisolated(unsafe) static let shared: UserDefaults =
        Bundle.main.bundleIdentifier == customerID ? .standard : UserDefaults(suiteName: customerID) ?? .standard
    /// The other version (customers' ↔ developer's) is running too: leftovers on the desktop may be its own.
    static var otherRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: isDev ? customerID : devID).isEmpty
    }
    /// Posted by a version that just gave the user their wallpaper back: the other one puts its theme's up again.
    static let wallpaperReleased = Notification.Name("com.cozymacweather.wallpaperReleased")
}
