import SwiftUI

/// Small animated illustrations of the themes, drawn with Canvas so a dozen can run at once cheaply.
/// Pass `time` to draw a fixed moment — for snapshots, or when a parent timeline already drives the clock.
struct ThemeArt: View {
    enum Scene: Hashable {
        case rain, cabin, chimney, shoveler, snowman, sleigh, mystery(Int)
        case snowfall, rainfall // just the falling particles, on a transparent background
    }

    let scene: Scene
    var time: Double?

    var body: some View {
        let sprites = SpriteLibrary.shared
        if let time {
            Canvas { ctx, size in Painter(size: size, t: time, sprites: sprites).paint(scene, &ctx) }
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                let t = timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
                Canvas { ctx, size in Painter(size: size, t: t, sprites: sprites).paint(scene, &ctx) }
            }
        }
    }

    /// Muted night colours that differ per placeholder slot.
    static func mysteryColors(_ n: Int) -> [Color] {
        let hue = (Double(n) * 0.137).truncatingRemainder(dividingBy: 1)
        return [Color(hue: hue, saturation: 0.45, brightness: 0.30),
                Color(hue: (hue + 0.06).truncatingRemainder(dividingBy: 1), saturation: 0.50, brightness: 0.52)]
    }
}

struct Sprite {
    let image: Image
    let aspect: CGFloat
}

@MainActor
enum SpriteLibrary {
    private static var images: [String: NSImage] = [:]

    /// Any sprite by its path under Resources/Sprites (without .png), cached.
    static func image(_ name: String) -> NSImage? {
        if let cached = images[name] { return cached }
        guard let url = AppResource.url("Sprites/\(name).png"), let image = NSImage(contentsOf: url) else { return nil }
        images[name] = image
        return image
    }

    /// The sprites the theme illustrations use, loaded once.
    static let shared: [String: Sprite] = {
        let names = ["npcs_props/tree_0", "npcs_props/tree_1", "npcs_props/cabin_small", "npcs_props/lantern_ground",
                     "npcs_props/drift_s", "interactions_splats/snowman_walk", "reindeer/arrival_1"]
            + (0..<4).map { "npcs_props/man_shovel_\($0)" } + (0..<5).map { "santa/chimney_stuck_\($0)" }
        var sprites: [String: Sprite] = [:]
        for name in names {
            guard let url = AppResource.url("Sprites/\(name).png"), let image = NSImage(contentsOf: url),
                  image.size.height > 0 else { continue }
            sprites[name] = Sprite(image: Image(nsImage: image), aspect: image.size.width / image.size.height)
        }
        return sprites
    }()
}

private func rgb(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r, green: g, blue: b) }

private struct Painter {
    let size: CGSize
    let t: Double
    let sprites: [String: Sprite]

    var w: CGFloat { size.width }
    var h: CGFloat { size.height }

    func paint(_ scene: ThemeArt.Scene, _ ctx: inout GraphicsContext) {
        switch scene {
        case .snowfall:
            snow(&ctx, 40)
        case .rainfall:
            rain(&ctx, 60)
        case .rain:
            sky(&ctx, rgb(0.15, 0.20, 0.30), rgb(0.33, 0.42, 0.54))
            window(&ctx)
            rain(&ctx, 70)
            ground(&ctx, color: rgb(0.13, 0.17, 0.24))
            ripples(&ctx)
        case .cabin:
            night(&ctx)
            ground(&ctx)
            sprite(&ctx, "npcs_props/tree_1", x: w * 0.15, bottom: h * 0.88, height: h * 0.40)
            sprite(&ctx, "npcs_props/cabin_small", x: w * 0.52, bottom: h * 0.92, height: h * 0.50)
            sprite(&ctx, "npcs_props/lantern_ground", x: w * 0.74, bottom: h * 0.90, height: h * 0.14)
            sprite(&ctx, "npcs_props/tree_0", x: w * 0.88, bottom: h * 0.90, height: h * 0.36)
            snow(&ctx, 40)
            lights(&ctx)
        case .chimney:
            night(&ctx)
            ground(&ctx)
            sprite(&ctx, "santa/chimney_stuck_\(Int(t * 6) % 5)", x: w * 0.5, bottom: h * 0.93, height: h * 0.52)
            snow(&ctx, 40)
            lights(&ctx)
        case .shoveler:
            sky(&ctx, rgb(0.42, 0.56, 0.78), rgb(0.80, 0.87, 0.96))
            ground(&ctx)
            sprite(&ctx, "npcs_props/drift_s", x: w * 0.82, bottom: h * 0.90, height: h * 0.16)
            sprite(&ctx, "npcs_props/man_shovel_\(Int(t * 3.5) % 4)", x: w * 0.42, bottom: h * 0.92, height: h * 0.58)
            snow(&ctx, 45)
        case .snowman:
            sky(&ctx, rgb(0.55, 0.68, 0.86), rgb(0.86, 0.91, 0.98))
            ground(&ctx)
            sprite(&ctx, "npcs_props/tree_0", x: w * 0.84, bottom: h * 0.88, height: h * 0.40)
            let x = -w * 0.15 + (t * 26).truncatingRemainder(dividingBy: w * 1.3)
            sprite(&ctx, "interactions_splats/snowman_walk", x: x, bottom: h * 0.92 - abs(sin(t * 6)) * 3, height: h * 0.48)
            snow(&ctx, 45)
        case .sleigh:
            night(&ctx)
            if let s = sprites["reindeer/arrival_1"] {
                let height = min(h * 0.36, w * 0.95 / s.aspect)
                let x = -w * 0.6 + (t * 45).truncatingRemainder(dividingBy: w * 2.2)
                sprite(&ctx, "reindeer/arrival_1", x: x, bottom: h * 0.62 + sin(t * 1.3) * 6, height: height)
            }
            snow(&ctx, 40)
        case .mystery(let n):
            let colors = ThemeArt.mysteryColors(n)
            sky(&ctx, colors[0], colors[1])
            sparkles(&ctx, 16)
            question(&ctx)
        }
    }

