import AppKit
import QuartzCore

// Easter: grass sprouts along the tops of windows, widgets and the Dock — short at first, growing over a couple of
// minutes into a thick fringe, with flowers popping up in it (daisies, tulips, crocuses). Brush the pointer through
// it and it ruffles. It's drawn with whatever it grows on, so windows in front hide it like everything else.

@MainActor
final class Meadow {
    private struct Strip {
        var segments: [CALayer] = []
        var flowers: [(layer: CALayer, at: CGFloat, shown: Bool)] = []
        var progress: CGFloat = 0
        var startAt: CFTimeInterval
        var width: CGFloat = 0
    }

    private var strips: [String: Strip] = [:]
    private var last: CFTimeInterval = 0
    private var lastPointer: CGPoint?
    private let screen: CGRect
    private let host: (WorldSurface) -> CALayer

    init(screen: CGRect, host: @escaping (WorldSurface) -> CALayer) {
        self.screen = screen
        self.host = host
    }

    static let segment: CGFloat = 46

    private static var growTime: CGFloat {
        #if DEBUG
        if CommandLine.arguments.contains("--grass-now") { return 8 } // dev aid
        #endif
        return 150
    }

    private static func key(_ s: WorldSurface) -> String? {
        switch s.kind {
        case .dock: "dock"
        case .window(let w), .widget(let w): "w\(w.id)"
        default: nil // not the bottom of the screen, nor islands (they have their own grass)
        }
    }

    func update(surfaces: [WorldSurface], time: CFTimeInterval, enabled: Bool) {
        let dt = CGFloat(last == 0 ? 0 : min(time - last, 0.5))
        last = time
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard enabled else {
            for k in strips.keys { remove(k) }
            return
        }
        let pointer: CGPoint = {
            let m = NSEvent.mouseLocation
            return CGPoint(x: m.x - screen.minX, y: m.y - screen.minY)
        }()
        let moved = lastPointer.map { hypot(pointer.x - $0.x, pointer.y - $0.y) } ?? 0
        let dx = pointer.x - (lastPointer?.x ?? pointer.x)
        lastPointer = pointer
        var seen = Set<String>()
        for s in surfaces {
            guard let key = Self.key(s) else { continue }
            let width = s.to.x - s.from.x
            guard width > 30 else { continue }
            seen.insert(key)
            var strip = strips[key] ?? Strip(startAt: time + .random(in: 0...6))
            let parent = host(s)
            let tall: CGFloat = { if case .dock = s.kind { return 20 } else { return 15 } }()
            let n = max(Int((width / Self.segment).rounded(.up)), 1)
            if strip.segments.count != n || abs(strip.width - width) > 1 { rebuild(&strip, count: n, width: width, height: tall, key: key) }
            if time >= strip.startAt { strip.progress = min(strip.progress + dt / Self.growTime, 1) }
            let grow = 0.08 + 0.92 * (1 - pow(1 - strip.progress, 2))
            let w = width / CGFloat(n)
            for (i, seg) in strip.segments.enumerated() {
                if seg.superlayer !== parent { parent.addSublayer(seg) }
                let x = s.from.x + w * (CGFloat(i) + 0.5)
                seg.bounds = CGRect(x: 0, y: 0, width: w + 2, height: tall)
                seg.position = CGPoint(x: x, y: s.y(at: x) - 1.5)
                seg.setAffineTransform(CGAffineTransform(scaleX: 1, y: grow))
                // ruffled by the pointer brushing through
                if moved > 2.5, abs(pointer.x - x) < w * 0.7, pointer.y > seg.position.y - 6, pointer.y < seg.position.y + tall + 10,
                   seg.animation(forKey: "ruffle") == nil {
                    let lean = (dx > 0 ? 1 : -1) * min(moved / 30, 1) * 0.5
                    let ruffle = CAKeyframeAnimation(keyPath: "transform")
                    ruffle.values = [0, lean, -lean * 0.5, lean * 0.2, 0].map { shear in
                        var t = CATransform3DMakeScale(1, grow, 1); t.m21 = shear; return NSValue(caTransform3D: t)
                    }
                    ruffle.duration = 0.7
                    seg.add(ruffle, forKey: "ruffle")
                }
            }
            for k in strip.flowers.indices {
                let f = strip.flowers[k]
                if f.layer.superlayer !== parent { parent.addSublayer(f.layer) }
                let x = s.from.x + width * f.at
                f.layer.position = CGPoint(x: x, y: s.y(at: x) - 1)
                let due = strip.progress > 0.35 + f.at.truncatingRemainder(dividingBy: 0.37) * 1.6
                if due, !f.shown { // pops up
                    strip.flowers[k].shown = true
                    f.layer.isHidden = false
                    let pop = CAKeyframeAnimation(keyPath: "transform.scale")
                    pop.values = [0.1, 1.25, 0.9, 1]; pop.duration = 0.5
                    f.layer.add(pop, forKey: "pop")
                }
            }
            strips[key] = strip
        }
        for k in strips.keys where !seen.contains(k) { remove(k) }
    }

