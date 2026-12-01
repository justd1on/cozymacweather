// Draws the bundled theme wallpapers in the sprites' cartoon style (thick dark outlines, flat colours, glowing lights).
//
//   swiftc -O scripts/wallpapers/make_wallpapers.swift -o build/make_wallpapers && build/make_wallpapers
//
// Writes the "Animated" (cartoon) wallpapers, Sources/Resources/Wallpapers/animated/<theme>.jpg, at 3840x2160 (16:9).
// Everything is designed in a 1600x1000 space with y pointing down and saved without its top and bottom 5%; the menu
// bar covers the top ~3% and the Dock the bottom ~6%, so the focal points sit in between.
import AppKit
import CoreGraphics

let pixelSize = CGSize(width: 3840, height: 2400)
let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(colorSpace: sRGB, components: [r, g, b, a])! }
let ink = rgb(0.11, 0.09, 0.17)

/// Deterministic random numbers, so every run draws the same picture.
struct RNG {
    var state: UInt64
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double(z ^ (z >> 31)) / Double(UInt64.max)
    }
    mutating func r(_ a: Double, _ b: Double) -> CGFloat { CGFloat(a + (b - a) * next()) }
    mutating func chance(_ p: Double) -> Bool { next() < p }
}

func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint {
    let u = 1 - t
    return CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
}

func mix(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }

final class Canvas {
    let ctx: CGContext

    init() {
        ctx = CGContext(data: nil, width: Int(pixelSize.width), height: Int(pixelSize.height), bitsPerComponent: 8,
                        bytesPerRow: 0, space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let s = pixelSize.height / 1000
        ctx.translateBy(x: 0, y: pixelSize.height)
        ctx.scaleBy(x: s, y: -s)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.interpolationQuality = .high
    }

    func fill(_ p: CGPath, _ c: CGColor) { ctx.addPath(p); ctx.setFillColor(c); ctx.fillPath() }

    func stroke(_ p: CGPath, _ c: CGColor = ink, _ width: CGFloat = 3.2) {
        ctx.addPath(p); ctx.setStrokeColor(c); ctx.setLineWidth(width); ctx.strokePath()
    }

    /// Flat fill with the sprites' dark outline.
    func shape(_ p: CGPath, _ c: CGColor, outline: CGFloat = 3.2) { fill(p, c); stroke(p, ink, outline) }

    func gradient(_ clip: CGPath?, _ stops: [(CGFloat, CGColor)], from: CGPoint, to: CGPoint) {
        ctx.saveGState()
        if let clip { ctx.addPath(clip); ctx.clip() }
        let g = CGGradient(colorsSpace: sRGB, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
        ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        ctx.restoreGState()
    }

    /// Soft light: a radial fade from `alpha` to nothing.
    func glow(_ c: CGPoint, _ radius: CGFloat, _ color: (Double, Double, Double), _ alpha: Double) {
        let g = CGGradient(colorsSpace: sRGB, colors: [rgb(color.0, color.1, color.2, alpha), rgb(color.0, color.1, color.2, alpha * 0.35),
                                                       rgb(color.0, color.1, color.2, 0)] as CFArray, locations: [0, 0.35, 1])!
        ctx.drawRadialGradient(g, startCenter: c, startRadius: 0, endCenter: c, endRadius: radius, options: [])
    }

    /// Draws inside `clip` only.
    func inside(_ clip: CGPath, _ body: () -> Void) {
        ctx.saveGState(); ctx.addPath(clip); ctx.clip(); body(); ctx.restoreGState()
    }

    /// Saved at 16:9 (3840x2160): the middle of the 1600x1000 design (y 50…950). A display of another shape shows
    /// the middle of it in turn (macOS fills the screen and cuts off what doesn't fit).
    func save(_ name: String, to folder: URL) {
        let full = ctx.makeImage()!
        let crop = CGFloat(full.height) * 0.05
        let image = full.cropping(to: CGRect(x: 0, y: crop, width: CGFloat(full.width), height: CGFloat(full.height) - 2 * crop))!
        let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.86])!
        try! data.write(to: folder.appendingPathComponent(name))
        print("wrote \(name) (\(data.count / 1024) KB)")
    }
}

func ellipse(_ c: CGPoint, _ rx: CGFloat, _ ry: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: 2 * rx, height: 2 * ry), transform: nil)
}

func polygon(_ points: [CGPoint]) -> CGPath {
    let p = CGMutablePath(); p.addLines(between: points); p.closeSubpath(); return p
}

/// Hanging catenary-like curve between two points.
func swag(_ a: CGPoint, _ b: CGPoint, sag: CGFloat, steps: Int = 40) -> [CGPoint] {
    (0...steps).map { i in
        let t = CGFloat(i) / CGFloat(steps)
        let p = mix(a, b, t)
        return CGPoint(x: p.x, y: p.y + sag * 4 * t * (1 - t))
    }
}

// MARK: - Shared pieces

extension Canvas {
    func stars(_ rng: inout RNG, count: Int, maxY: CGFloat) {
        for _ in 0..<count {
            let p = CGPoint(x: rng.r(0, 1600), y: rng.r(0, Double(maxY)) * rng.r(0.4, 1))
            let r = rng.r(0.6, 1.8)
            fill(ellipse(p, r, r), rgb(1, 0.97, 0.88, Double(rng.r(0.4, 0.95))))
        }
        for _ in 0..<14 { // a few four-point sparkles
            let c = CGPoint(x: rng.r(40, 1560), y: rng.r(30, Double(maxY) * 0.8)), s = rng.r(5, 10)
            glow(c, s * 3, (1, 0.95, 0.8), 0.3)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: c.x, y: c.y - s))
            for q in [CGPoint(x: c.x + s, y: c.y), CGPoint(x: c.x, y: c.y + s), CGPoint(x: c.x - s, y: c.y), CGPoint(x: c.x, y: c.y - s)] {
                p.addQuadCurve(to: q, control: c)
            }
            fill(p, rgb(1, 0.97, 0.85))
        }
    }

    /// String of glowing bulbs hanging between two points.
    func lights(from a: CGPoint, to b: CGPoint, sag: CGFloat, spacing: CGFloat = 17, _ rng: inout RNG) {
        let points = swag(a, b, sag: sag)
        let wire = CGMutablePath(); wire.addLines(between: points)
        stroke(wire, rgb(0.08, 0.16, 0.12), 2)
        let colors: [(Double, Double, Double)] = [(1, 0.3, 0.28), (1, 0.82, 0.3), (0.35, 0.9, 0.45), (0.4, 0.65, 1), (1, 0.5, 0.82)]
        var travelled: CGFloat = 0, next: CGFloat = spacing / 2, k = Int(rng.r(0, 5))
        for (p, q) in zip(points, points.dropFirst()) {
            let d = hypot(q.x - p.x, q.y - p.y)
            while next <= travelled + d {
                let pos = mix(p, q, (next - travelled) / d), c = colors[k % colors.count]
                let bulb = CGPoint(x: pos.x, y: pos.y + 5)
                glow(bulb, 16, c, 0.55)
                shape(ellipse(bulb, 3.2, 4.4), rgb(c.0, c.1, c.2), outline: 1.4)
                fill(ellipse(CGPoint(x: bulb.x - 1, y: bulb.y - 1.5), 1, 1.4), rgb(1, 1, 1, 0.8))
                next += spacing; k += 1
            }
            travelled += d
        }
    }

    /// Thick snow lying on top of a sloped edge, with rounded drips hanging off it.
    func snowCap(left: CGPoint, apex: CGPoint, right: CGPoint, depth: CGFloat, _ rng: inout RNG) {
        let p = CGMutablePath()
        let l = mix(apex, left, depth), r = mix(apex, right, depth)
        p.move(to: CGPoint(x: apex.x, y: apex.y - 5))
        p.addLine(to: CGPoint(x: l.x - 5, y: l.y + 2))
        let bumps = max(3, Int(hypot(r.x - l.x, r.y - l.y) / 22))
        for i in 1...bumps {
            let t = CGFloat(i) / CGFloat(bumps)
            let q = mix(CGPoint(x: l.x - 5, y: l.y + 2), CGPoint(x: r.x + 5, y: r.y + 2), t)
            let control = mix(CGPoint(x: l.x - 5, y: l.y + 2), CGPoint(x: r.x + 5, y: r.y + 2), t - 0.5 / CGFloat(bumps))
            p.addQuadCurve(to: q, control: CGPoint(x: control.x, y: control.y + rng.r(8, 20)))
        }
        p.closeSubpath()
        shape(p, rgb(0.97, 0.98, 1))
        inside(p) { // blue shading along the underside
            stroke(p, rgb(0.72, 0.8, 0.94), 7)
        }
        stroke(p, ink, 3)
    }

    /// Fluffy pine with snow on every tier.
    func pine(_ x: CGFloat, base: CGFloat, height: CGFloat, color: (Double, Double, Double), _ rng: inout RNG) {
        shape(polygon([CGPoint(x: x - height * 0.035, y: base), CGPoint(x: x - height * 0.035, y: base - height * 0.14),
                       CGPoint(x: x + height * 0.035, y: base - height * 0.14), CGPoint(x: x + height * 0.035, y: base)]),
              rgb(0.42, 0.26, 0.18))
        let tiers = 4
        for i in 0..<tiers {
            let t = CGFloat(i) / CGFloat(tiers)
            let bottom = base - height * 0.1 - height * 0.24 * CGFloat(i)
            let half = height * (0.36 - 0.075 * CGFloat(i))
            let apex = CGPoint(x: x, y: bottom - height * (0.42 - t * 0.12))
            let left = CGPoint(x: x - half, y: bottom), right = CGPoint(x: x + half, y: bottom)
            let p = CGMutablePath()
            p.move(to: apex)
            p.addQuadCurve(to: left, control: CGPoint(x: x - half * 0.35, y: bottom - (bottom - apex.y) * 0.35))
            let scallops = 4
            for k in 1...scallops {
                let q = mix(left, right, CGFloat(k) / CGFloat(scallops))
                let c = mix(left, right, (CGFloat(k) - 0.5) / CGFloat(scallops))
                p.addQuadCurve(to: q, control: CGPoint(x: c.x, y: c.y + 12))
            }
            p.addQuadCurve(to: apex, control: CGPoint(x: x + half * 0.35, y: bottom - (bottom - apex.y) * 0.35))
            fill(p, rgb(color.0, color.1, color.2))
            inside(p) { // darker right half
                fill(CGPath(rect: CGRect(x: x + half * 0.1, y: apex.y, width: half, height: bottom - apex.y + 20), transform: nil),
                     rgb(0, 0.05, 0.05, 0.18))
            }
            stroke(p)
            snowCap(left: left, apex: apex, right: right, depth: 0.45, &rng)
        }
    }
}

// MARK: - Christmas: a snowy fairy-tale town

struct House {
    var x: CGFloat, base: CGFloat, width: CGFloat, height: CGFloat
    var bend: CGFloat, roof: CGFloat, wall: (Double, Double, Double), roofColor: (Double, Double, Double)
    var front: Bool
}

extension Canvas {
    func house(_ h: House, _ rng: inout RNG, lit: (Double, Double, Double) = (1, 0.8, 0.38)) {
        let bl = CGPoint(x: h.x - h.width / 2, y: h.base), br = CGPoint(x: h.x + h.width / 2, y: h.base)
        let tl = CGPoint(x: h.x - h.width / 2 + h.bend, y: h.base - h.height)
        let tr = CGPoint(x: h.x + h.width / 2 + h.bend, y: h.base - h.height)
        let bow = h.width * 0.06
        let body = CGMutablePath()
        body.move(to: bl)
        body.addLine(to: br)
        body.addQuadCurve(to: tr, control: CGPoint(x: (br.x + tr.x) / 2 + bow, y: (br.y + tr.y) / 2))
        body.addLine(to: tl)
        body.addQuadCurve(to: bl, control: CGPoint(x: (bl.x + tl.x) / 2 - bow, y: (bl.y + tl.y) / 2))
        body.closeSubpath()
        let wall = rgb(h.wall.0, h.wall.1, h.wall.2)
        fill(body, wall)
        inside(body) {
            gradient(nil, [(0, rgb(1, 1, 1, 0.16)), (1, rgb(0, 0, 0.1, 0.12))], from: CGPoint(x: 0, y: tl.y), to: CGPoint(x: 0, y: h.base))
            fill(CGPath(rect: CGRect(x: h.x + h.width * 0.22 + h.bend * 0.5, y: tl.y - 10, width: h.width, height: h.height + 20),
                        transform: nil), rgb(0.05, 0, 0.15, 0.13))
        }
        stroke(body)

        // Windows follow the bend of the walls.
        func shifted(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x + h.bend * (h.base - y) / h.height, y: y) }
        let rows = max(1, Int((h.height - (h.front ? 70 : 40)) / 62))
        let columns = h.width > 120 ? 2 : 1
        for row in 0..<rows {
            for column in 0..<columns {
                let cx = h.x + (columns == 1 ? 0 : (column == 0 ? -h.width * 0.22 : h.width * 0.22))
                let cy = h.base - h.height + 38 + CGFloat(row) * 62
                let c = shifted(cx, cy)
                let size = CGSize(width: min(26, h.width * 0.24), height: 32)
                let rect = CGRect(x: c.x - size.width / 2, y: c.y - size.height / 2, width: size.width, height: size.height)
                let window = CGPath(roundedRect: rect, cornerWidth: size.width / 2, cornerHeight: size.width / 2, transform: nil)
                if rng.chance(0.85) {
                    glow(c, 46, lit, 0.45)
                    fill(window, rgb(lit.0, lit.1, lit.2))
                    inside(window) { glow(CGPoint(x: c.x, y: c.y + 8), 22, (1, 0.97, 0.75), 0.9) }
                } else {
                    fill(window, rgb(0.2, 0.22, 0.42))
                }
                stroke(window, ink, 3)
                let bars = CGMutablePath()
                bars.move(to: CGPoint(x: rect.midX, y: rect.minY + 3)); bars.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
                bars.move(to: CGPoint(x: rect.minX, y: rect.midY + 3)); bars.addLine(to: CGPoint(x: rect.maxX, y: rect.midY + 3))
                stroke(bars, ink, 2.2)
                shape(CGPath(roundedRect: CGRect(x: rect.minX - 4, y: rect.maxY - 2, width: rect.width + 8, height: 6),
                             cornerWidth: 3, cornerHeight: 3, transform: nil), rgb(0.97, 0.98, 1), outline: 2)
            }
        }