    // MARK: Pieces

    func scaled(_ n: Int) -> Int { Int(Double(n) * max(1, w / 180)) }

    /// Stable pseudo-random 0…1 per index and salt.
    func rnd(_ i: Int, _ salt: Double) -> Double {
        let v = sin(Double(i) * 12.9898 + salt * 78.233) * 43758.5453
        return v - v.rounded(.down)
    }

    func sky(_ ctx: inout GraphicsContext, _ top: Color, _ bottom: Color) {
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
    }

    func night(_ ctx: inout GraphicsContext) {
        sky(&ctx, rgb(0.05, 0.08, 0.20), rgb(0.19, 0.24, 0.45))
        for i in 0..<scaled(22) {
            let r = 0.5 + rnd(i, 21) * 0.9, a = 0.3 + 0.7 * abs(sin(t * 1.4 + Double(i)))
            ctx.fill(Path(ellipseIn: CGRect(x: rnd(i, 22) * w - r, y: rnd(i, 23) * h * 0.55 - r, width: 2 * r, height: 2 * r)),
                     with: .color(.white.opacity(a * 0.8)))
        }
        let c = CGPoint(x: w * 0.82, y: h * 0.24), r = h * 0.07
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r * 3, y: c.y - r * 3, width: r * 6, height: r * 6)),
                 with: .radialGradient(Gradient(colors: [.white.opacity(0.22), .clear]), center: c, startRadius: r, endRadius: r * 3))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(rgb(0.98, 0.96, 0.88)))
    }

    func ground(_ ctx: inout GraphicsContext, color: Color? = nil) {
        let top = h * 0.84
        var p = Path()
        p.move(to: CGPoint(x: 0, y: top + h * 0.02))
        p.addCurve(to: CGPoint(x: w, y: top + h * 0.01),
                   control1: CGPoint(x: w * 0.3, y: top - h * 0.05), control2: CGPoint(x: w * 0.65, y: top + h * 0.06))
        p.addLine(to: CGPoint(x: w, y: h + 2))
        p.addLine(to: CGPoint(x: 0, y: h + 2))
        p.closeSubpath()
        ctx.fill(p, with: .color(color ?? rgb(0.96, 0.98, 1)))
        if color == nil { ctx.stroke(p, with: .color(rgb(0.68, 0.79, 0.93)), lineWidth: 1.5) }
    }

    func snow(_ ctx: inout GraphicsContext, _ count: Int) {
        for i in 0..<scaled(count) {
            let speed = 14 + rnd(i, 1) * 26
            let y = (rnd(i, 2) * h + t * speed).truncatingRemainder(dividingBy: h + 8) - 4
            let x = rnd(i, 3) * w + sin(t * 0.9 + Double(i)) * 6
            let r = 0.8 + rnd(i, 4) * 1.8
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)),
                     with: .color(.white.opacity(0.55 + rnd(i, 5) * 0.4)))
        }
    }

    func rain(_ ctx: inout GraphicsContext, _ count: Int) {
        var path = Path()
        for i in 0..<scaled(count) {
            let speed = 240 + rnd(i, 1) * 120
            let y = (rnd(i, 2) * h + t * speed).truncatingRemainder(dividingBy: h + 30) - 15
            let x = rnd(i, 3) * (w + 30) - y * 0.12
            path.move(to: CGPoint(x: x, y: y))
            path.addLine(to: CGPoint(x: x + 1.6, y: y - 13))
        }
        ctx.stroke(path, with: .color(rgb(0.78, 0.86, 1).opacity(0.55)), lineWidth: 1.1)
    }

    /// A little app window with drops running down its front.
    func window(_ ctx: inout GraphicsContext) {
        let rect = CGRect(x: w * 0.5 - min(w * 0.32, h * 0.6), y: h * 0.28, width: min(w * 0.64, h * 1.2), height: h * 0.44)
        let shape = Path(roundedRect: rect, cornerRadius: 6)
        ctx.fill(shape, with: .color(.white.opacity(0.10)))
        ctx.stroke(shape, with: .color(.white.opacity(0.28)), lineWidth: 1)
        for (k, color) in [rgb(1, 0.37, 0.34), rgb(1, 0.75, 0.2), rgb(0.2, 0.8, 0.3)].enumerated() {
            let c = CGPoint(x: rect.minX + 8 + CGFloat(k) * 7, y: rect.minY + 7)
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 2, y: c.y - 2, width: 4, height: 4)), with: .color(color.opacity(0.8)))
        }
        for i in 0..<scaled(7) {
            let x = rect.minX + 8 + rnd(i, 7) * (rect.width - 16)
            let cycle = t / (2.2 + rnd(i, 8) * 1.6) + rnd(i, 9)
            let y = rect.minY + (cycle - cycle.rounded(.down)) * (rect.height + 4)
            ctx.fill(Path(CGRect(x: x - 0.6, y: max(rect.minY, y - 16), width: 1.2, height: min(16, y - rect.minY))),
                     with: .color(.white.opacity(0.2)))
            ctx.fill(Path(ellipseIn: CGRect(x: x - 2, y: y - 2.6, width: 4, height: 5.2)), with: .color(rgb(0.86, 0.93, 1).opacity(0.9)))
        }
    }

    func ripples(_ ctx: inout GraphicsContext) {
        for i in 0..<scaled(4) {
            let cycle = t / 1.4 + rnd(i, 11)
            let p = cycle - cycle.rounded(.down)
            let x = rnd(i + Int(cycle.rounded(.down)) * 31, 12) * w
            let r = 3 + p * 16
            ctx.stroke(Path(ellipseIn: CGRect(x: x - r, y: h * 0.92 - r * 0.28, width: 2 * r, height: r * 0.56)),
                       with: .color(.white.opacity((1 - p) * 0.5)), lineWidth: 1)
        }
    }

    /// Swagging string of twinkling bulbs along the top.
    func lights(_ ctx: inout GraphicsContext) {
        let swag = max(70, w / CGFloat(max(1, Int(w / 90)))), sag = h * 0.05, top = h * 0.03
        func y(_ x: CGFloat) -> CGFloat { top + sag * abs(sin(.pi * x / swag)) }
        var wire = Path()
        wire.move(to: CGPoint(x: 0, y: y(0)))
        for x in stride(from: 4, through: w, by: 4) { wire.addLine(to: CGPoint(x: x, y: y(x))) }
        ctx.stroke(wire, with: .color(rgb(0.10, 0.22, 0.14)), lineWidth: 1.4)
        let palette = [rgb(1, 0.28, 0.25), rgb(1, 0.80, 0.25), rgb(0.30, 0.85, 0.40), rgb(0.35, 0.60, 1), rgb(1, 0.45, 0.80)]
        for (i, x) in stride(from: CGFloat(9), to: w, by: 18).enumerated() {
            let b = 0.55 + 0.45 * sin(t * 2.6 + Double(i) * 1.9)
            let c = CGPoint(x: x, y: y(x) + 4), color = palette[i % palette.count]
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 9, y: c.y - 9, width: 18, height: 18)),
                     with: .radialGradient(Gradient(colors: [color.opacity(0.55 * b), .clear]), center: c, startRadius: 1, endRadius: 9))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x - 1.8, y: c.y - 2.4, width: 3.6, height: 4.8)), with: .color(color.opacity(0.6 + 0.4 * b)))
        }
    }

    func sparkles(_ ctx: inout GraphicsContext, _ count: Int) {
        for i in 0..<scaled(count) {
            let s = (0.3 + 0.7 * abs(sin(t * 1.1 + Double(i) * 2.1))) * (2.5 + rnd(i, 31) * 3)
            let c = CGPoint(x: rnd(i, 32) * w, y: rnd(i, 33) * h - (t * 6).truncatingRemainder(dividingBy: h) * rnd(i, 34))
            var star = Path()
            star.move(to: CGPoint(x: c.x, y: c.y - s))
            for p in [CGPoint(x: c.x + s, y: c.y), CGPoint(x: c.x, y: c.y + s), CGPoint(x: c.x - s, y: c.y), CGPoint(x: c.x, y: c.y - s)] {
                star.addQuadCurve(to: p, control: c)
            }
            ctx.fill(star, with: .color(.white.opacity(0.25 + 0.5 * s / 5.5)))
        }
    }

    func question(_ ctx: inout GraphicsContext) {
        let text = Text("?").font(.system(size: h * 0.42 * (1 + 0.04 * sin(t * 2)), weight: .black, design: .rounded))
            .foregroundColor(.white)
        let at = CGPoint(x: w / 2, y: h * 0.44)
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 14))
            layer.opacity = 0.55
            layer.draw(text, at: at)
        }
        var front = ctx
        front.opacity = 0.9
        front.draw(text, at: at)
    }

    func sprite(_ ctx: inout GraphicsContext, _ name: String, x: CGFloat, bottom: CGFloat, height: CGFloat) {
        guard let s = sprites[name] else { return }
        ctx.draw(s.image, in: CGRect(x: x - height * s.aspect / 2, y: bottom - height, width: height * s.aspect, height: height))
    }
}
