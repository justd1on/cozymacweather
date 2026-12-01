import AppKit
import QuartzCore

// In the Rain theme the desktop widgets slowly rust: after a while in the rain, orange-brown corrosion creeps in from
// their corners and edges, with streaks running down from the top where the water stands. A click on a rusty
// widget scrubs some of it off (the click still reaches the widget). When the rain stops it's gone.

@MainActor
final class Rust {
    private struct Patch {
        let layer: CALayer          // the rust picture over the widget
        let mask: CAShapeLayer      // where it has crept so far
        let seeds: [(p: CGPoint, r: CGFloat, start: CGFloat)]
        var progress: CGFloat       // 0 clean … 1 as rusty as it gets
        var startAt: CFTimeInterval // when it begins to rust
        var size: CGSize
    }

    private let parent: CALayer
    private var screen: CGRect
    private var patches: [CGWindowID: Patch] = [:]
    private var last: CFTimeInterval = 0
    private var clickMonitor: Any?

    init(parent: CALayer, screen: CGRect) {
        self.parent = parent
        self.screen = screen
    }

    deinit {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    }

    /// Seconds of rain until a widget is fully rusty.
    private static var fullAfter: CGFloat {
        #if DEBUG
        if CommandLine.arguments.contains("--rust-now") { return 12 } // dev aid
        #endif
        return 300
    }