        if h.front { // arched door with a wreath
            let door = CGRect(x: h.x - 15, y: h.base - 50, width: 30, height: 50)
            let path = CGMutablePath()
            path.move(to: CGPoint(x: door.minX, y: door.maxY))
            path.addLine(to: CGPoint(x: door.minX, y: door.minY + 15))
            path.addArc(center: CGPoint(x: door.midX, y: door.minY + 15), radius: 15, startAngle: .pi, endAngle: 0, clockwise: false)
            path.addLine(to: CGPoint(x: door.maxX, y: door.maxY))
            shape(path, rgb(0.45, 0.25, 0.17))
            fill(ellipse(CGPoint(x: door.maxX - 7, y: door.midY + 6), 2, 2), rgb(1, 0.8, 0.3))
            let wreath = ellipse(CGPoint(x: door.midX, y: door.minY + 18), 9, 9)
            stroke(wreath, ink, 8); stroke(wreath, rgb(0.15, 0.5, 0.28), 5)
            fill(ellipse(CGPoint(x: door.midX, y: door.minY + 27), 3.5, 2.5), rgb(0.9, 0.15, 0.2))
        }

        // Tall whimsical roof with a curled tip.
        let overhang: CGFloat = 14
        let left = CGPoint(x: tl.x - overhang, y: tl.y + 4), right = CGPoint(x: tr.x + overhang, y: tr.y + 4)
        let apex = CGPoint(x: (tl.x + tr.x) / 2 + h.bend * 0.8 + rng.r(-10, 10), y: tl.y - h.roof)
        let roof = CGMutablePath()
        roof.move(to: left)
        roof.addQuadCurve(to: apex, control: CGPoint(x: (left.x + apex.x) / 2 + 8, y: (left.y + apex.y) / 2 + 14))
        roof.addQuadCurve(to: right, control: CGPoint(x: (right.x + apex.x) / 2 - 8, y: (right.y + apex.y) / 2 + 14))
        roof.closeSubpath()

        if rng.chance(0.7) { // chimney with a curl of smoke, behind the roof
            let cx = mix(apex, right, 0.55).x - 6, top = mix(apex, right, 0.4).y - 8
            let chimney = CGRect(x: cx - 9, y: top, width: 18, height: mix(apex, right, 0.62).y - top)
            shape(CGPath(rect: chimney, transform: nil), rgb(0.62, 0.3, 0.24))
            shape(CGPath(roundedRect: CGRect(x: chimney.minX - 3, y: top - 6, width: 24, height: 9), cornerWidth: 4,
                         cornerHeight: 4, transform: nil), rgb(0.97, 0.98, 1), outline: 2.4)
            let smoke = CGMutablePath()
            smoke.move(to: CGPoint(x: cx, y: top - 10))
            smoke.addCurve(to: CGPoint(x: cx + 10, y: top - 60), control1: CGPoint(x: cx - 22, y: top - 26),
                           control2: CGPoint(x: cx + 30, y: top - 38))
            smoke.addCurve(to: CGPoint(x: cx - 4, y: top - 100), control1: CGPoint(x: cx - 10, y: top - 76),
                           control2: CGPoint(x: cx + 16, y: top - 92))
            stroke(smoke, rgb(0.85, 0.87, 0.97, 0.55), 7)
        }
        shape(roof, rgb(h.roofColor.0, h.roofColor.1, h.roofColor.2))
        snowCap(left: left, apex: apex, right: right, depth: rng.r(0.55, 0.75), &rng)
        // curl at the tip
        let curl = CGMutablePath()
        curl.move(to: CGPoint(x: apex.x, y: apex.y - 3))
        curl.addCurve(to: CGPoint(x: apex.x + 13, y: apex.y - 14), control1: CGPoint(x: apex.x - 2, y: apex.y - 16),
                      control2: CGPoint(x: apex.x + 14, y: apex.y - 24))
        stroke(curl, ink, 6); stroke(curl, rgb(0.97, 0.98, 1), 3)

        // snow heaped against the wall
        let drift = CGMutablePath()
        drift.move(to: CGPoint(x: bl.x - 12, y: h.base + 4))
        drift.addQuadCurve(to: CGPoint(x: h.x, y: h.base - 4), control: CGPoint(x: bl.x + 10, y: h.base - 18))
        drift.addQuadCurve(to: CGPoint(x: br.x + 12, y: h.base + 4), control: CGPoint(x: br.x - 10, y: h.base - 16))
        drift.closeSubpath()
        shape(drift, rgb(0.95, 0.97, 1), outline: 2.6)
    }

    func christmasTree(_ x: CGFloat, base: CGFloat, height: CGFloat, _ rng: inout RNG) {
        glow(CGPoint(x: x, y: base - height * 0.45), height * 0.75, (1, 0.75, 0.4), 0.22)
        pine(x, base: base, height: height, color: (0.16, 0.5, 0.3), &rng)
        // golden garland swoops
        for i in 0..<3 {
            let y = base - height * (0.3 + 0.2 * CGFloat(i)), half = height * (0.27 - 0.06 * CGFloat(i))
            let points = swag(CGPoint(x: x - half, y: y - 12), CGPoint(x: x + half, y: y - 22), sag: 26)
            let path = CGMutablePath(); path.addLines(between: points)
            stroke(path, ink, 6); stroke(path, rgb(1, 0.82, 0.3), 3.4)
        }
        // baubles
        let colors: [(Double, Double, Double)] = [(0.95, 0.2, 0.25), (0.3, 0.55, 1), (1, 0.8, 0.25), (0.85, 0.35, 0.9), (1, 1, 1)]
        for i in 0..<22 {
            let t = rng.r(0.12, 0.85), y = base - height * t
            let half = height * 0.34 * (1 - t) * 0.95
            let p = CGPoint(x: x + rng.r(-1, 1) * half, y: y), c = colors[i % colors.count]
            glow(p, 18, c, 0.5)
            shape(ellipse(p, 6, 6), rgb(c.0, c.1, c.2), outline: 2)
            fill(ellipse(CGPoint(x: p.x - 2, y: p.y - 2), 1.8, 1.8), rgb(1, 1, 1, 0.85))
        }
        // star
        let top = CGPoint(x: x, y: base - height * 1.15 + 6) // the top tier's apex
        glow(top, 90, (1, 0.85, 0.4), 0.6)
        let star = polygon((0..<10).map { i -> CGPoint in
            let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 0 ? 26 : 11
            return CGPoint(x: top.x + cos(a) * r, y: top.y + sin(a) * r)
        })
        shape(star, rgb(1, 0.84, 0.3))
        // presents under the tree
        let gifts: [(CGFloat, CGFloat, (Double, Double, Double))] = [(-70, 34, (0.85, 0.2, 0.25)), (-30, 26, (0.2, 0.5, 0.85)),
                                                                     (40, 30, (0.95, 0.75, 0.25)), (78, 22, (0.4, 0.75, 0.45))]
        for (dx, s, c) in gifts {
            let box = CGRect(x: x + dx - s / 2, y: base - s + 4, width: s, height: s - 2)
            shape(CGPath(rect: box, transform: nil), rgb(c.0, c.1, c.2), outline: 2.6)
            fill(CGPath(rect: CGRect(x: box.midX - 3, y: box.minY, width: 6, height: box.height), transform: nil), rgb(1, 0.95, 0.8))
            stroke(CGPath(rect: box, transform: nil), ink, 2.6)
        }
    }

    func lampPost(_ x: CGFloat, base: CGFloat, height: CGFloat = 130, light: (Double, Double, Double) = (1, 0.8, 0.4), haze: Double = 0.5) {
        let top = base - height
        glow(CGPoint(x: x, y: top + 10), 110, light, haze)
        let post = CGMutablePath()
        post.move(to: CGPoint(x: x, y: base)); post.addLine(to: CGPoint(x: x, y: top + 26))
        stroke(post, ink, 9); stroke(post, rgb(0.2, 0.22, 0.32), 5)
        let lamp = polygon([CGPoint(x: x - 12, y: top), CGPoint(x: x + 12, y: top), CGPoint(x: x + 9, y: top + 26), CGPoint(x: x - 9, y: top + 26)])
        shape(lamp, rgb(light.0, light.1, light.2), outline: 3)
        glow(CGPoint(x: x, y: top + 13), 20, (1, 0.97, 0.8), 0.9)
        shape(polygon([CGPoint(x: x - 17, y: top + 1), CGPoint(x: x, y: top - 14), CGPoint(x: x + 17, y: top + 1)]), rgb(0.2, 0.22, 0.32), outline: 3)
        shape(ellipse(CGPoint(x: x, y: top - 15), 4, 4), rgb(0.2, 0.22, 0.32), outline: 2)
    }
}

func christmas(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 2025)
    let full = CGRect(x: 0, y: 0, width: 1600, height: 1000)

    // twilight sky
    c.gradient(nil, [(0, rgb(0.05, 0.07, 0.2)), (0.38, rgb(0.15, 0.17, 0.42)), (0.62, rgb(0.38, 0.33, 0.62)),
                     (0.78, rgb(0.78, 0.58, 0.7))], from: .zero, to: CGPoint(x: 0, y: 1000))
    c.stars(&rng, count: 260, maxY: 520)
    // moon
    let moon = CGPoint(x: 1270, y: 200)
    c.glow(moon, 300, (0.85, 0.85, 1), 0.28)
    c.shape(ellipse(moon, 68, 68), rgb(0.99, 0.96, 0.86), outline: 3)
    for (dx, dy, r) in [(-20.0, -14.0, 13.0), (18, 16, 9), (24, -22, 6), (-8, 28, 7)] {
        c.fill(ellipse(CGPoint(x: moon.x + dx, y: moon.y + dy), r, r), rgb(0.92, 0.88, 0.78))
    }

    // far snowy hills with a sleepy village
    let far = CGMutablePath()
    far.move(to: CGPoint(x: 0, y: 610))
    far.addCurve(to: CGPoint(x: 560, y: 590), control1: CGPoint(x: 180, y: 540), control2: CGPoint(x: 380, y: 560))
    far.addCurve(to: CGPoint(x: 1100, y: 600), control1: CGPoint(x: 760, y: 620), control2: CGPoint(x: 900, y: 540))
    far.addCurve(to: CGPoint(x: 1600, y: 580), control1: CGPoint(x: 1300, y: 650), control2: CGPoint(x: 1450, y: 540))
    far.addLine(to: CGPoint(x: 1600, y: 1000)); far.addLine(to: CGPoint(x: 0, y: 1000)); far.closeSubpath()
    c.fill(far, rgb(0.62, 0.62, 0.86))
    c.stroke(far, rgb(0.42, 0.42, 0.68), 2.4)
    for i in 0..<34 { // tiny far houses with lit windows
        let x = rng.r(30, 1570), y = 600 + rng.r(-6, 22) + CGFloat(i % 3) * 6
        let w = rng.r(10, 18), h = rng.r(10, 20)
        c.fill(CGPath(rect: CGRect(x: x, y: y - h, width: w, height: h), transform: nil), rgb(0.4, 0.4, 0.66))
        c.fill(polygon([CGPoint(x: x - 2, y: y - h), CGPoint(x: x + w / 2, y: y - h - 9), CGPoint(x: x + w + 2, y: y - h)]),
               rgb(0.9, 0.92, 1))
        if rng.chance(0.75) { c.glow(CGPoint(x: x + w / 2, y: y - h / 2), 9, (1, 0.8, 0.4), 0.8) }
    }

    let mid = CGMutablePath()
    mid.move(to: CGPoint(x: 0, y: 700))
    mid.addCurve(to: CGPoint(x: 800, y: 690), control1: CGPoint(x: 250, y: 640), control2: CGPoint(x: 560, y: 720))
    mid.addCurve(to: CGPoint(x: 1600, y: 680), control1: CGPoint(x: 1040, y: 660), control2: CGPoint(x: 1340, y: 720))
    mid.addLine(to: CGPoint(x: 1600, y: 1000)); mid.addLine(to: CGPoint(x: 0, y: 1000)); mid.closeSubpath()
    c.fill(mid, rgb(0.82, 0.85, 0.97))
    c.stroke(mid, rgb(0.55, 0.58, 0.8), 2.6)

    // back row of the town
    let wallColors: [(Double, Double, Double)] = [(0.86, 0.36, 0.36), (0.3, 0.62, 0.64), (0.92, 0.72, 0.34), (0.9, 0.56, 0.66),
                                                  (0.56, 0.8, 0.64), (0.6, 0.48, 0.78), (0.94, 0.58, 0.32)]
    let roofColors: [(Double, Double, Double)] = [(0.28, 0.3, 0.55), (0.55, 0.18, 0.24), (0.18, 0.42, 0.36), (0.42, 0.24, 0.5)]
    func row(_ xs: [CGFloat], base: CGFloat, scale: CGFloat, front: Bool) {
        for x in xs {
            let wall = wallColors[Int(rng.r(0, Double(wallColors.count) - 0.01))]
            let roof = roofColors[Int(rng.r(0, Double(roofColors.count) - 0.01))]
            let dim = front ? 1.0 : 0.82
            c.house(House(x: x, base: base + rng.r(-8, 8), width: rng.r(90, 150) * scale, height: rng.r(150, 260) * scale,
                          bend: rng.r(-22, 22) * scale, roof: rng.r(70, 130) * scale,
                          wall: (wall.0 * dim, wall.1 * dim, wall.2 * dim + (1 - dim) * 0.3), roofColor: roof, front: front), &rng)
        }
    }
    row([90, 250, 400, 540, 1060, 1200, 1350, 1510], base: 760, scale: 0.78, front: false)

    // string lights across the square, from the rooftops to the tree
    let treeTop = CGPoint(x: 800, y: 380)
    for (a, sag) in [(CGPoint(x: 470, y: 560), 50.0), (CGPoint(x: 1130, y: 555), 50), (CGPoint(x: 300, y: 600), 90), (CGPoint(x: 1300, y: 600), 90)] {
        c.lights(from: a, to: CGPoint(x: treeTop.x + (a.x < 800 ? -6 : 6), y: treeTop.y + 40), sag: CGFloat(sag), &rng)
    }

    c.christmasTree(800, base: 845, height: 470, &rng)

    // front row
    row([130, 330, 520], base: 860, scale: 1.0, front: true)
    row([1080, 1270, 1470], base: 860, scale: 1.0, front: true)
    c.lights(from: CGPoint(x: 170, y: 640), to: CGPoint(x: 520, y: 650), sag: 40, &rng)
    c.lights(from: CGPoint(x: 1080, y: 650), to: CGPoint(x: 1430, y: 640), sag: 40, &rng)

    // snowy square in front
    let ground = CGMutablePath()
    ground.move(to: CGPoint(x: 0, y: 880))
    ground.addCurve(to: CGPoint(x: 800, y: 858), control1: CGPoint(x: 260, y: 850), control2: CGPoint(x: 560, y: 870))
    ground.addCurve(to: CGPoint(x: 1600, y: 880), control1: CGPoint(x: 1040, y: 846), control2: CGPoint(x: 1340, y: 870))
    ground.addLine(to: CGPoint(x: 1600, y: 1000)); ground.addLine(to: CGPoint(x: 0, y: 1000)); ground.closeSubpath()
    c.gradient(ground, [(0, rgb(0.97, 0.98, 1)), (1, rgb(0.78, 0.84, 0.96))], from: CGPoint(x: 0, y: 860), to: CGPoint(x: 0, y: 1000))
    c.inside(ground) {
        for _ in 0..<10 { c.fill(ellipse(CGPoint(x: rng.r(0, 1600), y: rng.r(900, 990)), rng.r(80, 200), rng.r(10, 22)), rgb(0.7, 0.78, 0.94, 0.35)) }
        c.glow(CGPoint(x: 800, y: 880), 260, (1, 0.8, 0.45), 0.25)
    }
    c.stroke(ground, rgb(0.55, 0.62, 0.84), 3)

    for x in [640, 960, 250, 1350] as [CGFloat] { c.lampPost(x, base: 900 + (x == 250 || x == 1350 ? 20 : 0)) }
    c.pine(40, base: 1060, height: 560, color: (0.1, 0.36, 0.26), &rng)
    c.pine(1575, base: 1050, height: 520, color: (0.1, 0.36, 0.26), &rng)

    // a few big soft flakes
    for _ in 0..<110 {
        let p = CGPoint(x: rng.r(0, 1600), y: rng.r(30, 980)), r = rng.r(1.5, 4)
        c.fill(ellipse(p, r, r), rgb(1, 1, 1, Double(rng.r(0.5, 0.9))))
    }
    _ = full
    c.save("christmas.jpg", to: folder)
}

