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