    private func remove(_ key: String) {
        strips[key]?.segments.forEach { $0.removeFromSuperlayer() }
        strips[key]?.flowers.forEach { $0.layer.removeFromSuperlayer() }
        strips[key] = nil
    }

    private func rebuild(_ strip: inout Strip, count: Int, width: CGFloat, height: CGFloat, key: String) {
        strip.segments.forEach { $0.removeFromSuperlayer() }
        strip.flowers.forEach { $0.layer.removeFromSuperlayer() }
        var rng = SeededRandom(state: UInt64(abs(key.hashValue)) | 1)
        strip.segments = (0..<count).map { i in
            let l = CALayer()
            l.contents = Self.tiles[(i + Int(rng.next() % 3)) % Self.tiles.count]
            l.contentsGravity = .resize
            l.anchorPoint = CGPoint(x: 0.5, y: 0)
            return l
        }
        let flowers = Int(width / 38)
        strip.flowers = (0..<flowers).map { _ in
            let l = CALayer()
            let image = Self.flowerImages[Int(rng.next() % UInt64(Self.flowerImages.count))]
            l.contents = image
            l.bounds = CGRect(x: 0, y: 0, width: 9, height: 15)
            l.anchorPoint = CGPoint(x: 0.5, y: 0)
            l.isHidden = true
            return l
        }.enumerated().map { (i, l) in (l, (CGFloat(i) + 0.2 + CGFloat(Double.random(in: 0...0.6, using: &rng))) / CGFloat(flowers), false) }
        strip.width = width
    }

    // MARK: Pictures

    /// Tufts of grass, 46 × 20 pt: blades in a few greens, the darker ones behind, an ink line at the roots.
    private static let tiles: [CGImage] = (0..<4).map { grassTile(seed: UInt64($0) * 7919 + 3) }

    private static func grassTile(seed: UInt64) -> CGImage {
        let w: CGFloat = 46, h: CGFloat = 20, k: CGFloat = 3
        let ctx = CGContext(data: nil, width: Int(w * k), height: Int(h * k), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: k, y: k)
        var rng = SeededRandom(state: seed | 1)
        let greens = [CGColor(srgbRed: 0.27, green: 0.56, blue: 0.24, alpha: 1), CGColor(srgbRed: 0.38, green: 0.7, blue: 0.3, alpha: 1),
                      CGColor(srgbRed: 0.5, green: 0.8, blue: 0.36, alpha: 1), CGColor(srgbRed: 0.62, green: 0.86, blue: 0.42, alpha: 1)]
        for layer in 0..<4 { // back (dark) to front (light)
            for _ in 0..<14 {
                let x = CGFloat(Double.random(in: -2...48, using: &rng))
                let tall = h * CGFloat(Double.random(in: 0.45...1, using: &rng)) * (1 - CGFloat(layer) * 0.12)
                let bend = CGFloat(Double.random(in: -5...5, using: &rng))
                let base = CGFloat(Double.random(in: 1.4...2.6, using: &rng))
                let p = CGMutablePath()
                p.move(to: CGPoint(x: x - base, y: 0))
                p.addQuadCurve(to: CGPoint(x: x + bend, y: tall), control: CGPoint(x: x - base * 0.3, y: tall * 0.6))
                p.addQuadCurve(to: CGPoint(x: x + base, y: 0), control: CGPoint(x: x + base * 0.3 + bend * 0.3, y: tall * 0.5))
                p.closeSubpath()
                ctx.addPath(p); ctx.setFillColor(greens[layer]); ctx.fillPath()
                ctx.addPath(p); ctx.setStrokeColor(CGColor(srgbRed: 0.12, green: 0.25, blue: 0.12, alpha: 0.5)); ctx.setLineWidth(0.4); ctx.strokePath()
            }
        }
        ctx.setFillColor(CGColor(srgbRed: 0.2, green: 0.4, blue: 0.18, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: 1.6))
        return ctx.makeImage()!
    }

