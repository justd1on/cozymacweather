import AppKit

/// Sets each theme's wallpaper on every display and remembers the user's own wallpaper so it can be restored.
@MainActor
enum WallpaperManager {
    private static let originalsKey = "originalWallpapers"

    /// Wallpapers are copied here before use, so the desktop never points into the app bundle.
    private static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather/Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(for theme: Theme) -> URL? {
        theme.wallpaper.flatMap { AppResource.url("Wallpapers/\($0)") }
    }

    /// Sets the theme's wallpaper on all displays (the current Space of each, as macOS allows).
    static func apply(_ theme: Theme) {
        guard WeatherSettings.shared.changesWallpaper, let source = url(for: theme) else { return }
        let target = folder.appendingPathComponent(source.lastPathComponent)
        try? FileManager.default.removeItem(at: target)
        guard (try? FileManager.default.copyItem(at: source, to: target)) != nil else { return }
        for screen in NSScreen.screens {
            rememberOriginal(of: screen)
            try? NSWorkspace.shared.setDesktopImageURL(target, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true,
            ])
        }
    }

    static var hasOriginal: Bool { !originals.isEmpty }

    /// Puts back the wallpapers the user had before the first theme changed them.
    static func restoreOriginal() {
        for screen in NSScreen.screens {
            guard let path = originals[screen.localizedName], FileManager.default.fileExists(atPath: path) else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [:])
        }
        UserDefaults.standard.removeObject(forKey: originalsKey)
    }

    private static var originals: [String: String] {
        UserDefaults.standard.dictionary(forKey: originalsKey) as? [String: String] ?? [:]
    }

    private static func rememberOriginal(of screen: NSScreen) {
        var saved = originals
        guard saved[screen.localizedName] == nil, let current = NSWorkspace.shared.desktopImageURL(for: screen),
              !current.path.hasPrefix(folder.path) else { return }
        saved[screen.localizedName] = current.path
        UserDefaults.standard.set(saved, forKey: originalsKey)
    }

    // MARK: Thumbnails

    private static var thumbnails: [String: NSImage] = [:]

    /// Downscaled wallpaper for previews (decoding the full image for every card would waste memory).
    static func thumbnail(for theme: Theme, maxPixels: Int = 1600) -> NSImage? {
        let key = "\(theme.rawValue)-\(maxPixels)"
        if let cached = thumbnails[key] { return cached }
        guard let url = url(for: theme), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        thumbnails[key] = thumbnail
        return thumbnail
    }
}