    /// Once a frame: rusts the widgets on this display a little more (or clears it all away when off).
    func update(widgets: [TrackedWindow], time: CFTimeInterval, enabled: Bool) {
        let dt = CGFloat(last == 0 ? 0 : min(time - last, 0.5))
        last = time
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard enabled else {
            for id in patches.keys { remove(id) }
            return
        }
        let mine = widgets.filter { $0.isWidget && $0.frame.intersects(screen) }
        for w in mine {
            let f = w.frame.offsetBy(dx: -screen.minX, dy: -screen.minY)
            var patch = patches[w.id] ?? make(f.size, time: time)
            if patch.size != f.size { remove(w.id); patch = make(f.size, time: time) }
            patch.layer.frame = f
            if time >= patch.startAt { patch.progress = min(patch.progress + dt / Self.fullAfter, 1) }
            let path = Self.spread(patch.seeds, progress: patch.progress)
            patch.mask.path = path
            patch.mask.shadowPath = path
            patches[w.id] = patch
        }
        for id in patches.keys where !mine.contains(where: { $0.id == id }) { remove(id) }
        if clickMonitor == nil, !patches.isEmpty {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                let p = NSEvent.mouseLocation
                MainActor.assumeIsolated { self?.scrub(at: p) }
            }
        }
    }

    private func remove(_ id: CGWindowID) {
        patches[id]?.layer.removeFromSuperlayer()
        patches[id] = nil
    }

    private func make(_ size: CGSize, time: CFTimeInterval) -> Patch {
        let layer = CALayer()
        layer.frame = CGRect(origin: .zero, size: size)
        layer.contents = Self.texture(size: size, seed: UInt64(size.width * 31 + size.height))
        layer.contentsGravity = .resize
        let mask = CAShapeLayer()
        mask.frame = layer.bounds
        mask.shadowColor = .black; mask.shadowOpacity = 1; mask.shadowOffset = .zero; mask.shadowRadius = 5 // soft, eaten-in edges
        layer.mask = mask
        parent.insertSublayer(layer, at: 0)
        var rng = SystemRandomNumberGenerator()
        let seeds = Self.seeds(size, rng: &rng)
        #if DEBUG
        let wait: CFTimeInterval = CommandLine.arguments.contains("--rust-now") ? 0 : .random(in: 20...70)
        #else
        let wait: CFTimeInterval = .random(in: 20...70)
        #endif
        return Patch(layer: layer, mask: mask, seeds: seeds, progress: 0, startAt: time + wait, size: size)
    }

    /// Where rust starts: mostly the four corners and along the top (where water stands), some along the sides.
    private static func seeds(_ s: CGSize, rng: inout SystemRandomNumberGenerator) -> [(p: CGPoint, r: CGFloat, start: CGFloat)] {
        let m = min(s.width, s.height)
        var out: [(CGPoint, CGFloat, CGFloat)] = []
        // Each patch is a cluster of small round bites around its centre, so it spreads raggedly, not as a disc.
        func cluster(_ c: CGPoint, _ r: CGFloat, _ start: CGFloat, _ bites: Int) {
            out.append((c, r * 0.7, start))
            for _ in 0..<bites {
                let a = CGFloat.random(in: 0...(2 * .pi), using: &rng), d = r * .random(in: 0.3...0.85, using: &rng)
                out.append((CGPoint(x: c.x + cos(a) * d, y: c.y + sin(a) * d), r * .random(in: 0.2...0.45, using: &rng),
                            min(start + .random(in: 0...0.25, using: &rng), 0.97)))
            }
        }
        for c in [CGPoint(x: 0, y: 0), CGPoint(x: s.width, y: 0), CGPoint(x: 0, y: s.height), CGPoint(x: s.width, y: s.height)] {
            cluster(c, m * .random(in: 0.2...0.3, using: &rng), .random(in: 0...0.25, using: &rng), 7)
        }
        for _ in 0..<Int(s.width / 30) { // along the top (where the water stands) and the bottom
            let top = Bool.random(using: &rng) || Bool.random(using: &rng)
            cluster(CGPoint(x: .random(in: 0...s.width, using: &rng), y: top ? s.height : 0), m * .random(in: 0.06...0.15, using: &rng),
                    .random(in: 0.1...0.8, using: &rng), 4)
        }
        for _ in 0..<Int(s.height / 34) { // the sides
            cluster(CGPoint(x: Bool.random(using: &rng) ? 0 : s.width, y: .random(in: 0...s.height, using: &rng)),
                    m * .random(in: 0.05...0.13, using: &rng), .random(in: 0.2...0.9, using: &rng), 4)
        }
        for _ in 0..<3 { // and a few spots in from the edge, late
            cluster(CGPoint(x: .random(in: 0.15...0.85, using: &rng) * s.width, y: .random(in: 0.15...0.85, using: &rng) * s.height),
                    m * .random(in: 0.03...0.06, using: &rng), .random(in: 0.6...0.95, using: &rng), 3)
        }
        return out
    }

    private static func spread(_ seeds: [(p: CGPoint, r: CGFloat, start: CGFloat)], progress: CGFloat) -> CGPath {
        let path = CGMutablePath()
        for s in seeds where progress > s.start {
            let u = min((progress - s.start) / max(1 - s.start, 0.05), 1)
            let r = s.r * (1 - pow(1 - u, 2))
            path.addEllipse(in: CGRect(x: s.p.x - r, y: s.p.y - r, width: 2 * r, height: 2 * r))
        }
        return path
    }

    /// A click on a rusty widget scrubs some of the rust off.
    private func scrub(at global: CGPoint) {
        guard let (id, patch) = patches.first(where: { $0.value.progress > 0.05 && $0.value.layer.frame.offsetBy(dx: screen.minX, dy: screen.minY).contains(global) })
        else { return }
        var p = patch
        p.progress = max(p.progress - 0.3, 0)
        p.startAt = CACurrentMediaTime() + 8
        patches[id] = p
        Sound.play(.scrub, volume: 0.6)
        let shine = CABasicAnimation(keyPath: "opacity")
        shine.fromValue = 0.4; shine.toValue = 1; shine.duration = 0.35
        p.layer.add(shine, forKey: "scrub")
    }

    /// The rust: blotches of orange and brown, pitted, with streaks running down from the top; clipped to the
    /// widget's rounded corners.
    static func texture(size: CGSize, seed: UInt64) -> CGImage? {
        let k: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: k, y: k)
        let bounds = CGRect(origin: .zero, size: size)
        ctx.addPath(CGPath(roundedRect: bounds, cornerWidth: 22, cornerHeight: 22, transform: nil))
        ctx.clip()
        var rng = SeededRandom(state: seed &* 0x9E37_79B9_7F4A_7C15 | 1)
        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
        let tones = [color(0.55, 0.22, 0.07, 1), color(0.72, 0.33, 0.1, 1), color(0.83, 0.45, 0.16, 1), color(0.42, 0.17, 0.07, 1),
                     color(0.9, 0.56, 0.24, 1)]
        ctx.setFillColor(color(0.6, 0.27, 0.09, 0.72))
        ctx.fill(bounds)
        let area = size.width * size.height
        for _ in 0..<Int(area / 14) { // mottling: lots of small, faint flecks
            let r = CGFloat(Double.random(in: 1.2...4.5, using: &rng))
            let c = CGPoint(x: CGFloat(Double.random(in: 0...1, using: &rng)) * size.width, y: CGFloat(Double.random(in: 0...1, using: &rng)) * size.height)
            let tone = tones[Int(Double.random(in: 0...4.99, using: &rng))]
            ctx.setFillColor(tone.copy(alpha: CGFloat(Double.random(in: 0.12...0.4, using: &rng)))!)
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r * 0.8, width: 2 * r, height: 1.6 * r))
        }
        for _ in 0..<Int(area / 30) { // pitting
            let r = CGFloat(Double.random(in: 0.4...1.4, using: &rng))
            let c = CGPoint(x: CGFloat(Double.random(in: 0...1, using: &rng)) * size.width, y: CGFloat(Double.random(in: 0...1, using: &rng)) * size.height)
            ctx.setFillColor(Double.random(in: 0...1, using: &rng) < 0.6 ? color(0.3, 0.12, 0.05, 0.8) : color(0.98, 0.7, 0.38, 0.7))
            ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        }
        ctx.setLineCap(.round)
        for _ in 0..<Int(size.width / 7) { // streaks down from the top
            let x = CGFloat(Double.random(in: 0...1, using: &rng)) * size.width
            let len = CGFloat(Double.random(in: 0.15...0.7, using: &rng)) * size.height
            let w = CGFloat(Double.random(in: 0.8...2.6, using: &rng))
            let steps = 12
            for s in 0..<steps {
                let a = CGFloat(s) / CGFloat(steps), b = CGFloat(s + 1) / CGFloat(steps)
                ctx.setStrokeColor(color(0.38, 0.15, 0.06, 0.55 * (1 - a)))
                ctx.setLineWidth(w * (1 - a * 0.5))
                ctx.move(to: CGPoint(x: x + sin(a * 5) * 1.2, y: size.height - len * a))
                ctx.addLine(to: CGPoint(x: x + sin(b * 5) * 1.2, y: size.height - len * b))
                ctx.strokePath()
            }
        }
        return ctx.makeImage()
    }
}
