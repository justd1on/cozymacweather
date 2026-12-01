import AppKit
import QuartzCore

// Now and then a file or folder on the desktop freezes over: frost creeps in from the edges until the icon sits
// under a crust of ice with icicles hanging from it. A click cracks the ice, a second one shatters it; left alone it
// slowly melts. The ice is only a picture: clicks still reach the icon underneath.

@MainActor
final class Frost {
    private struct Ice {
        let name: String
        let layer: CALayer          // the ice (texture + cracks), positioned over the item
        let mask: CAShapeLayer      // frost creeping in from the edges
        let cracks: CALayer
        var frozenAt: CFTimeInterval
        var meltAt: CFTimeInterval
        var hits = 0
        var gone = false
    }

    private let parent: CALayer
    private var ice: [String: Ice] = [:]
    private var nextFreeze: CFTimeInterval = 0
    private var clickMonitor: Any?
    private var screen: CGRect

    init(parent: CALayer, screen: CGRect) {
        self.parent = parent
        self.screen = screen
    }

    #if DEBUG
    static var hitsRequested = 0 // dev aid: clicks on the ice, as if the user made them
    #endif

    /// Once a frame: freezes something now and then, grows the frost, melts old ice.
    func update(icons: [DesktopIcon], time: CFTimeInterval, enabled: Bool) {
        #if DEBUG
        if Self.hitsRequested > 0, ice.values.contains(where: { !$0.gone }) { Self.hitsRequested -= 1; debugHit() }
        #endif
        let mine = icons.filter { $0.frame.intersects(screen) }
        if nextFreeze == 0, !mine.isEmpty { // (the icons arrive a moment after launch)
            nextFreeze = time + .random(in: 25...60)
            #if DEBUG
            if CommandLine.arguments.contains("--freeze-now") { nextFreeze = time } // dev aid
            #endif
        }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if !enabled { for name in ice.keys { thaw(name, quickly: true) } ; return }
        #if DEBUG
        let burst = CommandLine.arguments.contains("--freeze-now") ? 3 : 1
        #else
        let burst = 1
        #endif
        if nextFreeze > 0, time >= nextFreeze, !mine.isEmpty, ice.values.filter({ !$0.gone }).count < 3 {
            for icon in mine.filter({ ice[$0.name] == nil }).shuffled().prefix(burst) { freeze(icon, time: time) }
            nextFreeze = time + .random(in: 90...240)
        }
        for (name, var item) in ice where !item.gone {
            guard let icon = mine.first(where: { $0.name == name }) else { thaw(name, quickly: true); continue } // moved away / deleted
            item.layer.position = CGPoint(x: icon.frame.midX - screen.minX, y: icon.frame.midY - screen.minY)
            // Frost creeps in from the edges over five seconds.
            let grow = min(max((time - item.frozenAt) / 5, 0), 1)
            let b = item.layer.bounds
            let inset = (1 - grow) * min(b.width, b.height) * 0.5
            let path = CGMutablePath()
            path.addRect(b.insetBy(dx: -20, dy: -20))
            if inset > 0.5 { path.addRoundedRect(in: b.insetBy(dx: inset, dy: inset), cornerWidth: 6, cornerHeight: 6) }
            item.mask.path = path
            ice[name] = item
            if time >= item.meltAt { thaw(name, quickly: false) }
        }
        if clickMonitor == nil, ice.values.contains(where: { !$0.gone }) { watchClicks() }
    }