    /// Little flowers on stems, 9 × 15 pt: a daisy, tulips, a crocus, a buttercup.
    private static let flowerImages: [CGImage] = {
        let ink = CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 1)
        func draw(_ body: (CGContext) -> Void) -> CGImage {
            let k: CGFloat = 4
            let ctx = CGContext(data: nil, width: Int(9 * k), height: Int(15 * k), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.scaleBy(x: k, y: k)
            ctx.setStrokeColor(CGColor(srgbRed: 0.25, green: 0.55, blue: 0.22, alpha: 1)); ctx.setLineWidth(1.1)
            ctx.move(to: CGPoint(x: 4.5, y: 0)); ctx.addLine(to: CGPoint(x: 4.5, y: 10)); ctx.strokePath()
            body(ctx)
            return ctx.makeImage()!
        }
        func daisy(_ petal: CGColor, _ heart: CGColor) -> CGImage {
            draw { ctx in
                for k in 0..<8 {
                    let a = CGFloat(k) / 8 * 2 * .pi
                    let c = CGPoint(x: 4.5 + cos(a) * 2.4, y: 11.5 + sin(a) * 2.4)
                    ctx.setFillColor(petal); ctx.fillEllipse(in: CGRect(x: c.x - 1.4, y: c.y - 1.4, width: 2.8, height: 2.8))
                }
                ctx.setFillColor(heart); ctx.fillEllipse(in: CGRect(x: 3, y: 10, width: 3, height: 3))
                ctx.setStrokeColor(ink); ctx.setLineWidth(0.4); ctx.strokeEllipse(in: CGRect(x: 3, y: 10, width: 3, height: 3))
            }
        }
        func tulip(_ c: CGColor) -> CGImage {
            draw { ctx in
                let p = CGMutablePath()
                p.move(to: CGPoint(x: 2, y: 13.8)); p.addLine(to: CGPoint(x: 3.2, y: 12.2)); p.addLine(to: CGPoint(x: 4.5, y: 14))
                p.addLine(to: CGPoint(x: 5.8, y: 12.2)); p.addLine(to: CGPoint(x: 7, y: 13.8))
                p.addQuadCurve(to: CGPoint(x: 2, y: 13.8), control: CGPoint(x: 4.5, y: 6.5))
                ctx.addPath(p); ctx.setFillColor(c); ctx.fillPath()
                ctx.addPath(p); ctx.setStrokeColor(ink); ctx.setLineWidth(0.5); ctx.strokePath()
            }
        }
        func c(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: 1) }
        return [daisy(c(1, 1, 1), c(1, 0.82, 0.2)), tulip(c(0.95, 0.32, 0.42)), tulip(c(1, 0.84, 0.25)), daisy(c(0.72, 0.6, 0.95), c(1, 0.9, 0.4)),
                tulip(c(0.97, 0.56, 0.75)), daisy(c(1, 0.86, 0.3), c(0.95, 0.55, 0.15))]
    }()
}