// MARK: - Rain: a harbour town on a rainy evening

extension Canvas {
    func cloud(_ x: CGFloat, _ y: CGFloat, width: CGFloat, color: (Double, Double, Double), _ rng: inout RNG) {
        let p = CGMutablePath()
        let puffs = Int(width / 60) + 2
        var cx = x
        for _ in 0..<puffs {
            let r = rng.r(32, 58) * width / 300
            p.addEllipse(in: CGRect(x: cx - r, y: y - r * rng.r(0.9, 1.4), width: 2 * r, height: 2 * r))
            cx += width / CGFloat(puffs)
        }
        p.addRoundedRect(in: CGRect(x: x - 20, y: y - 20, width: width + 20, height: 40), cornerWidth: 20, cornerHeight: 20)
        fill(p, rgb(color.0, color.1, color.2))
        inside(p) { gradient(nil, [(0, rgb(1, 1, 1, 0.14)), (1, rgb(0, 0, 0.1, 0.12))], from: CGPoint(x: 0, y: y - 70), to: CGPoint(x: 0, y: y + 20)) }
    }

    func harbourHouse(_ x: CGFloat, base: CGFloat, width: CGFloat, height: CGFloat, wall: (Double, Double, Double),
                      _ rng: inout RNG, reflections: inout [(CGPoint, (Double, Double, Double))]) {
        let body = CGPath(rect: CGRect(x: x - width / 2, y: base - height, width: width, height: height), transform: nil)
        fill(body, rgb(wall.0, wall.1, wall.2))
        inside(body) {
            fill(CGPath(rect: CGRect(x: x + width * 0.2, y: base - height, width: width, height: height), transform: nil), rgb(0, 0, 0.12, 0.14))
            gradient(nil, [(0, rgb(1, 1, 1, 0.1)), (1, rgb(0, 0.02, 0.1, 0.2))], from: CGPoint(x: 0, y: base - height), to: CGPoint(x: 0, y: base))
        }
        stroke(body)
        // stepped / pointed gable roof, wet and shiny
        let apex = CGPoint(x: x, y: base - height - width * 0.55)
        let roof = polygon([CGPoint(x: x - width / 2 - 8, y: base - height + 3), apex, CGPoint(x: x + width / 2 + 8, y: base - height + 3)])
        shape(roof, rgb(0.2, 0.24, 0.32))
        let shine = CGMutablePath()
        shine.move(to: mix(apex, CGPoint(x: x - width / 2, y: base - height), 0.2))
        shine.addLine(to: mix(apex, CGPoint(x: x - width / 2, y: base - height), 0.75))
        stroke(shine, rgb(0.7, 0.8, 0.95, 0.5), 2.4)
        // attic window
        let attic = ellipse(CGPoint(x: x, y: base - height - width * 0.2), width * 0.08, width * 0.08)
        shape(attic, rgb(1, 0.78, 0.4), outline: 2.4)

        let rows = max(1, Int((height - 30) / 48)), columns = width > 90 ? 3 : 2
        for row in 0..<rows {
            for col in 0..<columns {
                let cx = x - width / 2 + width * (CGFloat(col) + 0.5) / CGFloat(columns)
                let cy = base - height + 28 + CGFloat(row) * 48
                let rect = CGRect(x: cx - 8, y: cy - 12, width: 16, height: 24)
                let win = CGPath(rect: rect, transform: nil)
                if rng.chance(0.6) {
                    let warm: (Double, Double, Double) = rng.chance(0.3) ? (1, 0.68, 0.35) : (1, 0.83, 0.48)
                    glow(CGPoint(x: cx, y: cy), 34, warm, 0.45)
                    fill(win, rgb(warm.0, warm.1, warm.2))
                    reflections.append((CGPoint(x: cx, y: cy), warm))
                } else {
                    fill(win, rgb(0.17, 0.21, 0.3))
                }
                stroke(win, ink, 2.6)
                let bar = CGMutablePath(); bar.move(to: CGPoint(x: cx, y: rect.minY)); bar.addLine(to: CGPoint(x: cx, y: rect.maxY))
                stroke(bar, ink, 1.8)
            }
        }
    }

    func boat(_ x: CGFloat, _ y: CGFloat, _ color: (Double, Double, Double)) {
        let hull = CGMutablePath()
        hull.move(to: CGPoint(x: x - 50, y: y - 12))
        hull.addLine(to: CGPoint(x: x + 54, y: y - 14))
        hull.addQuadCurve(to: CGPoint(x: x + 30, y: y + 8), control: CGPoint(x: x + 48, y: y + 6))
        hull.addLine(to: CGPoint(x: x - 36, y: y + 8))
        hull.closeSubpath()
        let mast = CGMutablePath(); mast.move(to: CGPoint(x: x - 2, y: y - 12)); mast.addLine(to: CGPoint(x: x - 2, y: y - 110))
        stroke(mast, ink, 4)
        shape(polygon([CGPoint(x: x + 2, y: y - 104), CGPoint(x: x + 2, y: y - 22), CGPoint(x: x + 44, y: y - 24)]), rgb(0.92, 0.9, 0.82), outline: 2.6)
        shape(hull, rgb(color.0, color.1, color.2))
        let stripe = CGMutablePath(); stripe.move(to: CGPoint(x: x - 46, y: y - 5)); stripe.addLine(to: CGPoint(x: x + 50, y: y - 7))
        stroke(stripe, rgb(0.96, 0.94, 0.86), 3)
        glow(CGPoint(x: x - 2, y: y - 112), 16, (1, 0.85, 0.5), 0.8)
    }

    /// Wobbly warm streak of light on wet ground or water.
    func reflection(_ x: CGFloat, top: CGFloat, length: CGFloat, color: (Double, Double, Double), alpha: Double, _ rng: inout RNG) {
        var y = top
        while y < top + length {
            let fade = 1 - (y - top) / length, w = rng.r(4, 12) * fade + 2
            let dash = CGPath(roundedRect: CGRect(x: x - w / 2 + rng.r(-3, 3), y: y, width: w, height: rng.r(2, 4)),
                              cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
            fill(dash, rgb(color.0, color.1, color.2, alpha * Double(fade)))
            y += rng.r(5, 9)
        }
    }
}

func rain(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 7)

    // evening sky with the last warm light at the horizon
    c.gradient(nil, [(0, rgb(0.13, 0.18, 0.27)), (0.35, rgb(0.24, 0.32, 0.43)), (0.55, rgb(0.48, 0.5, 0.58)),
                     (0.63, rgb(0.86, 0.62, 0.48))], from: .zero, to: CGPoint(x: 0, y: 1000))
    for (y, color, n) in [(150.0, (0.2, 0.26, 0.36), 6), (260, (0.27, 0.34, 0.45), 6), (370, (0.38, 0.43, 0.53), 5)] {
        for i in 0..<n {
            c.cloud(CGFloat(i) * 1700 / CGFloat(n) - 120 + rng.r(-40, 40), CGFloat(y) + rng.r(-25, 25), width: rng.r(260, 420),
                    color: color, &rng)
        }
    }

    // sea
    let horizon: CGFloat = 610
    let sea = CGPath(rect: CGRect(x: 0, y: horizon, width: 1600, height: 220), transform: nil)
    c.gradient(sea, [(0, rgb(0.42, 0.45, 0.52)), (0.15, rgb(0.22, 0.32, 0.4)), (1, rgb(0.1, 0.17, 0.24))],
               from: CGPoint(x: 0, y: horizon), to: CGPoint(x: 0, y: 830))
    c.inside(sea) { c.glow(CGPoint(x: 800, y: horizon), 500, (0.95, 0.65, 0.45), 0.25) }

    // headland with a lighthouse sweeping its beam across the rain
    let cliff = CGMutablePath()
    cliff.move(to: CGPoint(x: 1180, y: horizon + 2))
    cliff.addCurve(to: CGPoint(x: 1380, y: 520), control1: CGPoint(x: 1250, y: 580), control2: CGPoint(x: 1300, y: 525))
    cliff.addCurve(to: CGPoint(x: 1600, y: 500), control1: CGPoint(x: 1450, y: 515), control2: CGPoint(x: 1530, y: 490))
    cliff.addLine(to: CGPoint(x: 1600, y: horizon + 2)); cliff.closeSubpath()
    c.shape(cliff, rgb(0.2, 0.25, 0.32))
    let lamp = CGPoint(x: 1420, y: 400)
    let beam = polygon([lamp, CGPoint(x: 700, y: 300), CGPoint(x: 720, y: 420)])
    c.gradient(beam, [(0, rgb(1, 0.92, 0.65, 0.42)), (1, rgb(1, 0.92, 0.65, 0))], from: lamp, to: CGPoint(x: 700, y: 360))
    let tower = polygon([CGPoint(x: lamp.x - 22, y: 522), CGPoint(x: lamp.x - 14, y: lamp.y + 16), CGPoint(x: lamp.x + 14, y: lamp.y + 16),
                         CGPoint(x: lamp.x + 22, y: 522)])
    c.fill(tower, rgb(0.95, 0.94, 0.9))
    c.inside(tower) {
        for k in 0..<3 { c.fill(CGPath(rect: CGRect(x: lamp.x - 30, y: lamp.y + 36 + CGFloat(k) * 34, width: 60, height: 16), transform: nil), rgb(0.82, 0.25, 0.25)) }
    }
    c.stroke(tower)
    c.glow(lamp, 90, (1, 0.9, 0.6), 0.8)
    c.shape(CGPath(rect: CGRect(x: lamp.x - 13, y: lamp.y - 6, width: 26, height: 22), transform: nil), rgb(1, 0.9, 0.55), outline: 2.6)
    c.shape(polygon([CGPoint(x: lamp.x - 18, y: lamp.y - 6), CGPoint(x: lamp.x, y: lamp.y - 26), CGPoint(x: lamp.x + 18, y: lamp.y - 6)]),
            rgb(0.55, 0.15, 0.18), outline: 2.6)

    // waterfront houses
    var lights: [(CGPoint, (Double, Double, Double))] = []
    let walls: [(Double, Double, Double)] = [(0.88, 0.68, 0.32), (0.32, 0.58, 0.6), (0.72, 0.3, 0.26), (0.9, 0.86, 0.74),
                                             (0.52, 0.66, 0.5), (0.85, 0.5, 0.42), (0.42, 0.5, 0.7)]
    var x: CGFloat = 40
    var i = 0
    while x < 1120 {
        let w = rng.r(70, 110), h = rng.r(150, 240)
        c.harbourHouse(x + w / 2, base: 740, width: w, height: h, wall: walls[i % walls.count], &rng, reflections: &lights)
        x += w + rng.r(-6, 4); i += 1
    }

    // quay wall, then reflections and boats on the water
    let quay = CGPath(rect: CGRect(x: -10, y: 738, width: 1210, height: 26), transform: nil)
    c.shape(quay, rgb(0.36, 0.38, 0.44))
    c.inside(quay) {
        for k in 0..<30 { c.stroke(CGPath(rect: CGRect(x: CGFloat(k) * 42, y: 738, width: 42, height: 13), transform: nil), rgb(0.2, 0.22, 0.28), 1.4) }
    }
    c.stroke(quay)
    for (p, color) in lights { c.reflection(p.x, top: 770, length: 70, color: color, alpha: 0.55, &rng) }
    c.reflection(lamp.x, top: horizon + 4, length: 200, color: (1, 0.9, 0.6), alpha: 0.6, &rng)
    for _ in 0..<70 { // ripples on the water
        let p = CGPoint(x: rng.r(0, 1600), y: rng.r(Double(horizon) + 10, 830)), w = rng.r(12, 46)
        let line = CGMutablePath(); line.move(to: CGPoint(x: p.x - w / 2, y: p.y)); line.addLine(to: CGPoint(x: p.x + w / 2, y: p.y))
        c.stroke(line, rgb(0.75, 0.82, 0.92, 0.25), 1.6)
    }
    c.boat(1060, 800, (0.25, 0.45, 0.62))

