import AppKit
import QuartzCore

// Thunderstorms in the Rain theme. Now and then lightning forks down out of the sky onto something on the desktop —
// the top of a window or a widget, the Dock, a thing placed in the world — the desktop flashes, sparks fly where
// it hits, and the thunder follows a moment later (the longer the wait, the further away and quieter).
//
// And sometimes the storm has visitors: Zeus comes down on his cloud at the top of the screen and hurls a few
// bolts himself, then Poseidon rises out of the bottom of the screen on a wave, raises his trident and sends the
// water flying. Both can also be placed in Theme Studio — click them and they do it again.
//
// Everything is drawn in the world's sky (behind app windows, over the desktop).

@MainActor
final class Storm {
    private let sky: CALayer
    private let renderer: MetalRenderer
    private weak var characters: CharacterWindow?
    private let size: CGSize
    private let plays: Bool // this display makes the thunder (one display is enough)
    private var timer: Timer?
    private var nextStrike: CFTimeInterval = 0
    private var nextVisit: CFTimeInterval = 0
    private(set) var visiting = false

    init(sky: CALayer, renderer: MetalRenderer, characters: CharacterWindow, size: CGSize, plays: Bool) {
        self.sky = sky
        self.renderer = renderer
        self.characters = characters
        self.size = size
        self.plays = plays
    }

