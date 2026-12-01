import SwiftUI

/// Small illustrations of the themes, drawn with Canvas. Canvas rasterises on the CPU, so only the one or two
/// previews the user is looking at animate (`animated`); everything else draws a single still frame.
/// Pass `time` to choose the still moment (snapshots, or when a parent timeline already drives the clock).
struct ThemeArt: View {
    enum Scene: Hashable {
        case rain, cabin, chimney, shoveler, snowman, sleigh, party, props, eggHunt, cupid, haunted, harvest, rainbow, beach, mystery(Int)
        case snowfall, rainfall // just the falling particles, on a transparent background
    }

    let scene: Scene
    var time: Double?
    var animated = true

    var body: some View {
        let sprites = SpriteLibrary.shared
        if !animated || time != nil {
            Canvas { ctx, size in Painter(size: size, t: time ?? 2.5, sprites: sprites).paint(scene, &ctx) }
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
                     "npcs_props/drift_s", "interactions_splats/snowman_walk", "reindeer/arrival_1",
                     "newyear/champagne", "newyear/glasses", "newyear/balloon_gold", "newyear/balloon_red",
                     "newyear/balloon_silver", "newyear/rocket_box", "newyear/disco_ball", "newyear/cork",
                     "world/house_rain", "rain/umbrella", "rain/duck", "rain/zeus", "rain/frog", "rain/puddle",
                     "world/house_easter", "easter/bunny", "easter/bunny_hop", "easter/basket", "easter/chick", "easter/tulips",
                     "easter/egg_1", "easter/egg_2", "easter/egg_3", "easter/egg_4", "easter/hatched",
                     "world/house_valentine", "valentine/cupid", "valentine/heart", "valentine/balloon_red", "valentine/balloon_pink",
                     "valentine/rosebush", "valentine/bench", "valentine/roses",
                     "world/house_halloween", "halloween/pumpkin", "halloween/pumpkin_cute", "halloween/ghost", "halloween/witch",
                     "halloween/bat_up", "halloween/bat_down", "halloween/grave", "halloween/cat", "halloween/tree",
                     "world/house_thanksgiving", "thanksgiving/tree", "thanksgiving/tree2", "thanksgiving/pumpkins", "thanksgiving/hay",
                     "thanksgiving/apples", "thanksgiving/leafpile",
                     "world/house_stpatrick", "stpatrick/leprechaun_stand", "stpatrick/leprechaun_jig", "stpatrick/pot", "stpatrick/clover",
                     "world/house_summer", "summer/palm", "summer/ball", "summer/parasol", "summer/castle", "summer/gull_up", "summer/gull_down",
                     "summer/crab"]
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
        case .party:
            sky(&ctx, rgb(0.04, 0.04, 0.12), rgb(0.16, 0.10, 0.30))
            fireworks(&ctx)
            sprite(&ctx, "newyear/balloon_red", x: w * 0.12, bottom: h * 0.70 + sin(t * 1.3) * 3, height: h * 0.42)
            sprite(&ctx, "newyear/balloon_gold", x: w * 0.90, bottom: h * 0.66 + sin(t * 1.1 + 1) * 3, height: h * 0.44)
            ctx.fill(Path(CGRect(x: 0, y: h * 0.86, width: w, height: h * 0.14)), with: .color(rgb(0.08, 0.06, 0.16)))
            sprite(&ctx, "newyear/champagne", x: w * 0.40, bottom: h * 0.92, height: h * 0.40)
            sprite(&ctx, "newyear/glasses", x: w * 0.62, bottom: h * 0.92, height: h * 0.26)
        case .beach: // sea and sand, a beach ball bouncing, gulls gliding over
            sky(&ctx, rgb(0.36, 0.7, 0.95), rgb(0.78, 0.92, 0.99))
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.68, y: h * 0.08, width: w * 0.22, height: w * 0.22)), with: .color(rgb(1, 0.86, 0.35)))
            ctx.fill(Path(CGRect(x: 0, y: h * 0.52, width: w, height: h * 0.14)), with: .color(rgb(0.22, 0.62, 0.86)))
            for k in 0..<5 { // little waves
                let x = (w * 0.22 * Double(k) + t * 18).truncatingRemainder(dividingBy: w * 1.1) - w * 0.05
                var wave = Path(); wave.move(to: CGPoint(x: x, y: h * 0.58)); wave.addQuadCurve(to: CGPoint(x: x + w * 0.1, y: h * 0.58), control: CGPoint(x: x + w * 0.05, y: h * 0.55))
                ctx.stroke(wave, with: .color(.white.opacity(0.8)), lineWidth: 2)
            }
            ctx.fill(Path(CGRect(x: 0, y: h * 0.64, width: w, height: h * 0.36)), with: .color(rgb(0.96, 0.86, 0.6)))
            sprite(&ctx, "summer/palm", x: w * 0.14, bottom: h * 0.74, height: h * 0.38)
            sprite(&ctx, "world/house_summer", x: w * 0.42, bottom: h * 0.7, height: h * 0.2)
            sprite(&ctx, "summer/parasol", x: w * 0.78, bottom: h * 0.8, height: h * 0.2)
            sprite(&ctx, "summer/castle", x: w * 0.62, bottom: h * 0.84, height: h * 0.09)
            sprite(&ctx, "summer/crab", x: w * 0.9, bottom: h * 0.88, height: h * 0.04)
            let u = (t / 1.2).truncatingRemainder(dividingBy: 1)
            sprite(&ctx, "summer/ball", x: w * 0.32, bottom: h * 0.86 - sin(u * .pi) * h * 0.14, height: h * 0.07)
            for k in 0..<3 {
                let g = (t / 9 + Double(k) * 0.12).truncatingRemainder(dividingBy: 1)
                sprite(&ctx, Int(t * 4 + Double(k)) % 3 == 0 ? "summer/gull_down" : "summer/gull_up", x: w * (1.1 - 1.3 * g),
                       bottom: h * (0.26 + 0.05 * Double(k)), height: h * 0.05)
            }
        case .rainbow: // green hills under a rainbow, the leprechaun jigging by his pot of gold
            sky(&ctx, rgb(0.45, 0.7, 0.95), rgb(0.82, 0.93, 0.98))
            let c = CGPoint(x: w * 0.5, y: h * 0.62)
            let bands = [rgb(0.9, 0.22, 0.29), rgb(0.95, 0.53, 0.16), rgb(1, 0.85, 0.23), rgb(0.29, 0.69, 0.42), rgb(0.23, 0.54, 0.88), rgb(0.54, 0.35, 0.82)]
            let grow = min(t / 2, 1)
            for (k, col) in bands.enumerated() {
                var arc = Path()
                arc.addArc(center: c, radius: w * 0.44 - CGFloat(k) * w * 0.035, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * grow), clockwise: false)
                ctx.stroke(arc, with: .color(col.opacity(0.85)), lineWidth: w * 0.036)
            }
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: h * 0.64))
            hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.62), control: CGPoint(x: w * 0.5, y: h * 0.54))
            hill.addLine(to: CGPoint(x: w, y: h)); hill.addLine(to: CGPoint(x: 0, y: h)); hill.closeSubpath()
            ctx.fill(hill, with: .color(rgb(0.36, 0.72, 0.3)))
            sprite(&ctx, "world/house_stpatrick", x: w * 0.25, bottom: h * 0.66, height: h * 0.22)
            sprite(&ctx, "stpatrick/pot", x: w * 0.82, bottom: h * 0.74, height: h * 0.1)
            sprite(&ctx, "stpatrick/clover", x: w * 0.1, bottom: h * 0.8, height: h * 0.1)
            let beat = Int(t * 4)
            sprite(&ctx, beat % 2 == 0 ? "stpatrick/leprechaun_jig" : "stpatrick/leprechaun_stand", x: w * 0.6,
                   bottom: h * 0.78 - (beat % 2 == 0 ? h * 0.02 : 0), height: h * 0.2)
        case .harvest: // a golden autumn afternoon on the farm, leaves drifting down
            sky(&ctx, rgb(0.55, 0.7, 0.9), rgb(0.98, 0.8, 0.55))
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: h * 0.64))
            hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.62), control: CGPoint(x: w * 0.5, y: h * 0.55))
            hill.addLine(to: CGPoint(x: w, y: h)); hill.addLine(to: CGPoint(x: 0, y: h)); hill.closeSubpath()
            ctx.fill(hill, with: .color(rgb(0.76, 0.66, 0.36)))
            sprite(&ctx, "thanksgiving/tree2", x: w * 0.12, bottom: h * 0.68, height: h * 0.34)
            sprite(&ctx, "world/house_thanksgiving", x: w * 0.45, bottom: h * 0.64, height: h * 0.25)
            sprite(&ctx, "thanksgiving/tree", x: w * 0.85, bottom: h * 0.66, height: h * 0.36)
            sprite(&ctx, "thanksgiving/hay", x: w * 0.72, bottom: h * 0.78, height: h * 0.08)
            sprite(&ctx, "thanksgiving/pumpkins", x: w * 0.28, bottom: h * 0.8, height: h * 0.09)
            sprite(&ctx, "thanksgiving/apples", x: w * 0.55, bottom: h * 0.82, height: h * 0.07)
            sprite(&ctx, "thanksgiving/leafpile", x: w * 0.85, bottom: h * 0.85, height: h * 0.05)
            let colors = [rgb(0.93, 0.45, 0.1), rgb(0.8, 0.18, 0.1), rgb(0.95, 0.72, 0.15)]
            for k in 0..<9 { // a few leaves drifting down
                let u = (t * 0.12 + Double(k) / 9).truncatingRemainder(dividingBy: 1)
                let x = w * (Double(k) / 9 + 0.05) + sin(u * 8 + Double(k)) * w * 0.05
                var leaf = Path(ellipseIn: CGRect(x: -4, y: -2, width: 8, height: 4))
                leaf = leaf.applying(CGAffineTransform(rotationAngle: u * 9 + Double(k)).concatenating(CGAffineTransform(translationX: x, y: h * u)))
                ctx.fill(leaf, with: .color(colors[k % 3]))
            }
        case .haunted: // a moonlit graveyard: the witch across the moon, bats, a ghost bobbing, pumpkins aglow
            sky(&ctx, rgb(0.1, 0.05, 0.18), rgb(0.42, 0.22, 0.48))
            let moon = CGRect(x: w * 0.55, y: h * 0.1, width: w * 0.34, height: w * 0.34)
            ctx.fill(Path(ellipseIn: moon.insetBy(dx: -w * 0.04, dy: -w * 0.04)), with: .color(rgb(1, 0.92, 0.6).opacity(0.25)))
            ctx.fill(Path(ellipseIn: moon), with: .color(rgb(1, 0.93, 0.66)))
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: h * 0.66))
            hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.63), control: CGPoint(x: w * 0.5, y: h * 0.56))
            hill.addLine(to: CGPoint(x: w, y: h)); hill.addLine(to: CGPoint(x: 0, y: h)); hill.closeSubpath()
            ctx.fill(hill, with: .color(rgb(0.16, 0.12, 0.2)))
            sprite(&ctx, "halloween/tree", x: w * 0.12, bottom: h * 0.7, height: h * 0.34)
            sprite(&ctx, "world/house_halloween", x: w * 0.42, bottom: h * 0.64, height: h * 0.24)
            sprite(&ctx, "halloween/grave", x: w * 0.78, bottom: h * 0.74, height: h * 0.08)
            sprite(&ctx, "halloween/pumpkin", x: w * 0.6, bottom: h * 0.78, height: h * 0.08)
            sprite(&ctx, "halloween/pumpkin_cute", x: w * 0.88, bottom: h * 0.8, height: h * 0.06)
            sprite(&ctx, "halloween/cat", x: w * 0.25, bottom: h * 0.78, height: h * 0.09)
            let u = (t / 7).truncatingRemainder(dividingBy: 1)
            sprite(&ctx, "halloween/witch", x: w * (1.2 - 1.4 * u), bottom: h * (0.3 - 0.08 * sin(u * .pi)), height: h * 0.14)
            for k in 0..<3 {
                let a = t * 1.3 + Double(k) * 2.1
                sprite(&ctx, Int(t * 8 + Double(k)) % 2 == 0 ? "halloween/bat_up" : "halloween/bat_down",
                       x: w * (0.3 + 0.18 * Double(k)) + cos(a) * w * 0.06, bottom: h * (0.2 + 0.05 * Double(k)) + sin(a * 1.4) * h * 0.03, height: h * 0.04)
            }
            sprite(&ctx, "halloween/ghost", x: w * 0.7, bottom: h * 0.6 + sin(t * 1.6) * 4, height: h * 0.13)
        case .cupid: // dusk in a rose garden: Cupid hovering, hearts drifting up, balloons tugging at their strings
            sky(&ctx, rgb(0.42, 0.2, 0.36), rgb(0.98, 0.66, 0.66))
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: h * 0.64))
            hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.62), control: CGPoint(x: w * 0.5, y: h * 0.55))
            hill.addLine(to: CGPoint(x: w, y: h)); hill.addLine(to: CGPoint(x: 0, y: h)); hill.closeSubpath()
            ctx.fill(hill, with: .color(rgb(0.36, 0.55, 0.36)))
            sprite(&ctx, "world/house_valentine", x: w * 0.28, bottom: h * 0.63, height: h * 0.24)
            sprite(&ctx, "valentine/bench", x: w * 0.62, bottom: h * 0.76, height: h * 0.09)
            sprite(&ctx, "valentine/rosebush", x: w * 0.12, bottom: h * 0.78, height: h * 0.1)
            sprite(&ctx, "valentine/roses", x: w * 0.86, bottom: h * 0.78, height: h * 0.13)
            sprite(&ctx, "valentine/balloon_red", x: w * 0.74, bottom: h * 0.72 + sin(t * 1.3) * 2, height: h * 0.26)
            sprite(&ctx, "valentine/balloon_pink", x: w * 0.8, bottom: h * 0.73 + sin(t * 1.1 + 1) * 2, height: h * 0.24)
            for k in 0..<6 { // hearts drifting up
                let u = (t * 0.25 + Double(k) / 6).truncatingRemainder(dividingBy: 1)
                ctx.opacity = 1 - u
                sprite(&ctx, "valentine/heart", x: w * (0.2 + 0.13 * Double(k)) + sin(u * 9 + Double(k)) * 6, bottom: h * (0.7 - 0.5 * u), height: h * 0.04)
                ctx.opacity = 1
            }
            sprite(&ctx, "valentine/cupid", x: w * 0.5, bottom: h * 0.42 + sin(t * 2.2) * 4, height: h * 0.22)
        case .eggHunt: // a spring morning: the bunny hopping, eggs hidden in the grass, a chick hatching
            sky(&ctx, rgb(0.55, 0.78, 0.95), rgb(0.86, 0.94, 0.98))
            var hill = Path()
            hill.move(to: CGPoint(x: 0, y: h * 0.62))
            hill.addQuadCurve(to: CGPoint(x: w, y: h * 0.6), control: CGPoint(x: w * 0.5, y: h * 0.52))
            hill.addLine(to: CGPoint(x: w, y: h)); hill.addLine(to: CGPoint(x: 0, y: h)); hill.closeSubpath()
            ctx.fill(hill, with: .color(rgb(0.52, 0.8, 0.38)))
            sprite(&ctx, "world/house_easter", x: w * 0.3, bottom: h * 0.6, height: h * 0.25)
            sprite(&ctx, "easter/tulips", x: w * 0.85, bottom: h * 0.62, height: h * 0.13)
            sprite(&ctx, "easter/basket", x: w * 0.8, bottom: h * 0.76, height: h * 0.1)
            sprite(&ctx, "easter/egg_1", x: w * 0.6, bottom: h * 0.74, height: h * 0.06)
            sprite(&ctx, "easter/egg_3", x: w * 0.38, bottom: h * 0.77, height: h * 0.06)
            let hatched = t.truncatingRemainder(dividingBy: 3) > 1.5
            sprite(&ctx, hatched ? "easter/hatched" : "easter/egg_2", x: w * 0.14, bottom: h * 0.76, height: h * (hatched ? 0.1 : 0.07))
            let hop = t.truncatingRemainder(dividingBy: 0.9) / 0.9
            sprite(&ctx, hop < 0.55 ? "easter/bunny_hop" : "easter/bunny", x: w * 0.56, bottom: h * 0.7 - sin(min(hop / 0.55, 1) * .pi) * h * 0.08,
                   height: h * 0.2)
        case .rain: // a cottage in a thunderstorm, Zeus on his cloud above it
            sky(&ctx, rgb(0.15, 0.20, 0.30), rgb(0.33, 0.42, 0.54))
            let flash = max(0, 1 - (t.truncatingRemainder(dividingBy: 4.2)) * 3) // lightning every few seconds
            if flash > 0 { ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .color(.white.opacity(0.28 * flash))) }
            sprite(&ctx, "rain/zeus", x: w * 0.76, bottom: h * 0.42 + sin(t * 1.4) * 2.5, height: h * 0.34)
            ground(&ctx, color: rgb(0.13, 0.17, 0.24))
            sprite(&ctx, "world/house_rain", x: w * 0.36, bottom: h * 0.9, height: h * 0.42)
            sprite(&ctx, "rain/puddle", x: w * 0.72, bottom: h * 0.93, height: h * 0.04)
            sprite(&ctx, "rain/umbrella", x: w * 0.78, bottom: h * 0.9, height: h * 0.2)
            sprite(&ctx, "rain/duck", x: w * 0.64, bottom: h * 0.92, height: h * 0.08)
            sprite(&ctx, "rain/frog", x: w * 0.9, bottom: h * 0.92, height: h * 0.07)
            rain(&ctx, 70)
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
        case .props: // the party things to place and click: a cork flying off, balloons, a box of rockets
            sky(&ctx, rgb(0.08, 0.06, 0.18), rgb(0.26, 0.14, 0.40))
            fireworks(&ctx)
            ctx.fill(Path(CGRect(x: 0, y: h * 0.84, width: w, height: h * 0.16)), with: .color(rgb(0.10, 0.07, 0.20)))
            sprite(&ctx, "newyear/balloon_silver", x: w * 0.16, bottom: h * 0.86 + sin(t * 1.2) * 2, height: h * 0.48)
            sprite(&ctx, "newyear/balloon_gold", x: w * 0.84, bottom: h * 0.86 + sin(t * 1.4 + 1) * 2, height: h * 0.52)
            sprite(&ctx, "newyear/disco_ball", x: w * 0.68, bottom: h * 0.88, height: h * 0.26)
            sprite(&ctx, "newyear/rocket_box", x: w * 0.30, bottom: h * 0.90, height: h * 0.20)
            sprite(&ctx, "newyear/champagne", x: w * 0.50, bottom: h * 0.90, height: h * 0.36)
            let u = (t * 0.7).truncatingRemainder(dividingBy: 1)
            sprite(&ctx, "newyear/cork", x: w * (0.50 + 0.25 * u), bottom: h * (0.50 - 0.35 * sin(u * .pi)), height: h * 0.05)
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

    /// All flakes go into two paths (near / far) so a frame is two fills, not hundreds.
    func snow(_ ctx: inout GraphicsContext, _ count: Int) {
        var near = Path(), far = Path()
        for i in 0..<scaled(count) {
            let speed = 14 + rnd(i, 1) * 26
            let y = (rnd(i, 2) * h + t * speed).truncatingRemainder(dividingBy: h + 8) - 4
            let x = rnd(i, 3) * w + sin(t * 0.9 + Double(i)) * 6
            let r = 0.8 + rnd(i, 4) * 1.8
            let flake = CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)
            if r > 1.7 { near.addEllipse(in: flake) } else { far.addEllipse(in: flake) }
        }
        ctx.fill(far, with: .color(.white.opacity(0.6)))
        ctx.fill(near, with: .color(.white.opacity(0.9)))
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

    static let party = [rgb(1, 0.80, 0.28), rgb(0.86, 0.89, 0.96), rgb(0.96, 0.26, 0.32), rgb(0.30, 0.56, 1),
                        rgb(0.30, 0.86, 0.50), rgb(1, 0.46, 0.76), rgb(0.68, 0.45, 1)]

    /// Bursts of sparks blooming and fading over the sky, one after another.
    func fireworks(_ ctx: inout GraphicsContext) {
        for k in 0..<3 {
            let period = 2.4, phase = (t / period + Double(k) / 3)
            let cycle = phase.rounded(.down), u = phase - cycle
            let seed = Int(cycle) * 7 + k * 13
            let c = CGPoint(x: (0.2 + 0.6 * rnd(seed, 51)) * w, y: (0.15 + 0.3 * rnd(seed, 52)) * h)
            let color = Self.party[seed % Self.party.count]
            let r = (1 - pow(1 - u, 3)) * h * (0.16 + 0.08 * rnd(seed, 53))
            let fade = 1 - u
            for s in 0..<18 {
                let a = Double(s) / 18 * 2 * .pi
                let p = CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r + u * u * h * 0.05)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)),
                         with: .radialGradient(Gradient(colors: [color.opacity(0.5 * fade), .clear]), center: p, startRadius: 0.5, endRadius: 4))
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2)), with: .color(.white.opacity(fade)))
            }
        }
    }

    func sparkles(_ ctx: inout GraphicsContext, _ count: Int) {
        var stars = Path()
        for i in 0..<scaled(count) {
            let s = (0.3 + 0.7 * abs(sin(t * 1.1 + Double(i) * 2.1))) * (2.5 + rnd(i, 31) * 3)
            let c = CGPoint(x: rnd(i, 32) * w, y: rnd(i, 33) * h - (t * 6).truncatingRemainder(dividingBy: h) * rnd(i, 34))
            var star = Path()
            star.move(to: CGPoint(x: c.x, y: c.y - s))
            for p in [CGPoint(x: c.x + s, y: c.y), CGPoint(x: c.x, y: c.y + s), CGPoint(x: c.x - s, y: c.y), CGPoint(x: c.x, y: c.y - s)] {
                star.addQuadCurve(to: p, control: c)
            }
            stars.addPath(star)
        }
        ctx.fill(stars, with: .color(.white.opacity(0.55)))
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