    // promenade: wet cobbles reflecting the lamps
    let street = CGMutablePath()
    street.move(to: CGPoint(x: 0, y: 830))
    street.addLine(to: CGPoint(x: 1600, y: 830)); street.addLine(to: CGPoint(x: 1600, y: 1000)); street.addLine(to: CGPoint(x: 0, y: 1000))
    street.closeSubpath()
    c.gradient(street, [(0, rgb(0.24, 0.27, 0.34)), (1, rgb(0.13, 0.15, 0.2))], from: CGPoint(x: 0, y: 830), to: CGPoint(x: 0, y: 1000))
    c.inside(street) {
        for row in 0..<14 {
            for col in 0..<46 {
                let p = CGPoint(x: CGFloat(col) * 36 + (row % 2 == 0 ? 0 : 18), y: 840 + CGFloat(row) * 13)
                c.stroke(ellipse(p, 16, 5), rgb(0.08, 0.1, 0.14, 0.35), 1.2)
            }
        }
    }
    let rail = CGMutablePath()
    rail.move(to: CGPoint(x: 0, y: 812)); rail.addLine(to: CGPoint(x: 1600, y: 812))
    c.stroke(rail, ink, 6); c.stroke(rail, rgb(0.3, 0.32, 0.4), 3)
    for k in 0..<33 {
        let post = CGMutablePath(); post.move(to: CGPoint(x: CGFloat(k) * 50, y: 812)); post.addLine(to: CGPoint(x: CGFloat(k) * 50, y: 834))
        c.stroke(post, ink, 4)
    }
    c.stroke(street, rgb(0.08, 0.1, 0.14), 3)
    for lx in [180, 560, 940] as [CGFloat] {
        c.lampPost(lx, base: 850, height: 150, light: (1, 0.82, 0.48), haze: 0.6)
        c.reflection(lx, top: 856, length: 120, color: (1, 0.82, 0.48), alpha: 0.7, &rng)
    }
    // puddles
    for (px, py, rx) in [(420.0, 930.0, 90.0), (780, 965, 120), (1150, 925, 70)] {
        let puddle = ellipse(CGPoint(x: px, y: py), rx, rx * 0.16)
        c.fill(puddle, rgb(0.42, 0.5, 0.62, 0.55))
        c.inside(puddle) { c.glow(CGPoint(x: px, y: py), CGFloat(rx), (1, 0.85, 0.55), 0.4) }
        for r in [0.35, 0.6] { c.stroke(ellipse(CGPoint(x: px + rx * 0.2, y: py), CGFloat(rx * r), CGFloat(rx * r * 0.16)), rgb(0.85, 0.9, 1, 0.5), 1.2) }
    }

    // corner café with a striped awning
    let cafe = CGRect(x: 1250, y: 560, width: 380, height: 290)
    c.shape(CGPath(rect: cafe, transform: nil), rgb(0.36, 0.24, 0.3))
    let window = CGRect(x: 1290, y: 680, width: 250, height: 140)
    c.glow(CGPoint(x: window.midX, y: window.midY), 260, (1, 0.72, 0.4), 0.5)
    c.fill(CGPath(rect: window, transform: nil), rgb(1, 0.78, 0.45))
    c.inside(CGPath(rect: window, transform: nil)) {
        c.glow(CGPoint(x: window.midX, y: window.maxY), 140, (1, 0.95, 0.75), 0.8)
        for k in 0..<3 { // hanging lamps and a few cups on the counter inside
            let lx = window.minX + 50 + CGFloat(k) * 75
            let cord = CGMutablePath(); cord.move(to: CGPoint(x: lx, y: window.minY)); cord.addLine(to: CGPoint(x: lx, y: window.minY + 34))
            c.stroke(cord, ink, 2)
            c.shape(polygon([CGPoint(x: lx - 14, y: window.minY + 48), CGPoint(x: lx, y: window.minY + 32), CGPoint(x: lx + 14, y: window.minY + 48)]),
                    rgb(0.3, 0.45, 0.4), outline: 2)
            c.glow(CGPoint(x: lx, y: window.minY + 50), 30, (1, 0.95, 0.7), 0.9)
        }
        c.fill(CGPath(rect: CGRect(x: window.minX, y: window.maxY - 26, width: window.width, height: 26), transform: nil), rgb(0.5, 0.3, 0.22))
        for k in 0..<4 { c.shape(CGPath(roundedRect: CGRect(x: window.minX + 30 + CGFloat(k) * 55, y: window.maxY - 44, width: 18, height: 18),
                                        cornerWidth: 4, cornerHeight: 4, transform: nil), rgb(0.97, 0.95, 0.9), outline: 2) }
    }
    c.stroke(CGPath(rect: window, transform: nil), ink, 4)
    let mullion = CGMutablePath(); mullion.move(to: CGPoint(x: window.midX, y: window.minY)); mullion.addLine(to: CGPoint(x: window.midX, y: window.maxY))
    c.stroke(mullion, ink, 4)
    let awning = polygon([CGPoint(x: 1260, y: 620), CGPoint(x: 1600, y: 620), CGPoint(x: 1600, y: 670), CGPoint(x: 1235, y: 670)])
    c.fill(awning, rgb(0.93, 0.9, 0.82))
    c.inside(awning) {
        for k in 0..<12 where k % 2 == 0 { c.fill(polygon([CGPoint(x: 1260 + CGFloat(k) * 30, y: 620), CGPoint(x: 1290 + CGFloat(k) * 30, y: 620),
                                                          CGPoint(x: 1268 + CGFloat(k) * 30, y: 670), CGPoint(x: 1238 + CGFloat(k) * 30, y: 670)]),
                                                 rgb(0.78, 0.22, 0.24)) }
    }
    c.stroke(awning)
    for k in 0..<12 { // scalloped edge with drips
        let sx = 1237 + CGFloat(k) * 30
        c.shape(CGPath(ellipseIn: CGRect(x: sx, y: 660, width: 30, height: 20), transform: nil), k % 2 == 0 ? rgb(0.78, 0.22, 0.24) : rgb(0.93, 0.9, 0.82), outline: 2.6)
        if k % 3 == 1 { c.fill(ellipse(CGPoint(x: sx + 15, y: 696 + rng.r(0, 20)), 2.4, 3.6), rgb(0.8, 0.88, 1, 0.9)) }
    }
    // sign with a steaming cup
    let sign = CGPoint(x: 1300, y: 590)
    c.shape(ellipse(sign, 34, 22), rgb(0.95, 0.88, 0.7))
    c.shape(CGPath(roundedRect: CGRect(x: sign.x - 12, y: sign.y - 6, width: 20, height: 16), cornerWidth: 4, cornerHeight: 4, transform: nil),
            rgb(0.78, 0.22, 0.24), outline: 2)
    c.stroke(ellipse(CGPoint(x: sign.x + 10, y: sign.y + 2), 5, 5), ink, 2.2)
    // the fine drizzle (the app adds the real rain on top)
    let drizzle = CGMutablePath()
    for _ in 0..<520 {
        let p = CGPoint(x: rng.r(-50, 1650), y: rng.r(0, 1000)), l = rng.r(10, 26)
        drizzle.move(to: p); drizzle.addLine(to: CGPoint(x: p.x - l * 0.22, y: p.y + l))
    }
    c.stroke(drizzle, rgb(0.82, 0.88, 1, 0.22), 1.2)
    // mist over the water
    c.gradient(CGPath(rect: CGRect(x: 0, y: horizon - 60, width: 1600, height: 120), transform: nil),
               [(0, rgb(0.8, 0.82, 0.88, 0)), (0.5, rgb(0.8, 0.82, 0.88, 0.22)), (1, rgb(0.8, 0.82, 0.88, 0))],
               from: CGPoint(x: 0, y: horizon - 60), to: CGPoint(x: 0, y: horizon + 60))
    c.save("rain.jpg", to: folder)
}

// MARK: - Holiday scenes: shared pieces

