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

    /// Saves the scene now being edited (a name already used replaces that preset).
    func save(name: String, theme: Theme, config: ThemeConfig, layout: WorldLayout?) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let picture = Self.thumbnail(theme: theme, layout: layout)
        if let i = presets.firstIndex(where: { $0.name == trimmed && $0.theme == theme.rawValue }) {
            presets[i].config = config
            presets[i].thumbnail = picture
            presets[i].created = Date()
        } else {
            presets.insert(Preset(name: trimmed, theme: theme.rawValue, config: config, thumbnail: picture), at: 0)
        }
        write()
    }

    func rename(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let i = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[i].name = trimmed
        write()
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