    /// On while it's raining (the Rain theme, not paused) and thunderstorms are wanted.
    func setEnabled(_ on: Bool) {
        if on, timer == nil {
            let now = CACurrentMediaTime()
            nextStrike = now + .random(in: 8...20)
            nextVisit = now + .random(in: 240...480)
            #if DEBUG
            if CommandLine.arguments.contains("--storm-now") { nextStrike = now + 1.5; nextVisit = now + 4 } // dev aid
            #endif
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on, let t = timer {
            t.invalidate()
            timer = nil
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        guard !visiting else { return }
        if now >= nextVisit, !CozyTV.quiet { // (lightning still strikes in a quiet Cozy TV video: it's the weather)
            nextVisit = now + .random(in: 420...900)
            nextStrike = now + 30
            visit()
        } else if now >= nextStrike {
            nextStrike = now + .random(in: 14...45)
            // Sometimes a double strike.
            strike()
            if Double.random(in: 0...1) < 0.3 { DispatchQueue.main.asyncAfter(deadline: .now() + .random(in: 0.5...1.2)) { [weak self] in self?.strike() } }
        }
    }

    // MARK: Lightning

    /// Somewhere lightning can hit: a point on a surface (window top, widget, Dock, the bottom of the screen) or
    /// the top of a thing placed in the world, and the thing (if any).
    private func target() -> (p: CGPoint, object: UUID?) {
        let layout = characters?.worldLayout
        let things = (layout?.placed ?? []).filter { !WorldArt.isIsland($0.object.kind) && WorldArt.personStyle($0.object.kind) == nil }
        if let thing = things.randomElement(), Double.random(in: 0...1) < 0.35 {
            let f = thing.frame
            return (CGPoint(x: f.midX, y: f.maxY - f.height * 0.08), thing.object.id)
        }
        let surfaces = (layout?.surfaces ?? []).filter { $0.from.y < size.height - 60 }
        if let s = surfaces.randomElement() { return (s.point(at: .random(in: 0.12...0.88)), nil) }
        return (CGPoint(x: .random(in: 0.1...0.9) * size.width, y: 0), nil)
    }

    /// A bolt from `from` (default: out of the top of the screen) onto `to` (default: somewhere it can hit).
    func strike(from: CGPoint? = nil, to: (p: CGPoint, object: UUID?)? = nil, thunder: Double? = nil) {
        let hit = to ?? target()
        let start = from ?? CGPoint(x: hit.p.x + .random(in: -180...180), y: size.height + 10)
        let main = Self.fork(from: start, to: hit.p, roughness: 0.22, depth: 7)
        var paths = [main]
        // a couple of branches off the main channel, petering out
        for _ in 0..<Int.random(in: 1...3) {
            let i = Int.random(in: main.count / 6...max(main.count / 6, main.count * 2 / 3))
            let a = main[i]
            let len = hypot(hit.p.x - start.x, hit.p.y - start.y) * .random(in: 0.15...0.32)
            let ang = atan2(hit.p.y - start.y, hit.p.x - start.x) + (Bool.random() ? 1 : -1) * .random(in: 0.35...0.8)
            paths.append(Self.fork(from: a, to: CGPoint(x: a.x + cos(ang) * len, y: a.y + sin(ang) * len), roughness: 0.28, depth: 5))
        }
        draw(paths)
        flash()
        impact(at: hit.p)
        if let id = hit.object { characters?.jiggle(id, .wiggle) }
        guard plays else { return }
        let delay = thunder ?? .random(in: 0.15...1.8)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            Sound.play(.thunder, volume: Float(1.0 - delay * 0.3), minGap: 0.4)
        }
    }

    /// A jagged channel: midpoint displacement, sideways to the line, halving each level.
    private static func fork(from a: CGPoint, to b: CGPoint, roughness: CGFloat, depth: Int) -> [CGPoint] {
        var points = [a, b]
        var amount = hypot(b.x - a.x, b.y - a.y) * roughness
        for _ in 0..<depth {
            var next: [CGPoint] = [points[0]]
            for i in 1..<points.count {
                let p = points[i - 1], q = points[i]
                let dx = q.x - p.x, dy = q.y - p.y, l = max(hypot(dx, dy), 0.001)
                let off = CGFloat.random(in: -amount...amount)
                next.append(CGPoint(x: (p.x + q.x) / 2 - dy / l * off, y: (p.y + q.y) / 2 + dx / l * off))
                next.append(q)
            }
            points = next
            amount *= 0.5
        }
        return points
    }

    private func draw(_ paths: [[CGPoint]]) {
        let holder = CALayer()
        holder.frame = sky.bounds
        for (k, points) in paths.enumerated() {
            let path = CGMutablePath()
            path.addLines(between: points)
            let main = k == 0
            let glow = CAShapeLayer()
            glow.path = path; glow.fillColor = nil; glow.lineJoin = .round; glow.lineCap = .round
            glow.strokeColor = CGColor(srgbRed: 0.62, green: 0.74, blue: 1, alpha: 0.55)
            glow.lineWidth = main ? 8 : 4
            glow.shadowColor = CGColor(srgbRed: 0.55, green: 0.7, blue: 1, alpha: 1)
            glow.shadowOpacity = 1; glow.shadowRadius = main ? 14 : 7; glow.shadowOffset = .zero
            let core = CAShapeLayer()
            core.path = path; core.fillColor = nil; core.lineJoin = .round; core.lineCap = .round
            core.strokeColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
            core.lineWidth = main ? 2.4 : 1.2
            holder.addSublayer(glow)
            holder.addSublayer(core)
        }
        sky.addSublayer(holder)
        holder.opacity = 0
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [0, 1, 0.15, 1, 0.3, 0.95, 0]
        blink.keyTimes = [0, 0.04, 0.14, 0.24, 0.38, 0.5, 1]
        blink.duration = 0.65
        #if DEBUG
        if CommandLine.arguments.contains("--slow-bolts") { blink.duration = 8 } // dev aid: long enough to capture
        #endif
        CATransaction.begin()
        CATransaction.setCompletionBlock { holder.removeFromSuperlayer() }
        holder.add(blink, forKey: "blink")
        CATransaction.commit()
    }

    /// The desktop lights up (windows stay as they are).
    private func flash() {
        let light = CALayer()
        light.frame = sky.bounds
        light.backgroundColor = CGColor(srgbRed: 0.86, green: 0.9, blue: 1, alpha: 1)
        light.opacity = 0
        sky.insertSublayer(light, at: 0)
        let blink = CAKeyframeAnimation(keyPath: "opacity")
        blink.values = [0, 0.34, 0.04, 0.24, 0]
        blink.keyTimes = [0, 0.06, 0.2, 0.32, 1]
        blink.duration = 0.6
        CATransaction.begin()
        CATransaction.setCompletionBlock { light.removeFromSuperlayer() }
        light.add(blink, forKey: "flash")
        CATransaction.commit()
    }

    /// Sparks and a splash where it hits, and a glow that fades.
    private func impact(at p: CGPoint) {
        let at = SIMD2(Float(p.x), Float(p.y))
        renderer.particles.fireworks.bang(at: at, size: 0.7, sound: false)
        for _ in 0..<26 {
            let a = Float.random(in: 0.2...(.pi - 0.2))
            renderer.particles.spray(.debris(.rain, at: at + [0, 2], velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 80...240), size: Float.random(in: 0.8...1.3)))
        }
        let glow = CAGradientLayer()
        glow.type = .radial
        glow.frame = CGRect(x: p.x - 40, y: p.y - 40, width: 80, height: 80)
        glow.colors = [CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.9), CGColor(srgbRed: 0.6, green: 0.75, blue: 1, alpha: 0.35),
                       CGColor(srgbRed: 0.6, green: 0.75, blue: 1, alpha: 0)]
        glow.locations = [0, 0.3, 1]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5); glow.endPoint = CGPoint(x: 1, y: 1)
        glow.opacity = 0
        sky.addSublayer(glow)
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0.5, 0]; fade.keyTimes = [0, 0.05, 0.3, 1]; fade.duration = 0.9
        CATransaction.begin()
        CATransaction.setCompletionBlock { glow.removeFromSuperlayer() }
        glow.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    // MARK: Visitors

    /// The storm's visit: Zeus comes down on his cloud and throws three bolts, then Poseidon rises on a wave.
    func visit() {
        guard !visiting else { return }
        visiting = true
        zeusVisit { [weak self] in
            self?.poseidonVisit { self?.visiting = false }
        }
    }

    private func sprite(_ path: String, height: CGFloat) -> CALayer? {
        guard let image = SpriteLibrary.image(path)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let layer = CALayer()
        layer.contents = image
        layer.contentsGravity = .resizeAspect
        layer.minificationFilter = .trilinear
        layer.bounds = CGRect(x: 0, y: 0, width: height * CGFloat(image.width) / CGFloat(image.height), height: height)
        return layer
    }

    private func move(_ layer: CALayer, to p: CGPoint, seconds: Double, ease: CAMediaTimingFunctionName = .easeInEaseOut) {
        let anim = CABasicAnimation(keyPath: "position")
        anim.fromValue = NSValue(point: layer.position)
        anim.toValue = NSValue(point: p)
        anim.duration = seconds
        anim.timingFunction = CAMediaTimingFunction(name: ease)
        layer.position = p
        layer.add(anim, forKey: "move")
    }

    /// Zeus's hand with the bolt, in the picture (fractions from its bottom-left).
    static let zeusHand = CGPoint(x: 0.74, y: 0.9)

    private func zeusVisit(done: @escaping () -> Void) {
        guard let zeus = sprite("rain/zeus", height: 150) else { done(); return }
        let x = size.width * .random(in: 0.22...0.78)
        let top = size.height - 40 // under the menu bar
        let rest = CGPoint(x: x, y: top - zeus.bounds.height / 2 - 20)
        zeus.position = CGPoint(x: x, y: size.height + zeus.bounds.height)
        sky.addSublayer(zeus)
        let float = CABasicAnimation(keyPath: "transform.translation.y")
        float.fromValue = -3; float.toValue = 3; float.duration = 1.6; float.autoreverses = true; float.repeatCount = .infinity; float.preferredFrameRateRange = .decor
        float.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        zeus.add(float, forKey: "float")
        move(zeus, to: rest, seconds: 2.2, ease: .easeOut)
        Sound.play(.thunder, volume: 0.5)
        for k in 0..<3 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3 + Double(k) * 2.2) { [weak self] in
                guard let self else { return }
                let f = zeus.frame
                let hand = CGPoint(x: f.minX + Self.zeusHand.x * f.width, y: f.minY + Self.zeusHand.y * f.height)
                let wind = CAKeyframeAnimation(keyPath: "transform.rotation")
                wind.values = [0, -0.12, 0.08, 0]; wind.duration = 0.45
                zeus.add(wind, forKey: "throw")
                self.strike(from: hand, thunder: 0.1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 9.6) { [weak self] in
            guard let self else { return }
            self.move(zeus, to: CGPoint(x: x, y: self.size.height + zeus.bounds.height), seconds: 2, ease: .easeIn)
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { zeus.removeFromSuperlayer(); done() }
        }
    }

    private func poseidonVisit(done: @escaping () -> Void) {
        guard let god = sprite("rain/poseidon", height: 160) else { done(); return }
        let x = size.width * .random(in: 0.2...0.8)
        let floor = (characters?.worldLayout?.surfaces.first { if case .dock = $0.kind { return $0.from.x < x && x < $0.to.x } else { return false } })?.from.y ?? 0
        god.position = CGPoint(x: x, y: floor - god.bounds.height / 2)
        let up = CGPoint(x: x, y: floor + god.bounds.height / 2 - 18)
        sky.addSublayer(god)
        move(god, to: up, seconds: 1.6, ease: .easeOut)
        if plays { Sound.play(.splash, volume: 0.9) }
        splash(at: CGPoint(x: x, y: floor + 6), amount: 60, width: god.bounds.width)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) { [weak self] in // the trident up: a wave of water flies
            let raise = CAKeyframeAnimation(keyPath: "transform")
            raise.values = [CATransform3DIdentity, CATransform3DMakeTranslation(0, 14, 0), CATransform3DTranslate(CATransform3DMakeScale(1.05, 1.05, 1), 0, 14, 0),
                            CATransform3DIdentity].map { NSValue(caTransform3D: $0) }
            raise.duration = 1.0
            god.add(raise, forKey: "raise")
            if self?.plays == true { Sound.play(.splash, volume: 1) }
            self?.splash(at: CGPoint(x: x, y: floor + 20), amount: 120, width: god.bounds.width * 1.6)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 5.6) { [weak self] in
            guard let self else { return }
            self.move(god, to: CGPoint(x: x, y: floor - god.bounds.height / 2 - 10), seconds: 1.4, ease: .easeIn)
            self.splash(at: CGPoint(x: x, y: floor + 6), amount: 40, width: god.bounds.width)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { god.removeFromSuperlayer(); done() }
        }
    }

    /// Water thrown up in a fan across `width` at `p`.
    func splash(at p: CGPoint, amount: Int, width: CGFloat) {
        for _ in 0..<amount {
            let x = Float(p.x) + .random(in: -1...1) * Float(width) / 2
            let a = Float.random(in: 0.35...(.pi - 0.35))
            renderer.particles.spray(.debris(.rain, at: [x, Float(p.y)], velocity: SIMD2(cos(a) * 0.7, sin(a)) * Float.random(in: 160...420),
                                             size: .random(in: 0.9...1.6)))
        }
    }
}