extension Canvas {
    /// A rolling hill from x 0 to 1600 through `points` (y down), filled to the bottom with a soft top light.
    func hill(_ points: [CGPoint], _ color: (Double, Double, Double), outline: (Double, Double, Double)? = nil, light: Double = 0.12) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: -20, y: points.first?.y ?? 700))
        var prev = CGPoint(x: -20, y: points.first?.y ?? 700)
        for q in points {
            p.addQuadCurve(to: CGPoint(x: (prev.x + q.x) / 2, y: (prev.y + q.y) / 2), control: prev)
            prev = q
        }
        p.addLine(to: CGPoint(x: 1620, y: prev.y))
        p.addLine(to: CGPoint(x: 1620, y: 1010)); p.addLine(to: CGPoint(x: -20, y: 1010)); p.closeSubpath()
        fill(p, rgb(color.0, color.1, color.2))
        let top = points.map(\.y).min() ?? 600
        inside(p) { gradient(nil, [(0, rgb(1, 1, 0.9, light)), (1, rgb(0, 0, 0.1, 0.12))], from: CGPoint(x: 0, y: top), to: CGPoint(x: 0, y: top + 260)) }
        if let o = outline { stroke(p, rgb(o.0, o.1, o.2), 2.6) }
        return p
    }

    /// A round leafy tree: trunk and a cluster of blobs, lit from the left.
    func roundTree(_ x: CGFloat, base: CGFloat, height: CGFloat, _ leaves: (Double, Double, Double), _ rng: inout RNG, blossom: (Double, Double, Double)? = nil) {
        let trunk = polygon([CGPoint(x: x - height * 0.05, y: base), CGPoint(x: x - height * 0.03, y: base - height * 0.45),
                             CGPoint(x: x + height * 0.03, y: base - height * 0.45), CGPoint(x: x + height * 0.05, y: base)])
        shape(trunk, rgb(0.42, 0.27, 0.18))
        let crown = CGMutablePath()
        let cy = base - height * 0.62, r = height * 0.26
        for (dx, dy, k) in [(-0.9, 0.25, 0.8), (0.9, 0.25, 0.8), (0, -0.55, 0.9), (-0.55, -0.2, 0.85), (0.55, -0.2, 0.85), (0, 0.15, 1.0)] {
            crown.addEllipse(in: CGRect(x: x + CGFloat(dx) * r - r * CGFloat(k), y: cy + CGFloat(dy) * r - r * CGFloat(k), width: 2 * r * CGFloat(k), height: 2 * r * CGFloat(k)))
        }
        stroke(crown, ink, 6) // one outline round the whole crown
        fill(crown, rgb(leaves.0, leaves.1, leaves.2))
        inside(crown) {
            fill(CGPath(rect: CGRect(x: x + r * 0.2, y: cy - r * 2, width: r * 3, height: r * 4), transform: nil), rgb(0, 0.02, 0.05, 0.16))
            glow(CGPoint(x: x - r * 0.6, y: cy - r * 0.6), r * 1.2, (1, 1, 0.85), 0.18)
        }
        if let b = blossom {
            for _ in 0..<26 {
                let a = rng.r(0, 6.28), d = rng.r(0, Double(r) * 1.3)
                let p = CGPoint(x: x + cos(a) * d, y: cy + sin(a) * d * 0.8)
                fill(ellipse(p, 4, 4), rgb(b.0, b.1, b.2)); fill(ellipse(CGPoint(x: p.x - 1, y: p.y - 1), 1.4, 1.4), rgb(1, 1, 1, 0.8))
            }
        }
    }

    func sun(_ c: CGPoint, _ r: CGFloat, rays: Bool = true) {
        glow(c, r * 6, (1, 0.92, 0.6), 0.5)
        if rays {
            for i in 0..<14 {
                let a = CGFloat(i) / 14 * .pi * 2
                let p = CGMutablePath(); p.move(to: CGPoint(x: c.x + cos(a) * r * 1.35, y: c.y + sin(a) * r * 1.35))
                p.addLine(to: CGPoint(x: c.x + cos(a) * r * 1.85, y: c.y + sin(a) * r * 1.85))
                stroke(p, rgb(1, 0.85, 0.4, 0.8), 5)
            }
        }
        shape(ellipse(c, r, r), rgb(1, 0.86, 0.38))
        fill(ellipse(CGPoint(x: c.x - r * 0.3, y: c.y - r * 0.3), r * 0.35, r * 0.35), rgb(1, 1, 0.9, 0.5))
    }

    func moon(_ c: CGPoint, _ r: CGFloat, color: (Double, Double, Double) = (0.99, 0.96, 0.86), glowColor: (Double, Double, Double) = (0.85, 0.85, 1)) {
        glow(c, r * 4.4, glowColor, 0.3)
        shape(ellipse(c, r, r), rgb(color.0, color.1, color.2), outline: 3)
        for (dx, dy, k) in [(-0.3, -0.2, 0.19), (0.26, 0.24, 0.13), (0.35, -0.32, 0.09), (-0.12, 0.4, 0.1)] {
            fill(ellipse(CGPoint(x: c.x + r * CGFloat(dx), y: c.y + r * CGFloat(dy)), r * CGFloat(k), r * CGFloat(k)), rgb(color.0 * 0.93, color.1 * 0.91, color.2 * 0.88))
        }
    }

    func whiteCloud(_ x: CGFloat, _ y: CGFloat, width: CGFloat, _ tint: (Double, Double, Double) = (1, 1, 1)) {
        let p = CGMutablePath()
        let r = width * 0.2
        for (dx, dy, k) in [(0.2, 0.0, 0.8), (0.42, -0.35, 1.05), (0.65, -0.15, 0.95), (0.85, 0.05, 0.7)] {
            p.addEllipse(in: CGRect(x: x + width * CGFloat(dx) - r * CGFloat(k), y: y + r * CGFloat(dy) - r * CGFloat(k), width: 2 * r * CGFloat(k), height: 2 * r * CGFloat(k)))
        }
        p.addRoundedRect(in: CGRect(x: x, y: y - r * 0.2, width: width, height: r * 0.9), cornerWidth: r * 0.45, cornerHeight: r * 0.45)
        stroke(p, rgb(0.55, 0.6, 0.78), 5) // one outline round the whole cloud: drawn under the fill
        fill(p, rgb(tint.0, tint.1, tint.2))
        inside(p) { gradient(nil, [(0, rgb(1, 1, 1, 0)), (1, rgb(0.5, 0.55, 0.75, 0.25))], from: CGPoint(x: 0, y: y - r), to: CGPoint(x: 0, y: y + r * 0.7)) }
    }

    func flower(_ c: CGPoint, _ color: (Double, Double, Double), size: CGFloat = 9, stem: CGFloat = 40) {
        let s = CGMutablePath(); s.move(to: CGPoint(x: c.x, y: c.y + stem)); s.addQuadCurve(to: c, control: CGPoint(x: c.x - 6, y: c.y + stem / 2))
        stroke(s, ink, 5); stroke(s, rgb(0.3, 0.62, 0.3), 2.6)
        let petals = CGMutablePath()
        for i in 0..<5 {
            let a = CGFloat(i) / 5 * .pi * 2
            petals.addEllipse(in: CGRect(x: c.x + cos(a) * size * 0.8 - size * 0.6, y: c.y + sin(a) * size * 0.8 - size * 0.6, width: size * 1.2, height: size * 1.2))
        }
        shape(petals, rgb(color.0, color.1, color.2), outline: 2.2)
        shape(ellipse(c, size * 0.45, size * 0.45), rgb(1, 0.82, 0.3), outline: 2)
    }

    func tulip(_ c: CGPoint, _ color: (Double, Double, Double), stem: CGFloat = 54) {
        let s = CGMutablePath(); s.move(to: CGPoint(x: c.x, y: c.y + stem)); s.addLine(to: c)
        stroke(s, ink, 5); stroke(s, rgb(0.3, 0.62, 0.3), 2.6)
        shape(polygon([CGPoint(x: c.x, y: c.y + stem * 0.7), CGPoint(x: c.x - 14, y: c.y + stem * 0.3), CGPoint(x: c.x - 2, y: c.y + stem * 0.45)]), rgb(0.35, 0.68, 0.35), outline: 2)
        let cup = CGMutablePath()
        cup.move(to: CGPoint(x: c.x - 11, y: c.y - 14)); cup.addLine(to: CGPoint(x: c.x - 4, y: c.y - 6)); cup.addLine(to: CGPoint(x: c.x, y: c.y - 16))
        cup.addLine(to: CGPoint(x: c.x + 4, y: c.y - 6)); cup.addLine(to: CGPoint(x: c.x + 11, y: c.y - 14))
        cup.addQuadCurve(to: CGPoint(x: c.x - 11, y: c.y - 14), control: CGPoint(x: c.x, y: c.y + 14))
        shape(cup, rgb(color.0, color.1, color.2), outline: 2.4)
    }

    func egg(_ c: CGPoint, _ r: CGFloat, _ color: (Double, Double, Double), _ stripe: (Double, Double, Double), tilt: CGFloat = 0) {
        ctx.saveGState(); ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: tilt)
        let shell = CGMutablePath()
        shell.move(to: CGPoint(x: 0, y: -r * 1.3))
        shell.addCurve(to: CGPoint(x: r, y: r * 0.2), control1: CGPoint(x: r * 0.6, y: -r * 1.3), control2: CGPoint(x: r, y: -r * 0.5))
        shell.addCurve(to: CGPoint(x: -r, y: r * 0.2), control1: CGPoint(x: r, y: r * 1.25), control2: CGPoint(x: -r, y: r * 1.25))
        shell.addCurve(to: CGPoint(x: 0, y: -r * 1.3), control1: CGPoint(x: -r, y: -r * 0.5), control2: CGPoint(x: -r * 0.6, y: -r * 1.3))
        fill(shell, rgb(color.0, color.1, color.2))
        inside(shell) {
            fill(CGPath(rect: CGRect(x: -r * 1.2, y: -r * 0.25, width: r * 2.4, height: r * 0.32), transform: nil), rgb(stripe.0, stripe.1, stripe.2))
            for k in -2...2 { fill(ellipse(CGPoint(x: CGFloat(k) * r * 0.42, y: r * 0.45), r * 0.12, r * 0.12), rgb(stripe.0, stripe.1, stripe.2)) }
            fill(CGPath(rect: CGRect(x: r * 0.2, y: -r * 1.4, width: r, height: r * 2.8), transform: nil), rgb(0, 0, 0.1, 0.12))
            fill(ellipse(CGPoint(x: -r * 0.4, y: -r * 0.7), r * 0.2, r * 0.32), rgb(1, 1, 1, 0.5))
        }
        stroke(shell, ink, 3)
        ctx.restoreGState()
    }

    func heartPath(_ c: CGPoint, _ s: CGFloat) -> CGPath {
        let p = CGMutablePath()
        p.move(to: CGPoint(x: c.x, y: c.y + s * 0.9))
        p.addCurve(to: CGPoint(x: c.x - s, y: c.y - s * 0.2), control1: CGPoint(x: c.x - s * 0.5, y: c.y + s * 0.5), control2: CGPoint(x: c.x - s, y: c.y + s * 0.2))
        p.addArc(center: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.25), radius: s * 0.5, startAngle: .pi, endAngle: 0, clockwise: false)
        p.addArc(center: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.25), radius: s * 0.5, startAngle: .pi, endAngle: 0, clockwise: false)
        p.addCurve(to: CGPoint(x: c.x, y: c.y + s * 0.9), control1: CGPoint(x: c.x + s, y: c.y + s * 0.2), control2: CGPoint(x: c.x + s * 0.5, y: c.y + s * 0.5))
        p.closeSubpath()
        return p
    }

    func heart(_ c: CGPoint, _ s: CGFloat, _ color: (Double, Double, Double), glowAlpha: Double = 0.5) {
        glow(c, s * 3, color, glowAlpha)
        let h = heartPath(c, s)
        fill(h, rgb(color.0, color.1, color.2))
        inside(h) {
            fill(CGPath(rect: CGRect(x: c.x + s * 0.15, y: c.y - s * 1.2, width: s * 2, height: s * 2.4), transform: nil), rgb(0.3, 0, 0.1, 0.15))
            fill(ellipse(CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.35), s * 0.22, s * 0.16), rgb(1, 1, 1, 0.6))
        }
        stroke(h, ink, max(2, s * 0.08))
    }

    func pumpkin(_ c: CGPoint, _ r: CGFloat, face: Bool) {
        if face { glow(c, r * 3, (1, 0.6, 0.2), 0.45) }
        let body = CGMutablePath()
        for (dx, k) in [(-0.55, 0.62), (0.55, 0.62), (-0.25, 0.75), (0.25, 0.75)] as [(CGFloat, CGFloat)] {
            body.addEllipse(in: CGRect(x: c.x + dx * r - r * k, y: c.y - r * 0.82, width: 2 * r * k, height: r * 1.64))
        }
        fill(body, rgb(0.95, 0.52, 0.14))
        inside(body) {
            fill(CGPath(rect: CGRect(x: c.x + r * 0.3, y: c.y - r, width: r * 2, height: r * 2), transform: nil), rgb(0.4, 0.1, 0, 0.18))
            for dx in [-0.5, 0, 0.5] as [CGFloat] {
                let ridge = CGMutablePath(); ridge.move(to: CGPoint(x: c.x + dx * r, y: c.y - r * 0.75)); ridge.addQuadCurve(to: CGPoint(x: c.x + dx * r, y: c.y + r * 0.75), control: CGPoint(x: c.x + dx * r * 1.3, y: c.y))
                stroke(ridge, rgb(0.7, 0.3, 0.05, 0.6), 2.4)
            }
        }
        stroke(body, ink, 3)
        shape(polygon([CGPoint(x: c.x - r * 0.1, y: c.y - r * 0.78), CGPoint(x: c.x - r * 0.06, y: c.y - r * 1.1), CGPoint(x: c.x + r * 0.14, y: c.y - r * 1.05), CGPoint(x: c.x + r * 0.1, y: c.y - r * 0.78)]), rgb(0.35, 0.5, 0.2), outline: 2.4)
        if face {
            let glowColor = rgb(1, 0.85, 0.3)
            for sx in [-1.0, 1.0] as [CGFloat] {
                fill(polygon([CGPoint(x: c.x + sx * r * 0.42, y: c.y - r * 0.12), CGPoint(x: c.x + sx * r * 0.22, y: c.y - r * 0.38), CGPoint(x: c.x + sx * r * 0.08, y: c.y - r * 0.1)]), glowColor)
            }
            let mouth = CGMutablePath()
            mouth.move(to: CGPoint(x: c.x - r * 0.5, y: c.y + r * 0.1))
            for k in 0...6 { mouth.addLine(to: CGPoint(x: c.x - r * 0.5 + CGFloat(k) * r / 6, y: c.y + r * (k % 2 == 0 ? 0.18 : 0.32))) }
            mouth.addQuadCurve(to: CGPoint(x: c.x - r * 0.5, y: c.y + r * 0.1), control: CGPoint(x: c.x, y: c.y + r * 0.62))
            fill(mouth, glowColor)
        }
    }

    func burst(_ c: CGPoint, _ r: CGFloat, _ color: (Double, Double, Double), _ rng: inout RNG) {
        glow(c, r * 1.6, color, 0.35)
        let n = 26
        for i in 0..<n {
            let a = CGFloat(i) / CGFloat(n) * .pi * 2 + rng.r(-0.04, 0.04)
            let len = r * rng.r(0.75, 1.0)
            let p = CGMutablePath(); p.move(to: CGPoint(x: c.x + cos(a) * r * 0.25, y: c.y + sin(a) * r * 0.25))
            p.addLine(to: CGPoint(x: c.x + cos(a) * len, y: c.y + sin(a) * len))
            stroke(p, rgb(color.0, color.1, color.2, 0.85), 3)
            fill(ellipse(CGPoint(x: c.x + cos(a) * len, y: c.y + sin(a) * len), 4, 4), rgb(1, 1, 0.92))
        }
        glow(c, r * 0.3, (1, 1, 0.9), 0.7)
    }

    func bat(_ c: CGPoint, _ s: CGFloat) {
        let p = CGMutablePath()
        p.move(to: c)
        p.addQuadCurve(to: CGPoint(x: c.x - s, y: c.y - s * 0.3), control: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.6))
        p.addQuadCurve(to: CGPoint(x: c.x - s * 0.55, y: c.y + s * 0.1), control: CGPoint(x: c.x - s * 0.8, y: c.y + s * 0.05))
        p.addQuadCurve(to: c, control: CGPoint(x: c.x - s * 0.3, y: c.y - s * 0.05))
        p.addQuadCurve(to: CGPoint(x: c.x + s * 0.55, y: c.y + s * 0.1), control: CGPoint(x: c.x + s * 0.3, y: c.y - s * 0.05))
        p.addQuadCurve(to: CGPoint(x: c.x + s, y: c.y - s * 0.3), control: CGPoint(x: c.x + s * 0.8, y: c.y + s * 0.05))
        p.addQuadCurve(to: c, control: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.6))
        fill(p, rgb(0.08, 0.06, 0.12))
    }

    func bareTree(_ x: CGFloat, base: CGFloat, height: CGFloat, _ rng: inout RNG, color: CGColor = rgb(0.1, 0.07, 0.14)) {
        func branch(_ from: CGPoint, _ angle: CGFloat, _ length: CGFloat, _ width: CGFloat, _ depth: Int) {
            let to = CGPoint(x: from.x + cos(angle) * length, y: from.y + sin(angle) * length)
            let p = CGMutablePath(); p.move(to: from)
            p.addQuadCurve(to: to, control: CGPoint(x: (from.x + to.x) / 2 + rng.r(-10, 10), y: (from.y + to.y) / 2))
            stroke(p, color, width)
            guard depth > 0 else { return }
            for _ in 0..<2 { branch(to, angle + rng.r(-0.7, 0.7), length * rng.r(0.6, 0.78), width * 0.65, depth - 1) }
        }
        branch(CGPoint(x: x, y: base), -.pi / 2 + rng.r(-0.1, 0.1), height * 0.4, height * 0.06, 5)
    }

    func palm(_ x: CGFloat, base: CGFloat, height: CGFloat, lean: CGFloat) {
        let top = CGPoint(x: x + lean, y: base - height)
        let trunk = CGMutablePath(); trunk.move(to: CGPoint(x: x, y: base))
        trunk.addQuadCurve(to: top, control: CGPoint(x: x + lean * 0.1, y: base - height * 0.55))
        stroke(trunk, ink, height * 0.075); stroke(trunk, rgb(0.62, 0.44, 0.28), height * 0.05)
        for k in 1..<10 {
            let t = CGFloat(k) / 10
            let p = quad(CGPoint(x: x, y: base), CGPoint(x: x + lean * 0.1, y: base - height * 0.55), top, t)
            let ring = CGMutablePath(); ring.move(to: CGPoint(x: p.x - height * 0.024, y: p.y)); ring.addLine(to: CGPoint(x: p.x + height * 0.024, y: p.y - 3))
            stroke(ring, rgb(0.42, 0.28, 0.18), 2.4)
        }
        for (a, l) in [(-2.9, 0.55), (-2.2, 0.5), (-1.5, 0.42), (-0.85, 0.5), (-0.2, 0.55), (0.5, 0.42), (-3.5, 0.4)] as [(CGFloat, CGFloat)] {
            let tip = CGPoint(x: top.x + cos(a) * height * l, y: top.y + sin(a) * height * l * 0.6 + height * 0.18)
            let mid = CGPoint(x: (top.x + tip.x) / 2, y: min(top.y, tip.y) - height * 0.1)
            let leaf = CGMutablePath(); leaf.move(to: top)
            leaf.addQuadCurve(to: tip, control: CGPoint(x: mid.x, y: mid.y - height * 0.04))
            leaf.addQuadCurve(to: top, control: CGPoint(x: mid.x, y: mid.y + height * 0.07))
            shape(leaf, rgb(0.2, 0.6, 0.35), outline: 2.6)
        }
        for dx in [-8.0, 6.0] as [CGFloat] { shape(ellipse(CGPoint(x: top.x + dx, y: top.y + 10), 8, 8), rgb(0.45, 0.3, 0.18), outline: 2) }
    }

    func clover(_ c: CGPoint, _ s: CGFloat, _ color: (Double, Double, Double), four: Bool = false) {
        let leaves = four ? 4 : 3
        let stem = CGMutablePath(); stem.move(to: c); stem.addQuadCurve(to: CGPoint(x: c.x + s * 0.3, y: c.y + s * 2.2), control: CGPoint(x: c.x - s * 0.2, y: c.y + s * 1.2))
        stroke(stem, ink, 4); stroke(stem, rgb(color.0 * 0.8, color.1 * 0.8, color.2 * 0.8), 2)
        for i in 0..<leaves {
            let a = CGFloat(i) / CGFloat(leaves) * .pi * 2 - .pi / 2
            ctx.saveGState(); ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: a + .pi / 2) // each leaf a heart, its point to the middle
            shape(heartPath(CGPoint(x: 0, y: -s * 0.55), s * 0.55), rgb(color.0, color.1, color.2), outline: 2)
            ctx.restoreGState()
        }
    }

    func cottage(_ x: CGFloat, base: CGFloat, width: CGFloat, wall: (Double, Double, Double), roof: (Double, Double, Double), lit: Bool, thatch: Bool = false) {
        let h = width * 0.62
        let body = CGPath(rect: CGRect(x: x - width / 2, y: base - h, width: width, height: h), transform: nil)
        fill(body, rgb(wall.0, wall.1, wall.2))
        inside(body) { fill(CGPath(rect: CGRect(x: x + width * 0.25, y: base - h, width: width, height: h), transform: nil), rgb(0, 0, 0.1, 0.12)) }
        stroke(body)
        let roofPath = CGMutablePath()
        if thatch {
            roofPath.move(to: CGPoint(x: x - width * 0.62, y: base - h + 8))
            roofPath.addQuadCurve(to: CGPoint(x: x + width * 0.62, y: base - h + 8), control: CGPoint(x: x, y: base - h - width * 0.75))
            roofPath.closeSubpath()
        } else {
            roofPath.addLines(between: [CGPoint(x: x - width * 0.6, y: base - h + 4), CGPoint(x: x, y: base - h - width * 0.42), CGPoint(x: x + width * 0.6, y: base - h + 4)])
            roofPath.closeSubpath()
        }
        shape(roofPath, rgb(roof.0, roof.1, roof.2))
        // door and two windows
        let door = CGPath(roundedRect: CGRect(x: x - width * 0.09, y: base - h * 0.52, width: width * 0.18, height: h * 0.52), cornerWidth: width * 0.08, cornerHeight: width * 0.08, transform: nil)
        shape(door, rgb(0.45, 0.26, 0.2), outline: 2.6)
        for sx in [-1.0, 1.0] as [CGFloat] {
            let w = CGRect(x: x + sx * width * 0.3 - width * 0.08, y: base - h * 0.72, width: width * 0.16, height: width * 0.16)
            if lit { glow(CGPoint(x: w.midX, y: w.midY), width * 0.3, (1, 0.8, 0.4), 0.45) }
            shape(CGPath(rect: w, transform: nil), lit ? rgb(1, 0.82, 0.45) : rgb(0.55, 0.75, 0.9), outline: 2.6)
            let bar = CGMutablePath(); bar.move(to: CGPoint(x: w.midX, y: w.minY)); bar.addLine(to: CGPoint(x: w.midX, y: w.maxY))
            bar.move(to: CGPoint(x: w.minX, y: w.midY)); bar.addLine(to: CGPoint(x: w.maxX, y: w.midY)); stroke(bar, ink, 1.8)
        }
    }

    /// A wooden fence of pointed pickets along a line.
    func fence(from x0: CGFloat, to x1: CGFloat, base: CGFloat, height: CGFloat, color: (Double, Double, Double)) {
        let rail = CGMutablePath(); rail.move(to: CGPoint(x: x0, y: base - height * 0.4)); rail.addLine(to: CGPoint(x: x1, y: base - height * 0.4))
        rail.move(to: CGPoint(x: x0, y: base - height * 0.75)); rail.addLine(to: CGPoint(x: x1, y: base - height * 0.75))
        stroke(rail, ink, 7); stroke(rail, rgb(color.0, color.1, color.2), 3.4)
        var x = x0
        while x <= x1 {
            shape(polygon([CGPoint(x: x - 6, y: base), CGPoint(x: x - 6, y: base - height), CGPoint(x: x, y: base - height - 8), CGPoint(x: x + 6, y: base - height), CGPoint(x: x + 6, y: base)]),
                  rgb(color.0, color.1, color.2), outline: 2.4)
            x += 26
        }
    }
}