    /// Clicks on the desktop go to Finder (our layers let them through); a global monitor sees them too.
    private func watchClicks() {
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            let p = NSEvent.mouseLocation
            MainActor.assumeIsolated { self?.hit(at: p) }
        }
    }

    deinit {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    }

    /// A click on frozen ice cracks it; the second one shatters it.
    func hit(at global: CGPoint) {
        guard let found = ice.first(where: { !$0.value.gone && $0.value.layer.frame.offsetBy(dx: screen.minX, dy: screen.minY).contains(global) }) else { return }
        let name = found.key
        var item = found.value
        item.hits += 1
        let local = item.layer.convert(CGPoint(x: global.x - screen.minX, y: global.y - screen.minY), from: parent)
        if item.hits == 1 {
            item.cracks.contents = Self.cracks(size: item.layer.bounds.size, from: local)
            item.cracks.isHidden = false
            Sound.play(.iceCrack, volume: 0.8)
            ice[name] = item
        } else {
            ice[name] = item
            shatter(name, from: local)
        }
    }

    #if DEBUG
    /// Dev aid: crack (or shatter) the first frozen item, as a click would.
    func debugHit() {
        let live = ice.values.filter { !$0.gone }.sorted { ($0.hits, $0.name) > ($1.hits, $1.name) } // the cracked one first
        guard let item = live.first else { return }
        let f = item.layer.frame.offsetBy(dx: screen.minX, dy: screen.minY)
        hit(at: CGPoint(x: f.midX + 6, y: f.midY + 10))
    }
    #endif

    private func freeze(_ icon: DesktopIcon, time: CFTimeInterval) {
        Sound.play(.frost, volume: 0.35, minGap: 1)
        let size = CGSize(width: icon.frame.width, height: icon.frame.height)
        let layer = CALayer()
        layer.bounds = CGRect(origin: .zero, size: CGSize(width: size.width, height: size.height + Self.icicles))
        layer.anchorPoint = CGPoint(x: 0.5, y: (size.height / 2 + Self.icicles) / (size.height + Self.icicles))
        layer.contents = Self.texture(size: size, seed: UInt64(abs(icon.name.hashValue)))
        layer.contentsGravity = .resize
        layer.contentsScale = 2
        let mask = CAShapeLayer()
        mask.frame = layer.bounds
        mask.fillRule = .evenOdd
        layer.mask = mask
        let cracks = CALayer()
        cracks.frame = layer.bounds
        cracks.contentsGravity = .resize
        cracks.isHidden = true
        layer.addSublayer(cracks)
        layer.position = CGPoint(x: icon.frame.midX - screen.minX, y: icon.frame.midY - screen.minY)
        parent.insertSublayer(layer, at: 0) // under the world's things (a lamp hangs in front of a frozen folder)
        ice[icon.name] = Ice(name: icon.name, layer: layer, mask: mask, cracks: cracks, frozenAt: time,
                             meltAt: time + .random(in: 180...360))
    }

    /// Melts away (drips run off it), or vanishes at once when its icon has gone.
    private func thaw(_ name: String, quickly: Bool) {
        guard var item = ice[name], !item.gone else { return }
        item.gone = true
        ice[name] = item
        let layer = item.layer
        if quickly { layer.removeFromSuperlayer(); ice[name] = nil; return }
        for k in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6 + Double(k) * 1.1) { Sound.play(.drip, volume: 0.3) } }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.duration = 4
        fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "melt")
        for k in 0..<6 { // drops running off the icicles
            let drop = CALayer()
            drop.bounds = CGRect(x: 0, y: 0, width: 2.2, height: 3.2)
            drop.cornerRadius = 1.1
            drop.backgroundColor = CGColor(srgbRed: 0.72, green: 0.86, blue: 1, alpha: 0.9)
            drop.position = CGPoint(x: layer.frame.minX + layer.frame.width * (0.15 + 0.14 * CGFloat(k)), y: layer.frame.minY + 4)
            let fall = CABasicAnimation(keyPath: "position.y")
            fall.toValue = drop.position.y - 60
            fall.duration = Double((2 * 60 / Physics.g).squareRoot()) // a 60 pt drop under the world's gravity
            fall.beginTime = CACurrentMediaTime() + Double(k) * 0.55 + .random(in: 0...0.3)
            fall.timingFunction = CAMediaTimingFunction(controlPoints: 0.33, 0, 0.67, 0.33) // uniformly accelerating (t²)
            fall.fillMode = .both
            let vanish = CABasicAnimation(keyPath: "opacity")
            vanish.fromValue = 0.9; vanish.toValue = 0; vanish.duration = fall.duration; vanish.beginTime = fall.beginTime; vanish.fillMode = .both
            drop.add(fall, forKey: "fall"); drop.add(vanish, forKey: "vanish")
            parent.addSublayer(drop)
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { drop.removeFromSuperlayer() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
            layer.removeFromSuperlayer()
            self?.ice[name] = nil
        }
    }

    /// The ice breaks into shards that tumble down and fade.
    private func shatter(_ name: String, from point: CGPoint) {
        Sound.play(.iceShatter, volume: 0.8)
        guard var item = ice[name] else { return }
        item.gone = true
        ice[name] = item
        let layer = item.layer
        let f = layer.frame
        layer.removeFromSuperlayer()
        for _ in 0..<16 {
            let shard = CAShapeLayer()
            let s = CGFloat.random(in: 5...12)
            let path = CGMutablePath()
            path.move(to: .zero); path.addLine(to: CGPoint(x: s, y: s * .random(in: 0.2...0.5)))
            path.addLine(to: CGPoint(x: s * .random(in: 0.2...0.6), y: s)); path.closeSubpath()
            shard.path = path
            shard.fillColor = CGColor(srgbRed: 0.85, green: 0.94, blue: 1, alpha: 0.85)
            shard.strokeColor = CGColor(srgbRed: 0.6, green: 0.78, blue: 0.95, alpha: 1)
            shard.lineWidth = 0.6
            shard.bounds = CGRect(x: 0, y: 0, width: s, height: s)
            let start = CGPoint(x: f.minX + .random(in: 0...f.width), y: f.minY + Self.icicles + .random(in: 0...(f.height - Self.icicles)))
            shard.position = start
            // Thrown out from the click and up a little, then a true ballistic fall under the world's gravity:
            // sampled from the equations of motion, played back at constant speed (fastest as it breaks off).
            let v0 = SIMD2<Float>(Float(start.x - (f.minX + point.x)) * 4 + .random(in: -60...60), .random(in: 60...200))
            let g = Physics.g, rise = v0.y / g
            let total = rise + (2 * (v0.y * v0.y / (2 * g) + .random(in: 120...200)) / g).squareRoot()
            let steps = 12
            let points = (0...steps).map { i -> NSValue in
                let t = total * Float(i) / Float(steps)
                return NSValue(point: CGPoint(x: start.x + CGFloat(v0.x * t), y: start.y + CGFloat(v0.y * t - 0.5 * g * t * t)))
            }
            let fly = CAKeyframeAnimation(keyPath: "position")
            fly.values = points; fly.duration = Double(total)
            fly.calculationMode = .cubic
            fly.fillMode = .forwards; fly.isRemovedOnCompletion = false
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.toValue = CGFloat.random(in: -8...8); spin.duration = fly.duration
            spin.fillMode = .forwards; spin.isRemovedOnCompletion = false
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1; fade.toValue = 0; fade.duration = fly.duration
            fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
            shard.add(fly, forKey: "fly"); shard.add(spin, forKey: "spin"); shard.add(fade, forKey: "fade")
            parent.addSublayer(shard)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) { shard.removeFromSuperlayer() }
        }
        ice[name] = nil
    }

    // MARK: - Pictures

    /// Room under the item for the icicles.
    static let icicles: CGFloat = 12
    private static var textures: [String: CGImage] = [:]

    /// A crust of ice: pale blue and see-through in the middle, thick and white at the edges, frost ferns growing in,
    /// a glint of light across it, a few sparkles and icicles along the bottom.
    static func texture(size: CGSize, seed: UInt64) -> CGImage? {
        let key = "\(Int(size.width))x\(Int(size.height))-\(seed % 997)"
        if let t = textures[key] { return t }
        var rng = SplitMix(seed: seed)
        func r(_ a: CGFloat, _ b: CGFloat) -> CGFloat { a + (b - a) * CGFloat(rng.next() % 10_000) / 10_000 }
        let k: CGFloat = 2
        let W = size.width, H = size.height + icicles
        guard let ctx = CGContext(data: nil, width: Int(W * k), height: Int(H * k), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: k, y: k)
        let body = CGRect(x: 2, y: icicles, width: W - 4, height: size.height - 2)
        let shape = CGPath(roundedRect: body, cornerWidth: 12, cornerHeight: 12, transform: nil)
        // Icicles first, so the crust overlaps their roots.
        let ice = CGColor(srgbRed: 0.86, green: 0.94, blue: 1, alpha: 0.9)
        let edge = CGColor(srgbRed: 0.58, green: 0.76, blue: 0.94, alpha: 0.95)
        var x = body.minX + r(6, 12)
        while x < body.maxX - 8 {
            let w = r(4, 7), len = r(5, icicles + 2)
            let tip = CGMutablePath()
            tip.move(to: CGPoint(x: x - w / 2, y: body.minY + 3))
            tip.addQuadCurve(to: CGPoint(x: x + r(-0.8, 0.8), y: body.minY + 3 - len), control: CGPoint(x: x - w * 0.3, y: body.minY - len * 0.4))
            tip.addQuadCurve(to: CGPoint(x: x + w / 2, y: body.minY + 3), control: CGPoint(x: x + w * 0.3, y: body.minY - len * 0.4))
            tip.closeSubpath()
            ctx.addPath(tip); ctx.setFillColor(ice); ctx.fillPath()
            ctx.addPath(tip); ctx.setStrokeColor(edge); ctx.setLineWidth(0.6); ctx.strokePath()
            x += r(7, 13)
        }
        // The crust: clearer in the middle, frostier towards the rim.
        ctx.saveGState()
        ctx.addPath(shape); ctx.clip()
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let grad = CGGradient(colorsSpace: space, colors: [CGColor(srgbRed: 0.78, green: 0.9, blue: 1, alpha: 0.22),
                                                           CGColor(srgbRed: 0.86, green: 0.94, blue: 1, alpha: 0.42),
                                                           CGColor(srgbRed: 0.95, green: 0.98, blue: 1, alpha: 0.85)] as CFArray,
                              locations: [0, 0.6, 1])!
        let c = CGPoint(x: body.midX, y: body.midY)
        ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c, endRadius: max(body.width, body.height) * 0.62,
                               options: [.drawsAfterEndLocation])
        // Frost ferns growing in from the edges.
        func fern(_ p: CGPoint, _ angle: CGFloat, _ length: CGFloat, _ depth: Int) {
            guard depth > 0, length > 1.2 else { return }
            let end = CGPoint(x: p.x + cos(angle) * length, y: p.y + sin(angle) * length)
            ctx.move(to: p); ctx.addLine(to: end)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.32 + 0.12 * CGFloat(depth)))
            ctx.setLineWidth(0.35 + 0.22 * CGFloat(depth)); ctx.setLineCap(.round); ctx.strokePath()
            let steps = 3
            for i in 1...steps {
                let q = CGPoint(x: p.x + cos(angle) * length * CGFloat(i) / CGFloat(steps + 1),
                                y: p.y + sin(angle) * length * CGFloat(i) / CGFloat(steps + 1))
                fern(q, angle + r(0.8, 1.1), length * 0.42, depth - 1)
                fern(q, angle - r(0.8, 1.1), length * 0.42, depth - 1)
            }
        }
        for _ in 0..<9 {
            let side = Int(rng.next() % 4)
            let p: CGPoint, a: CGFloat
            switch side {
            case 0: p = CGPoint(x: r(body.minX, body.maxX), y: body.maxY); a = -.pi / 2
            case 1: p = CGPoint(x: r(body.minX, body.maxX), y: body.minY); a = .pi / 2
            case 2: p = CGPoint(x: body.minX, y: r(body.minY, body.maxY)); a = 0
            default: p = CGPoint(x: body.maxX, y: r(body.minY, body.maxY)); a = .pi
            }
            fern(p, a + r(-0.4, 0.4), r(10, min(body.width, body.height) * 0.38), 3)
        }
        // A glint of light across it.
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.22))
        let glint = CGMutablePath()
        glint.move(to: CGPoint(x: body.minX + body.width * 0.15, y: body.maxY))
        glint.addLine(to: CGPoint(x: body.minX + body.width * 0.38, y: body.maxY))
        glint.addLine(to: CGPoint(x: body.minX, y: body.maxY - body.height * 0.5))
        glint.addLine(to: CGPoint(x: body.minX, y: body.maxY - body.height * 0.2))
        glint.closeSubpath()
        ctx.addPath(glint); ctx.fillPath()
        ctx.restoreGState()
        // Rim: a cold blue line and a white inner edge.
        ctx.addPath(shape); ctx.setStrokeColor(edge); ctx.setLineWidth(1.1); ctx.strokePath()
        ctx.addPath(CGPath(roundedRect: body.insetBy(dx: 1.3, dy: 1.3), cornerWidth: 10.5, cornerHeight: 10.5, transform: nil))
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.75)); ctx.setLineWidth(0.7); ctx.strokePath()
        // Sparkles.
        for _ in 0..<5 {
            let p = CGPoint(x: r(body.minX + 6, body.maxX - 6), y: r(body.minY + 6, body.maxY - 6)), s = r(1.5, 3)
            ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.9)); ctx.setLineWidth(0.6)
            ctx.move(to: CGPoint(x: p.x - s, y: p.y)); ctx.addLine(to: CGPoint(x: p.x + s, y: p.y))
            ctx.move(to: CGPoint(x: p.x, y: p.y - s)); ctx.addLine(to: CGPoint(x: p.x, y: p.y + s)); ctx.strokePath()
        }
        let image = ctx.makeImage()
        textures[key] = image
        return image
    }

    /// Cracks running out from where it was hit.
    static func cracks(size: CGSize, from p: CGPoint) -> CGImage? {
        let k: CGFloat = 2
        guard let ctx = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: k, y: k)
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        for i in 0..<7 {
            let a = CGFloat(i) / 7 * .pi * 2 + .random(in: -0.3...0.3)
            var q = p
            let path = CGMutablePath(); path.move(to: q)
            for _ in 0..<5 {
                let step = CGFloat.random(in: 5...11), turn = a + .random(in: -0.6...0.6)
                q = CGPoint(x: q.x + cos(turn) * step, y: q.y + sin(turn) * step)
                path.addLine(to: q)
            }
            ctx.addPath(path); ctx.setStrokeColor(CGColor(srgbRed: 0.4, green: 0.58, blue: 0.8, alpha: 0.9)); ctx.setLineWidth(1.4); ctx.strokePath()
            ctx.addPath(path); ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95)); ctx.setLineWidth(0.6); ctx.strokePath()
        }
        return ctx.makeImage()
    }
}

/// A small seeded random generator: an icon always gets the same frost pattern.
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
