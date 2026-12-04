import AppKit

/// A scene the user built in Theme Studio and saved under a name: the theme, its settings and everything placed in
/// its world, with a picture of it for the Dashboard.
struct Preset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var theme: String
    var config: ThemeConfig
    var created = Date()
    var thumbnail: Data?   // PNG
    /// The backgrounds it was saved with ("Animated" or the painted 4K "Theme"): opening it brings them back.
    var wallpaperStyle: String?
}

@MainActor @Observable
final class PresetStore {
    static let shared = PresetStore()

    private(set) var presets: [Preset] = []

    private static var file: URL {
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("presets.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode([Preset].self, from: data) {
            presets = saved
        }
    }

    private func write() {
        if let data = try? JSONEncoder().encode(presets) { try? data.write(to: Self.file, options: .atomic) }
    }

    /// Another preset already has this name (names are unique, whatever the case)?
    func isTaken(_ name: String, except id: UUID? = nil) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return presets.contains { $0.id != id && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
    }

    /// Saves the scene now being edited as a new preset, with the backgrounds now on. Nil when the name is empty or
    /// already taken.
    @discardableResult
    func save(name: String, theme: Theme, config: ThemeConfig, layout: WorldLayout?) -> UUID? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isTaken(trimmed) else { return nil }
        let preset = Preset(name: trimmed, theme: theme.rawValue, config: config, thumbnail: Self.thumbnail(theme: theme, layout: layout),
                            wallpaperStyle: WeatherSettings.shared.effectiveWallpaperStyle.rawValue)
        presets.insert(preset, at: 0)
        write()
        return preset.id
    }

    /// The preset opened in Theme Studio, saved again: its scene, picture and backgrounds as they are now.
    func update(_ id: UUID, config: ThemeConfig, layout: WorldLayout?) {
        guard let i = presets.firstIndex(where: { $0.id == id }), let theme = Theme(rawValue: presets[i].theme) else { return }
        presets[i].config = config
        presets[i].thumbnail = Self.thumbnail(theme: theme, layout: layout)
        presets[i].wallpaperStyle = WeatherSettings.shared.effectiveWallpaperStyle.rawValue
        write()
    }

    func preset(_ id: UUID?) -> Preset? { presets.first { $0.id == id } }

    /// False when the name is empty or another preset has it.
    @discardableResult
    func rename(_ id: UUID, to name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isTaken(trimmed, except: id), let i = presets.firstIndex(where: { $0.id == id }) else { return false }
        presets[i].name = trimmed
        write()
        return true
    }

    func delete(_ id: UUID) {
        presets.removeAll { $0.id == id }
        write()
    }

    /// The scene drawn small: the theme's wallpaper with everything placed on it, where it stands on the screen.
    static func thumbnail(theme: Theme, layout: WorldLayout?) -> Data? {
        let screen = layout?.screen.size ?? NSScreen.main?.frame.size ?? CGSize(width: 1440, height: 900)
        let size = CGSize(width: 480, height: (480 * screen.height / max(screen.width, 1)).rounded())
        let k = size.width / screen.width, px: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * px), height: Int(size.height * px), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: px, y: px)
        ctx.setFillColor(CGColor(srgbRed: 0.1, green: 0.14, blue: 0.28, alpha: 1))
        ctx.fill(CGRect(origin: .zero, size: size))
        if let wallpaper = WallpaperManager.thumbnail(for: theme, maxPixels: 1000)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            let w = CGFloat(wallpaper.width), h = CGFloat(wallpaper.height), s = max(size.width / w, size.height / h)
            ctx.draw(wallpaper, in: CGRect(x: (size.width - w * s) / 2, y: (size.height - h * s) / 2, width: w * s, height: h * s))
        }
        ctx.scaleBy(x: k, y: k)
        for p in layout?.placed ?? [] { ctx.draw(p.art.image, in: p.frame) }
        for string in layout?.lights ?? [] { Lights.draw(ctx, from: string.a, to: string.b, kind: string.object.kind) }
        guard let image = ctx.makeImage() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