// MARK: - New Year's Eve: the city at midnight

func newYear(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 31)
    c.gradient(nil, [(0, rgb(0.04, 0.03, 0.14)), (0.4, rgb(0.15, 0.08, 0.32)), (0.62, rgb(0.45, 0.16, 0.45)), (0.7, rgb(0.85, 0.42, 0.5))],
               from: .zero, to: CGPoint(x: 0, y: 1000))
    c.stars(&rng, count: 200, maxY: 420)
    // (the top-left corner stays clear: the New Year countdown sits there)
    let bursts: [(CGPoint, CGFloat, (Double, Double, Double))] = [(CGPoint(x: 560, y: 250), 120, (1, 0.8, 0.35)), (CGPoint(x: 820, y: 150), 90, (0.5, 0.75, 1)),
        (CGPoint(x: 1080, y: 260), 140, (1, 0.45, 0.75)), (CGPoint(x: 1380, y: 170), 100, (0.55, 1, 0.6)), (CGPoint(x: 380, y: 420), 70, (1, 0.95, 0.6))]
    for (p, r, col) in bursts { c.burst(p, r, col, &rng) }
    // far skyline
    var x: CGFloat = -10
    while x < 1620 {
        let w = rng.r(40, 90), h = rng.r(90, 230)
        c.fill(CGPath(rect: CGRect(x: x, y: 640 - h, width: w, height: h), transform: nil), rgb(0.2, 0.11, 0.3))
        for _ in 0..<Int(h * w / 500) where rng.chance(0.5) {
            c.fill(CGPath(rect: CGRect(x: x + rng.r(4, Double(w) - 8), y: 640 - rng.r(8, Double(h) - 6), width: 4, height: 5), transform: nil), rgb(1, 0.82, 0.5, 0.7))
        }
        x += w + rng.r(2, 10)
    }
    // the clock tower in the middle, at midnight
    let tower = CGRect(x: 760, y: 360, width: 80, height: 300)
    c.shape(CGPath(rect: tower, transform: nil), rgb(0.32, 0.22, 0.42))
    c.shape(polygon([CGPoint(x: 750, y: 362), CGPoint(x: 800, y: 270), CGPoint(x: 850, y: 362)]), rgb(0.22, 0.15, 0.32))
    let face = CGPoint(x: 800, y: 420)
    c.glow(face, 90, (1, 0.9, 0.6), 0.6)
    c.shape(ellipse(face, 32, 32), rgb(1, 0.95, 0.78))
    let hands = CGMutablePath(); hands.move(to: face); hands.addLine(to: CGPoint(x: face.x, y: face.y - 24)); hands.move(to: face); hands.addLine(to: CGPoint(x: face.x + 2, y: face.y - 17))
    c.stroke(hands, ink, 4)
    // near towers with lit windows
    var lights: [(CGPoint, (Double, Double, Double))] = []
    x = -20
    let colors: [(Double, Double, Double)] = [(0.36, 0.24, 0.5), (0.28, 0.2, 0.42), (0.42, 0.28, 0.55), (0.3, 0.26, 0.5)]
    var i = 0
    while x < 1620 {
        let w = rng.r(80, 140), h = rng.r(160, 330)
        if x + w > 730 && x < 870 { x = 870; continue } // leave the clock tower in view
        let body = CGPath(rect: CGRect(x: x, y: 700 - h, width: w, height: h), transform: nil)
        let col = colors[i % colors.count]
        c.shape(body, rgb(col.0, col.1, col.2))
        for row in stride(from: 700 - h + 18, to: 690, by: 26) {
            for colX in stride(from: x + 12, to: x + w - 12, by: 22) where rng.chance(0.55) {
                let warm: (Double, Double, Double) = rng.chance(0.3) ? (1, 0.65, 0.4) : (1, 0.86, 0.55)
                c.fill(CGPath(rect: CGRect(x: colX, y: row, width: 10, height: 14), transform: nil), rgb(warm.0, warm.1, warm.2))
                if rng.chance(0.2) { lights.append((CGPoint(x: colX + 5, y: row), warm)) }
            }
        }
        x += w + rng.r(-4, 8); i += 1
    }
    // river with the city's reflection
    let water = CGPath(rect: CGRect(x: 0, y: 700, width: 1600, height: 140), transform: nil)
    c.gradient(water, [(0, rgb(0.3, 0.12, 0.38)), (1, rgb(0.07, 0.05, 0.16))], from: CGPoint(x: 0, y: 700), to: CGPoint(x: 0, y: 840))
    for (p, col) in lights { c.reflection(p.x, top: 706, length: 90, color: col, alpha: 0.45, &rng) }
    for (p, _, col) in bursts { c.reflection(p.x, top: 710, length: 120, color: col, alpha: 0.4, &rng) }
    c.reflection(800, top: 706, length: 130, color: (1, 0.9, 0.6), alpha: 0.6, &rng)
    // promenade with lamps and lights
    let quay = CGMutablePath(); quay.addRect(CGRect(x: -10, y: 836, width: 1620, height: 180))
    c.gradient(quay, [(0, rgb(0.25, 0.18, 0.32)), (1, rgb(0.12, 0.08, 0.18))], from: CGPoint(x: 0, y: 836), to: CGPoint(x: 0, y: 1000))
    let rail = CGMutablePath(); rail.move(to: CGPoint(x: 0, y: 820)); rail.addLine(to: CGPoint(x: 1600, y: 820))
    c.stroke(rail, ink, 6); c.stroke(rail, rgb(0.85, 0.68, 0.35), 3)
    for k in 0..<33 { let post = CGMutablePath(); post.move(to: CGPoint(x: CGFloat(k) * 50, y: 820)); post.addLine(to: CGPoint(x: CGFloat(k) * 50, y: 840)); c.stroke(post, ink, 4) }
    c.lights(from: CGPoint(x: 0, y: 720), to: CGPoint(x: 520, y: 730), sag: 50, &rng)
    c.lights(from: CGPoint(x: 1080, y: 730), to: CGPoint(x: 1600, y: 720), sag: 50, &rng)
    for lx in [140, 520, 1080, 1460] as [CGFloat] { c.lampPost(lx, base: 880, height: 160, light: (1, 0.8, 0.5), haze: 0.5) }
    c.save("newYear.jpg", to: folder)
}

// MARK: - Easter: a spring meadow

func easter(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 404)
    c.gradient(nil, [(0, rgb(0.5, 0.75, 0.98)), (0.55, rgb(0.78, 0.9, 1)), (0.75, rgb(1, 0.95, 0.82))], from: .zero, to: CGPoint(x: 0, y: 1000))
    c.sun(CGPoint(x: 230, y: 190), 62)
    for (x, y, w) in [(480.0, 170.0, 260.0), (900, 120, 320), (1250, 220, 280), (1450, 110, 200), (60, 330, 220)] { c.whiteCloud(CGFloat(x), CGFloat(y), width: CGFloat(w)) }
    _ = c.hill([CGPoint(x: 0, y: 600), CGPoint(x: 400, y: 520), CGPoint(x: 800, y: 590), CGPoint(x: 1200, y: 510), CGPoint(x: 1600, y: 570)], (0.56, 0.8, 0.5), outline: (0.36, 0.6, 0.34))
    c.cottage(1180, base: 560, width: 150, wall: (1, 0.92, 0.8), roof: (0.85, 0.42, 0.45), lit: false)
    c.roundTree(1330, base: 570, height: 210, (0.45, 0.72, 0.4), &rng, blossom: (1, 0.72, 0.85))
    c.roundTree(420, base: 560, height: 180, (0.98, 0.8, 0.9), &rng, blossom: (1, 1, 1))
    _ = c.hill([CGPoint(x: 0, y: 700), CGPoint(x: 500, y: 650), CGPoint(x: 1000, y: 720), CGPoint(x: 1600, y: 660)], (0.45, 0.74, 0.4), outline: (0.3, 0.55, 0.3))
    for _ in 0..<26 { // daisies and buttercups dotted over the meadow (just heads: they're far away)
        let p = CGPoint(x: rng.r(0, 1600), y: rng.r(700, 770)), col: (Double, Double, Double) = [(1, 1, 1), (1, 0.85, 0.3), (0.98, 0.65, 0.82)][Int(rng.r(0, 2.99))]
        for k in 0..<5 { let a = CGFloat(k) / 5 * .pi * 2; c.fill(ellipse(CGPoint(x: p.x + cos(a) * 4, y: p.y + sin(a) * 4), 3.4, 3.4), rgb(col.0, col.1, col.2)) }
        c.fill(ellipse(p, 2.4, 2.4), rgb(1, 0.75, 0.2))
    }
    let front = c.hill([CGPoint(x: 0, y: 830), CGPoint(x: 600, y: 800), CGPoint(x: 1100, y: 840), CGPoint(x: 1600, y: 810)], (0.38, 0.66, 0.32), outline: (0.24, 0.48, 0.24))
    c.inside(front) { for _ in 0..<500 { let p = CGPoint(x: rng.r(0, 1600), y: rng.r(800, 1000)); let b = CGMutablePath(); b.move(to: p); b.addLine(to: CGPoint(x: p.x + rng.r(-4, 4), y: p.y - rng.r(8, 18))); c.stroke(b, rgb(0.26, 0.5, 0.24, 0.6), 2) } }
    for (x, col) in [(150.0, (0.95, 0.35, 0.4)), (260, (1, 0.8, 0.25)), (1360, (0.95, 0.45, 0.65)), (1460, (0.95, 0.35, 0.4)), (1540, (1, 0.8, 0.25)), (90, (0.95, 0.45, 0.65))] {
        c.tulip(CGPoint(x: CGFloat(x), y: 790 + rng.r(-10, 10)), col)
    }
    let eggs: [(CGFloat, CGFloat, (Double, Double, Double), (Double, Double, Double), CGFloat)] = [
        (560, 44, (0.98, 0.7, 0.8), (1, 1, 1), -0.2), (680, 52, (0.55, 0.78, 1), (1, 0.9, 0.4), 0.1), (800, 46, (1, 0.88, 0.4), (0.9, 0.4, 0.5), -0.05),
        (920, 54, (0.7, 0.88, 0.5), (1, 1, 1), 0.15), (1040, 44, (0.8, 0.65, 1), (1, 0.85, 0.4), -0.1)]
    for (x, r, col, stripe, tilt) in eggs { c.egg(CGPoint(x: x, y: 850), r, col, stripe, tilt: tilt) }
    for _ in 0..<320 { let p = CGPoint(x: rng.r(500, 1100), y: rng.r(870, 912)); let b = CGMutablePath(); b.move(to: p); b.addLine(to: CGPoint(x: p.x + rng.r(-5, 5), y: p.y - rng.r(10, 26))); c.stroke(b, rgb(0.3, 0.6, 0.28), 2.4) }
    for (x, y) in [(520.0, 420.0), (1040, 380)] { // butterflies
        for s in [-1.0, 1.0] as [CGFloat] { c.shape(ellipse(CGPoint(x: CGFloat(x) + s * 9, y: CGFloat(y)), 9, 12), rgb(1, 0.6, 0.3), outline: 2) }
    }
    c.save("easter.jpg", to: folder)
}

// MARK: - Valentine's Day: a valley of hearts at dusk

func valentine(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 214)
    c.gradient(nil, [(0, rgb(0.35, 0.2, 0.45)), (0.35, rgb(0.72, 0.38, 0.6)), (0.6, rgb(1, 0.62, 0.62)), (0.72, rgb(1, 0.8, 0.7))], from: .zero, to: CGPoint(x: 0, y: 1000))
    c.stars(&rng, count: 80, maxY: 260)
    c.moon(CGPoint(x: 1230, y: 190), 46, color: (1, 0.94, 0.92), glowColor: (1, 0.8, 0.85))
    let mountains = CGMutablePath()
    mountains.addLines(between: [CGPoint(x: -20, y: 600), CGPoint(x: 220, y: 420), CGPoint(x: 360, y: 520), CGPoint(x: 560, y: 360), CGPoint(x: 780, y: 540),
                                 CGPoint(x: 1000, y: 400), CGPoint(x: 1180, y: 500), CGPoint(x: 1400, y: 380), CGPoint(x: 1620, y: 560), CGPoint(x: 1620, y: 700), CGPoint(x: -20, y: 700)])
    mountains.closeSubpath()
    c.shape(mountains, rgb(0.62, 0.48, 0.72))
    for (px, py) in [(220.0, 420.0), (560, 360), (1000, 400), (1400, 380)] {
        c.shape(polygon([CGPoint(x: CGFloat(px) - 50, y: CGFloat(py) + 50), CGPoint(x: CGFloat(px), y: CGFloat(py)), CGPoint(x: CGFloat(px) + 48, y: CGFloat(py) + 48), CGPoint(x: CGFloat(px) + 20, y: CGFloat(py) + 38), CGPoint(x: CGFloat(px) - 6, y: CGFloat(py) + 54)]), rgb(1, 0.94, 0.97), outline: 2.4)
    }
    _ = c.hill([CGPoint(x: 0, y: 640), CGPoint(x: 500, y: 600), CGPoint(x: 1000, y: 650), CGPoint(x: 1600, y: 600)], (0.55, 0.62, 0.42), outline: (0.36, 0.42, 0.3))
    for x in [80, 200, 1380, 1520] as [CGFloat] { c.pine(x, base: 660, height: 230, color: (0.2, 0.4, 0.32), &rng) }
    let front = c.hill([CGPoint(x: 0, y: 760), CGPoint(x: 600, y: 720), CGPoint(x: 1100, y: 770), CGPoint(x: 1600, y: 730)], (0.45, 0.58, 0.34), outline: (0.3, 0.42, 0.24))
    // the winding path
    let path = CGMutablePath()
    path.move(to: CGPoint(x: 700, y: 1010)); path.addCurve(to: CGPoint(x: 800, y: 650), control1: CGPoint(x: 480, y: 860), control2: CGPoint(x: 1000, y: 760))
    path.addCurve(to: CGPoint(x: 1000, y: 1010), control1: CGPoint(x: 1100, y: 770), control2: CGPoint(x: 820, y: 860))
    c.inside(front) { c.shape(path, rgb(0.86, 0.78, 0.74)) }
    for (k, x) in [(0, 430.0), (1, 640), (2, 960), (3, 1180)] {
        let p = CGPoint(x: CGFloat(x), y: 760 + CGFloat(k % 2) * 30)
        c.lampPost(p.x, base: p.y + 90, height: 120, light: (1, 0.62, 0.72), haze: 0.6)
    }
    c.lights(from: CGPoint(x: -10, y: 70), to: CGPoint(x: 800, y: 90), sag: 70, spacing: 40, &rng)
    c.lights(from: CGPoint(x: 800, y: 90), to: CGPoint(x: 1610, y: 70), sag: 70, spacing: 40, &rng)
    for k in 0..<9 { let t = CGFloat(k) / 8; c.heart(CGPoint(x: t * 1600, y: 80 + 70 * 4 * t * (1 - t) * 0.5 + 14), 9, (1, 0.3, 0.45), glowAlpha: 0.4) }
    for (x, y, s) in [(1250.0, 880.0, 46.0), (1350, 900, 34), (300, 900, 40), (390, 915, 28)] { c.heart(CGPoint(x: CGFloat(x), y: CGFloat(y)), CGFloat(s), (1, 0.4, 0.55), glowAlpha: 0.55) }
    for _ in 0..<14 { // rose bushes
        let p = CGPoint(x: [rng.r(0, 260), rng.r(1420, 1600)][Int(rng.r(0, 1.99))], y: rng.r(860, 960))
        c.shape(ellipse(p, 46, 30), rgb(0.2, 0.42, 0.25), outline: 2.4)
        for _ in 0..<5 { c.shape(ellipse(CGPoint(x: p.x + rng.r(-32, 32), y: p.y + rng.r(-16, 12)), 8, 7), rgb(0.85, 0.12, 0.2), outline: 1.8) }
    }
    // a bench for two
    let bench = CGRect(x: 1050, y: 800, width: 140, height: 14)
    c.shape(CGPath(rect: bench, transform: nil), rgb(0.6, 0.38, 0.25))
    c.shape(CGPath(rect: CGRect(x: 1050, y: 760, width: 140, height: 12), transform: nil), rgb(0.6, 0.38, 0.25))
    for lx in [1060, 1176] as [CGFloat] { c.shape(CGPath(rect: CGRect(x: lx, y: 812, width: 8, height: 30), transform: nil), rgb(0.3, 0.2, 0.15)) }
    for _ in 0..<40 { c.heart(CGPoint(x: rng.r(0, 1600), y: rng.r(250, 700)), rng.r(3, 6), (1, 0.75, 0.82), glowAlpha: 0.3) }
    c.save("valentine.jpg", to: folder)
}

// MARK: - Halloween: the haunted hill

func halloween(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 1031)
    c.gradient(nil, [(0, rgb(0.06, 0.04, 0.14)), (0.45, rgb(0.2, 0.1, 0.32)), (0.66, rgb(0.48, 0.24, 0.42)), (0.75, rgb(0.85, 0.45, 0.3))], from: .zero, to: CGPoint(x: 0, y: 1000))
    c.stars(&rng, count: 160, maxY: 420)
    c.moon(CGPoint(x: 1180, y: 260), 120, color: (1, 0.9, 0.62), glowColor: (1, 0.75, 0.45))
    for (x, y, s) in [(900.0, 200.0, 26.0), (980, 150, 18), (1040, 230, 22), (1400, 140, 20), (300, 180, 24), (380, 240, 16)] { c.bat(CGPoint(x: CGFloat(x), y: CGFloat(y)), CGFloat(s)) }
    let far = c.hill([CGPoint(x: 0, y: 640), CGPoint(x: 400, y: 600), CGPoint(x: 900, y: 660), CGPoint(x: 1600, y: 620)], (0.22, 0.14, 0.3))
    _ = far
    // the haunted house on its hill
    let hillPath = c.hill([CGPoint(x: 0, y: 760), CGPoint(x: 260, y: 560), CGPoint(x: 560, y: 600), CGPoint(x: 900, y: 760), CGPoint(x: 1600, y: 740)], (0.16, 0.1, 0.22))
    _ = hillPath
    let hx: CGFloat = 330, hb: CGFloat = 580
    c.shape(CGPath(rect: CGRect(x: hx - 110, y: hb - 190, width: 220, height: 190), transform: nil), rgb(0.26, 0.2, 0.34))
    c.shape(polygon([CGPoint(x: hx - 130, y: hb - 186), CGPoint(x: hx - 20, y: hb - 300), CGPoint(x: hx + 90, y: hb - 186)]), rgb(0.14, 0.1, 0.2))
    c.shape(CGPath(rect: CGRect(x: hx + 60, y: hb - 330, width: 70, height: 150), transform: nil), rgb(0.24, 0.18, 0.32))
    c.shape(polygon([CGPoint(x: hx + 50, y: hb - 328), CGPoint(x: hx + 95, y: hb - 400), CGPoint(x: hx + 140, y: hb - 328)]), rgb(0.14, 0.1, 0.2))
    for (wx, wy) in [(-70.0, -140.0), (0, -140), (-70, -70), (80, -280), (95, -230)] {
        let r = CGRect(x: hx + CGFloat(wx) - 14, y: hb + CGFloat(wy) - 18, width: 28, height: 36)
        c.glow(CGPoint(x: r.midX, y: r.midY), 50, (1, 0.8, 0.3), 0.55)
        c.shape(CGPath(rect: r, transform: nil), rgb(1, 0.82, 0.35), outline: 2.6)
    }
    c.shape(CGPath(roundedRect: CGRect(x: hx + 40, y: hb - 70, width: 40, height: 70), cornerWidth: 18, cornerHeight: 18, transform: nil), rgb(0.12, 0.08, 0.16))
    for (x, h) in [(700.0, 300.0), (1450, 360), (80, 260)] { c.bareTree(CGFloat(x), base: 780, height: CGFloat(h), &rng) }
    // fog
    c.gradient(CGPath(rect: CGRect(x: 0, y: 640, width: 1600, height: 200), transform: nil), [(0, rgb(0.7, 0.62, 0.82, 0)), (0.5, rgb(0.7, 0.62, 0.82, 0.28)), (1, rgb(0.7, 0.62, 0.82, 0))],
               from: CGPoint(x: 0, y: 640), to: CGPoint(x: 0, y: 840))
    // graveyard
    for (x, y, w) in [(900.0, 800.0, 40.0), (980, 790, 34), (1080, 805, 44), (1180, 795, 36)] {
        let stone = CGPath(roundedRect: CGRect(x: CGFloat(x) - CGFloat(w) / 2, y: CGFloat(y) - CGFloat(w) * 1.3, width: CGFloat(w), height: CGFloat(w) * 1.4), cornerWidth: CGFloat(w) / 2, cornerHeight: CGFloat(w) / 2, transform: nil)
        c.shape(stone, rgb(0.5, 0.46, 0.56))
        let cross = CGMutablePath(); cross.move(to: CGPoint(x: CGFloat(x), y: CGFloat(y) - CGFloat(w))); cross.addLine(to: CGPoint(x: CGFloat(x), y: CGFloat(y) - CGFloat(w) * 0.4))
        cross.move(to: CGPoint(x: CGFloat(x) - 8, y: CGFloat(y) - CGFloat(w) * 0.8)); cross.addLine(to: CGPoint(x: CGFloat(x) + 8, y: CGFloat(y) - CGFloat(w) * 0.8)); c.stroke(cross, rgb(0.3, 0.27, 0.35), 3)
    }
    let ground = c.hill([CGPoint(x: 0, y: 860), CGPoint(x: 600, y: 830), CGPoint(x: 1100, y: 870), CGPoint(x: 1600, y: 840)], (0.2, 0.12, 0.18))
    c.inside(ground) { for _ in 0..<120 { c.fill(ellipse(CGPoint(x: rng.r(0, 1600), y: rng.r(850, 1000)), 7, 4), [rgb(0.8, 0.4, 0.15), rgb(0.6, 0.25, 0.12), rgb(0.9, 0.6, 0.2)][Int(rng.r(0, 2.99))]) } }
    c.fence(from: 760, to: 1260, base: 880, height: 60, color: (0.3, 0.24, 0.32))
    for (x, r, face) in [(240.0, 60.0, true), (360, 40, true), (140, 34, false), (1350, 56, true), (1460, 38, false), (1250, 30, true)] {
        c.pumpkin(CGPoint(x: CGFloat(x), y: 900), CGFloat(r), face: face)
    }
    c.save("halloween.jpg", to: folder)
}

// MARK: - Thanksgiving: the harvest farm

func thanksgiving(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 1126)
    c.gradient(nil, [(0, rgb(0.45, 0.6, 0.85)), (0.4, rgb(0.95, 0.75, 0.55)), (0.62, rgb(1, 0.68, 0.38))], from: .zero, to: CGPoint(x: 0, y: 1000))
    c.sun(CGPoint(x: 1220, y: 470), 70, rays: false)
    for (x, y, w) in [(300.0, 180.0, 300.0), (800, 130, 260), (1350, 200, 240)] { c.whiteCloud(CGFloat(x), CGFloat(y), width: CGFloat(w), (1, 0.93, 0.85)) }
    for k in 0..<9 { // geese flying south in a V
        let i = CGFloat(k - 4), p = CGPoint(x: 600 + abs(i) * 36, y: 260 + i * 22)
        let g = CGMutablePath(); g.move(to: CGPoint(x: p.x - 12, y: p.y - 6)); g.addQuadCurve(to: p, control: CGPoint(x: p.x - 6, y: p.y - 10)); g.addQuadCurve(to: CGPoint(x: p.x + 12, y: p.y - 6), control: CGPoint(x: p.x + 6, y: p.y - 10))
        c.stroke(g, ink, 3)
    }
    _ = c.hill([CGPoint(x: 0, y: 590), CGPoint(x: 450, y: 540), CGPoint(x: 900, y: 600), CGPoint(x: 1600, y: 550)], (0.8, 0.6, 0.35), outline: (0.6, 0.42, 0.24))
    let leafColors: [(Double, Double, Double)] = [(0.92, 0.45, 0.15), (0.85, 0.25, 0.15), (0.98, 0.72, 0.2), (0.75, 0.35, 0.12)]
    for k in 0..<12 { c.roundTree(CGFloat(k) * 140 + rng.r(-30, 30), base: 600 + rng.r(-20, 10), height: rng.r(110, 170), leafColors[k % 4], &rng) }
    _ = c.hill([CGPoint(x: 0, y: 700), CGPoint(x: 500, y: 660), CGPoint(x: 1000, y: 710), CGPoint(x: 1600, y: 670)], (0.85, 0.7, 0.38), outline: (0.65, 0.5, 0.26))
    // red barn and silo
    let bx: CGFloat = 460, bb: CGFloat = 700
    c.shape(CGPath(roundedRect: CGRect(x: bx + 140, y: bb - 300, width: 80, height: 300), cornerWidth: 40, cornerHeight: 40, transform: nil), rgb(0.78, 0.78, 0.8))
    c.shape(CGPath(rect: CGRect(x: bx - 130, y: bb - 190, width: 260, height: 190), transform: nil), rgb(0.78, 0.2, 0.18))
    c.shape(polygon([CGPoint(x: bx - 150, y: bb - 186), CGPoint(x: bx - 90, y: bb - 270), CGPoint(x: bx + 90, y: bb - 270), CGPoint(x: bx + 150, y: bb - 186)]), rgb(0.4, 0.2, 0.18))
    let door = CGRect(x: bx - 50, y: bb - 120, width: 100, height: 120)
    c.shape(CGPath(rect: door, transform: nil), rgb(0.65, 0.15, 0.14))
    let x1 = CGMutablePath(); x1.move(to: CGPoint(x: door.minX, y: door.minY)); x1.addLine(to: CGPoint(x: door.maxX, y: door.maxY)); x1.move(to: CGPoint(x: door.maxX, y: door.minY)); x1.addLine(to: CGPoint(x: door.minX, y: door.maxY))
    c.stroke(x1, rgb(1, 0.97, 0.9), 6); c.stroke(CGPath(rect: door, transform: nil), rgb(1, 0.97, 0.9), 6)
    c.shape(CGPath(rect: CGRect(x: bx - 22, y: bb - 220, width: 44, height: 40), transform: nil), rgb(1, 0.85, 0.5))
    // field with hay bales and corn shocks
    let field = c.hill([CGPoint(x: 0, y: 820), CGPoint(x: 600, y: 790), CGPoint(x: 1100, y: 830), CGPoint(x: 1600, y: 800)], (0.9, 0.74, 0.4), outline: (0.68, 0.52, 0.26))
    c.inside(field) { for row in 0..<8 { let line = CGMutablePath(); line.move(to: CGPoint(x: 0, y: 830 + CGFloat(row) * 22)); line.addLine(to: CGPoint(x: 1600, y: 820 + CGFloat(row) * 24)); c.stroke(line, rgb(0.75, 0.58, 0.28, 0.5), 3) } }
    for (x, y) in [(1000.0, 800.0), (1120, 815)] {
        let bale = CGPath(roundedRect: CGRect(x: CGFloat(x), y: CGFloat(y) - 50, width: 100, height: 56), cornerWidth: 14, cornerHeight: 14, transform: nil)
        c.shape(bale, rgb(0.95, 0.8, 0.4))
        for k in 1..<4 { let s = CGMutablePath(); s.move(to: CGPoint(x: CGFloat(x) + CGFloat(k) * 25, y: CGFloat(y) - 50)); s.addLine(to: CGPoint(x: CGFloat(x) + CGFloat(k) * 25, y: CGFloat(y) + 6)); c.stroke(s, rgb(0.75, 0.58, 0.25), 2.4) }
    }
    for x in [140, 1450] as [CGFloat] { // corn shocks
        let shock = polygon([CGPoint(x: x - 50, y: 900), CGPoint(x: x - 8, y: 740), CGPoint(x: x + 8, y: 740), CGPoint(x: x + 50, y: 900)])
        c.shape(shock, rgb(0.85, 0.7, 0.38))
        for k in -3...3 { let s = CGMutablePath(); s.move(to: CGPoint(x: x + CGFloat(k) * 12, y: 900)); s.addLine(to: CGPoint(x: x + CGFloat(k) * 2, y: 745)); c.stroke(s, rgb(0.65, 0.5, 0.25), 2) }
        let tie = CGMutablePath(); tie.move(to: CGPoint(x: x - 22, y: 800)); tie.addLine(to: CGPoint(x: x + 22, y: 800)); c.stroke(tie, rgb(0.6, 0.3, 0.2), 5)
    }
    c.fence(from: 300, to: 900, base: 850, height: 50, color: (0.75, 0.6, 0.45))
    for (x, r) in [(300.0, 46.0), (390, 32), (1260, 52), (1340, 34), (560, 28)] { c.pumpkin(CGPoint(x: CGFloat(x), y: 920), CGFloat(r), face: false) }
    for _ in 0..<26 { let col = leafColors[Int(rng.r(0, 3.99))]; c.shape(ellipse(CGPoint(x: rng.r(0, 1600), y: rng.r(480, 760)), 6, 3.5), rgb(col.0, col.1, col.2), outline: 1.4) }
    c.save("thanksgiving.jpg", to: folder)
}

// MARK: - St. Patrick's Day: emerald hills and a rainbow

func stPatrick(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 317)
    c.gradient(nil, [(0, rgb(0.38, 0.62, 0.9)), (0.55, rgb(0.72, 0.86, 0.98)), (0.7, rgb(0.95, 0.95, 0.85))], from: .zero, to: CGPoint(x: 0, y: 1000))
    for (x, y, w) in [(120.0, 150.0, 260.0), (700, 110, 300), (1250, 160, 280)] { c.whiteCloud(CGFloat(x), CGFloat(y), width: CGFloat(w)) }
    // rainbow
    let colors: [(Double, Double, Double)] = [(0.95, 0.3, 0.3), (1, 0.6, 0.25), (1, 0.88, 0.3), (0.4, 0.82, 0.4), (0.35, 0.6, 1), (0.6, 0.4, 0.9)]
    for (k, col) in colors.enumerated() {
        let r = 620 - CGFloat(k) * 26
        let arc = CGMutablePath(); arc.addArc(center: CGPoint(x: 820, y: 820), radius: r, startAngle: .pi, endAngle: 0, clockwise: false)
        c.stroke(arc, rgb(col.0, col.1, col.2, 0.75), 26)
    }
    _ = c.hill([CGPoint(x: 0, y: 590), CGPoint(x: 400, y: 520), CGPoint(x: 900, y: 580), CGPoint(x: 1300, y: 510), CGPoint(x: 1600, y: 560)], (0.42, 0.72, 0.38), outline: (0.28, 0.52, 0.28))
    let mid = c.hill([CGPoint(x: 0, y: 690), CGPoint(x: 600, y: 630), CGPoint(x: 1100, y: 700), CGPoint(x: 1600, y: 640)], (0.32, 0.64, 0.3), outline: (0.2, 0.45, 0.22))
    _ = mid
    c.cottage(1260, base: 640, width: 170, wall: (0.98, 0.97, 0.92), roof: (0.85, 0.7, 0.35), lit: true, thatch: true)
    for (x, y) in [(560.0, 690.0), (640, 700), (720, 685), (380, 720)] { // sheep
        c.shape(ellipse(CGPoint(x: CGFloat(x), y: CGFloat(y)), 26, 17), rgb(0.98, 0.98, 0.96), outline: 2.4)
        c.shape(ellipse(CGPoint(x: CGFloat(x) + 24, y: CGFloat(y) - 6), 9, 8), rgb(0.2, 0.18, 0.22), outline: 2)
    }
    // pot of gold where the rainbow ends
    let pot = CGPoint(x: 1380, y: 800)
    c.glow(CGPoint(x: pot.x, y: pot.y - 60), 220, (1, 0.85, 0.3), 0.7)
    c.shape(CGPath(roundedRect: CGRect(x: pot.x - 80, y: pot.y - 64, width: 160, height: 104), cornerWidth: 44, cornerHeight: 44, transform: nil), rgb(0.18, 0.17, 0.2))
    c.inside(CGPath(roundedRect: CGRect(x: pot.x - 80, y: pot.y - 64, width: 160, height: 104), cornerWidth: 44, cornerHeight: 44, transform: nil)) {
        c.glow(CGPoint(x: pot.x - 30, y: pot.y - 30), 60, (0.6, 0.6, 0.7), 0.35)
    }
    for _ in 0..<40 { c.shape(ellipse(CGPoint(x: pot.x + rng.r(-62, 62), y: pot.y - 72 + rng.r(-26, 4)), 15, 7.5), rgb(1, 0.84, 0.25), outline: 1.8) }
    c.shape(CGPath(roundedRect: CGRect(x: pot.x - 90, y: pot.y - 74, width: 180, height: 20), cornerWidth: 10, cornerHeight: 10, transform: nil), rgb(0.28, 0.27, 0.3))
    for _ in 0..<8 { c.shape(ellipse(CGPoint(x: pot.x + rng.r(-130, 130), y: pot.y + rng.r(20, 60)), 13, 6.5), rgb(1, 0.84, 0.25), outline: 1.8) } // spilled coins
    let front = c.hill([CGPoint(x: 0, y: 820), CGPoint(x: 600, y: 790), CGPoint(x: 1100, y: 830), CGPoint(x: 1600, y: 800)], (0.26, 0.56, 0.24), outline: (0.16, 0.38, 0.16))
    _ = front
    for _ in 0..<70 {
        let p = CGPoint(x: rng.r(0, 1600), y: rng.r(830, 960))
        if abs(p.x - pot.x) < 90 && p.y < 900 { continue }
        c.clover(p, rng.r(12, 20), (0.3, 0.7, 0.32))
    }
    c.clover(CGPoint(x: 260, y: 880), 30, (0.4, 0.82, 0.38), four: true)
    c.save("stPatrick.jpg", to: folder)
}

// MARK: - Summer: the beach

func summer(_ folder: URL) {
    let c = Canvas()
    var rng = RNG(state: 621)
    c.gradient(nil, [(0, rgb(0.3, 0.62, 0.95)), (0.5, rgb(0.62, 0.86, 1)), (0.62, rgb(0.95, 0.95, 0.9))], from: .zero, to: CGPoint(x: 0, y: 1000))
    c.sun(CGPoint(x: 1280, y: 190), 70)
    for (x, y, w) in [(200.0, 200.0, 260.0), (650, 140, 220), (900, 260, 200)] { c.whiteCloud(CGFloat(x), CGFloat(y), width: CGFloat(w)) }
    for (x, y) in [(500.0, 330.0), (560, 300), (1000, 360)] { // gulls
        let g = CGMutablePath(); g.move(to: CGPoint(x: CGFloat(x) - 16, y: CGFloat(y) - 6)); g.addQuadCurve(to: CGPoint(x: CGFloat(x), y: CGFloat(y)), control: CGPoint(x: CGFloat(x) - 8, y: CGFloat(y) - 14)); g.addQuadCurve(to: CGPoint(x: CGFloat(x) + 16, y: CGFloat(y) - 6), control: CGPoint(x: CGFloat(x) + 8, y: CGFloat(y) - 14))
        c.stroke(g, ink, 3.4)
    }
    // sea
    let horizon: CGFloat = 560
    let sea = CGPath(rect: CGRect(x: 0, y: horizon, width: 1600, height: 260), transform: nil)
    c.gradient(sea, [(0, rgb(0.2, 0.62, 0.78)), (0.5, rgb(0.15, 0.75, 0.78)), (1, rgb(0.45, 0.88, 0.82))], from: CGPoint(x: 0, y: horizon), to: CGPoint(x: 0, y: 820))
    c.shape(polygon([CGPoint(x: 120, y: horizon + 1), CGPoint(x: 220, y: horizon - 40), CGPoint(x: 330, y: horizon - 18), CGPoint(x: 420, y: horizon + 1)]), rgb(0.3, 0.55, 0.45), outline: 2.4)
    c.inside(sea) {
        c.glow(CGPoint(x: 1280, y: horizon + 10), 300, (1, 1, 0.85), 0.4)
        for _ in 0..<90 { let p = CGPoint(x: rng.r(0, 1600), y: rng.r(Double(horizon) + 8, 810)), w = rng.r(14, 50); let l = CGMutablePath(); l.move(to: CGPoint(x: p.x - w / 2, y: p.y)); l.addQuadCurve(to: CGPoint(x: p.x + w / 2, y: p.y), control: CGPoint(x: p.x, y: p.y - 5)); c.stroke(l, rgb(1, 1, 1, 0.45), 2.2) }
    }
    // sand
    let sand = CGMutablePath()
    sand.move(to: CGPoint(x: -10, y: 800)); sand.addCurve(to: CGPoint(x: 1610, y: 780), control1: CGPoint(x: 500, y: 760), control2: CGPoint(x: 1100, y: 830))
    sand.addLine(to: CGPoint(x: 1610, y: 1010)); sand.addLine(to: CGPoint(x: -10, y: 1010)); sand.closeSubpath()
    let foam = CGMutablePath(); foam.move(to: CGPoint(x: -10, y: 796)); foam.addCurve(to: CGPoint(x: 1610, y: 776), control1: CGPoint(x: 500, y: 756), control2: CGPoint(x: 1100, y: 826))
    c.stroke(foam, rgb(1, 1, 1, 0.9), 12)
    c.gradient(sand, [(0, rgb(0.98, 0.88, 0.66)), (1, rgb(0.92, 0.76, 0.5))], from: CGPoint(x: 0, y: 790), to: CGPoint(x: 0, y: 1000))
    c.stroke(sand, rgb(0.78, 0.62, 0.4), 2.6)
    c.inside(sand) { for _ in 0..<300 { c.fill(ellipse(CGPoint(x: rng.r(0, 1600), y: rng.r(800, 1000)), 1.6, 1.6), rgb(0.8, 0.64, 0.42, 0.6)) } }
    c.palm(150, base: 900, height: 520, lean: 120)
    c.palm(330, base: 920, height: 420, lean: 60)
    // umbrella, towel and ball
    let pole = CGMutablePath(); pole.move(to: CGPoint(x: 1150, y: 920)); pole.addLine(to: CGPoint(x: 1180, y: 690)); c.stroke(pole, ink, 7); c.stroke(pole, rgb(0.95, 0.95, 0.95), 3.4)
    let canopy = CGMutablePath(); canopy.move(to: CGPoint(x: 1040, y: 740)); canopy.addQuadCurve(to: CGPoint(x: 1330, y: 720), control: CGPoint(x: 1180, y: 560)); canopy.closeSubpath()
    c.fill(canopy, rgb(0.95, 0.95, 0.92))
    c.inside(canopy) { for k in 0..<6 where k % 2 == 0 { c.fill(polygon([CGPoint(x: 1180, y: 600), CGPoint(x: 1040 + CGFloat(k) * 48, y: 760), CGPoint(x: 1088 + CGFloat(k) * 48, y: 760)]), rgb(0.95, 0.35, 0.35)) } }
    c.stroke(canopy)
    let towel = polygon([CGPoint(x: 1040, y: 900), CGPoint(x: 1260, y: 880), CGPoint(x: 1300, y: 950), CGPoint(x: 1070, y: 975)])
    c.fill(towel, rgb(0.35, 0.6, 0.95))
    c.inside(towel) { for k in 0..<5 { let s = CGMutablePath(); s.move(to: CGPoint(x: 1050 + CGFloat(k) * 52, y: 860)); s.addLine(to: CGPoint(x: 1080 + CGFloat(k) * 52, y: 990)); c.stroke(s, rgb(1, 1, 1, 0.8), 8) } }
    c.stroke(towel)
    let ball = CGPoint(x: 900, y: 905)
    c.shape(ellipse(ball, 36, 36), rgb(1, 1, 1))
    c.inside(ellipse(ball, 36, 36)) {
        for (k, col) in [(0, (0.95, 0.3, 0.3)), (1, (0.3, 0.55, 1)), (2, (1, 0.82, 0.25))] as [(Int, (Double, Double, Double))] {
            let a = CGFloat(k) * 2.1
            c.fill(polygon([ball, CGPoint(x: ball.x + cos(a) * 60, y: ball.y + sin(a) * 60), CGPoint(x: ball.x + cos(a + 0.9) * 60, y: ball.y + sin(a + 0.9) * 60)]), rgb(col.0, col.1, col.2))
        }
        c.fill(ellipse(CGPoint(x: ball.x - 12, y: ball.y - 12), 9, 7), rgb(1, 1, 1, 0.6))
    }
    c.stroke(ellipse(ball, 36, 36), ink, 3)
    // starfish and shells
    let star = polygon((0..<10).map { i -> CGPoint in let a = -CGFloat.pi / 2 + CGFloat(i) * .pi / 5, r: CGFloat = i % 2 == 0 ? 22 : 9; return CGPoint(x: 640 + cos(a) * r, y: 950 + sin(a) * r) })
    c.shape(star, rgb(1, 0.55, 0.35))
    c.shape(ellipse(CGPoint(x: 760, y: 960), 14, 10), rgb(1, 0.85, 0.8), outline: 2.4)
    c.save("summer.jpg", to: folder)
}

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Sources/Resources/Wallpapers/animated")
try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
let only = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
let scenes: [(String, (URL) -> Void)] = [("christmas", christmas), ("rain", rain), ("newYear", newYear), ("easter", easter),
                                         ("valentine", valentine), ("halloween", halloween), ("thanksgiving", thanksgiving),
                                         ("stPatrick", stPatrick), ("summer", summer)]
for (name, draw) in scenes where only == nil || only == name { draw(folder) }
