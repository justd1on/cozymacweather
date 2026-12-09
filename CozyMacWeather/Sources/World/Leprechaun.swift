import AppKit
import QuartzCore

// St. Patrick's Day: now and then a rainbow grows across the sky, band by band, shimmers a while and fades — and the
// leprechaun comes jigging along the Dock, gold coins glinting behind him. Catch him (click) and he throws his gold in
// the air and is gone in a puff of green. (In the world's sky: behind app windows, over the desktop.)

@MainActor
final class Leprechaun {
    private let sky: CALayer
    private let renderer: MetalRenderer
    private weak var characters: CharacterWindow?
    private let size: CGSize
    private var timer: Timer?
    private var nextRainbow: CFTimeInterval = 0
    private var nextVisit: CFTimeInterval = 0
    private var rainbowUp = false
    private var dancer: (layer: CALayer, id: UUID)?

    init(sky: CALayer, renderer: MetalRenderer, characters: CharacterWindow, size: CGSize) {
        self.sky = sky
        self.renderer = renderer
        self.characters = characters
        self.size = size
    }

    private static func image(_ name: String) -> CGImage? { SpriteLibrary.image(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }

    func setEnabled(_ on: Bool) {
        if on, timer == nil {
            let now = CACurrentMediaTime()
            nextRainbow = now + .random(in: 30...90)
            nextVisit = now + .random(in: 90...200)
            #if DEBUG
            if CommandLine.arguments.contains("--rainbow-now") { nextRainbow = now + 1; nextVisit = now + 2 } // dev aid
            #endif
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on, let t = timer {
            t.invalidate(); timer = nil
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        if CozyTV.quiet { return }
        if !rainbowUp, now >= nextRainbow { nextRainbow = now + .random(in: 240...480); rainbow() }
        if dancer == nil, now >= nextVisit { nextVisit = now + .random(in: 300...600); jig() }
    }

    /// Both now (Theme Studio's "Rainbow").
    func show() {
        rainbow()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.jig() }
    }

    // MARK: The rainbow

    func rainbow() {
        guard !rainbowUp else { return }
        rainbowUp = true
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.9, 0.22, 0.29), (0.95, 0.53, 0.16), (1, 0.85, 0.23), (0.29, 0.69, 0.42),
                                                     (0.23, 0.54, 0.88), (0.54, 0.35, 0.82)]
        let holder = CALayer()
        holder.frame = sky.bounds
        holder.opacity = 0.85
        sky.addSublayer(holder)
        let r0 = min(size.width * 0.28, size.height * 0.42)
        let band = max(r0 * 0.045, 12)
        let centre = CGPoint(x: size.width * .random(in: 0.3...0.7), y: size.height * 0.42)
        for (k, c) in colors.enumerated() {
            let arc = CAShapeLayer()
            let p = CGMutablePath()
            p.addArc(center: centre, radius: r0 - CGFloat(k) * band, startAngle: .pi, endAngle: 0, clockwise: true)
            arc.path = p
            arc.fillColor = nil
            arc.strokeColor = CGColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 0.75)
            arc.lineWidth = band + 0.5
            arc.lineCap = .butt
            arc.strokeEnd = 0
            holder.addSublayer(arc)
            let grow = CABasicAnimation(keyPath: "strokeEnd") // drawn across, band after band
            grow.fromValue = 0; grow.toValue = 1
            grow.beginTime = CACurrentMediaTime() + Double(k) * 0.18
            grow.duration = 2.2
            grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            grow.fillMode = .forwards; grow.isRemovedOnCompletion = false
            arc.add(grow, forKey: "grow")
        }
        let shimmer = CABasicAnimation(keyPath: "opacity")
        shimmer.fromValue = 0.85; shimmer.toValue = 0.6; shimmer.duration = 1.6; shimmer.autoreverses = true; shimmer.repeatCount = .infinity; shimmer.preferredFrameRateRange = .decor
        holder.add(shimmer, forKey: "shimmer")
        Sound.play(.harp, volume: 0.6)
        // sparkles along it now and then, and gold glinting at its foot
        for k in 0..<24 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5 + Double(k) * 0.6) { [weak self] in
                guard let self, self.rainbowUp else { return }
                let a = CGFloat.random(in: 0.1...(.pi - 0.1)), r = r0 - CGFloat(Int.random(in: 0..<6)) * band
                let p = CGPoint(x: centre.x + cos(a) * r, y: centre.y + sin(a) * r)
                self.renderer.particles.fireworks.fountain(at: [Float(p.x), Float(p.y)], seconds: 0.12, rate: 80, speed: 20...60, spread: 3.1, color: 0.1)
                if k % 4 == 0 {
                    let foot = CGPoint(x: centre.x + r0 - band * 2.5, y: max(centre.y, 20))
                    self.renderer.particles.fireworks.fountain(at: [Float(foot.x), Float(foot.y)], seconds: 0.3, rate: 60, speed: 40...120, spread: 0.6, color: 0.1)
                }
            }
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.85; fade.toValue = 0; fade.beginTime = CACurrentMediaTime() + 17; fade.duration = 2.5
        fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { holder.removeFromSuperlayer(); self?.rainbowUp = false } }
        holder.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    // MARK: The leprechaun

    /// Jigging along the Dock (or the bottom of the screen), a coin glinting behind him every few steps.
    func jig() {
        guard dancer == nil, let characters, let stand = Self.image("stpatrick/leprechaun_stand"),
              let kick = Self.image("stpatrick/leprechaun_jig") else { return }
        let ground = characters.worldLayout?.surfaces.first { if case .dock = $0.kind { return true } else { return false } }
            ?? WorldSurface(kind: .floor, from: .zero, to: CGPoint(x: size.width, y: 0))
        let host = characters.layer(for: ground)
        let l = CALayer()
        l.contents = stand
        l.contentsGravity = .resizeAspect
        let h: CGFloat = 54
        l.bounds = CGRect(x: 0, y: 0, width: h * CGFloat(stand.width) / CGFloat(stand.height), height: h)
        l.anchorPoint = CGPoint(x: 0.5, y: 0.02)
        let toRight = Bool.random()
        let from = toRight ? ground.from.x - 30 : ground.to.x + 30, to = toRight ? ground.to.x + 30 : ground.from.x - 30
        l.position = CGPoint(x: from, y: ground.y(at: from))
        if !toRight { l.transform = CATransform3DMakeScale(-1, 1, 1) }
        host.addSublayer(l)
        let id = UUID()
        dancer = (l, id)
        Sound.play(.fiddle, volume: 0.5)
        let start = CACurrentMediaTime(), seconds = Double(abs(to - from) / 55)
        var lastCoin = 0
        let clock = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, let d = self.dancer, d.id == id else { t.invalidate(); return }
                let e = CACurrentMediaTime() - start
                let u = min(e / seconds, 1)
                let x = from + (to - from) * CGFloat(u)
                let beat = e * 4 // a hop on every beat, a kick on every other
                let phase = beat - beat.rounded(.down)
                CATransaction.begin(); CATransaction.setDisableActions(true)
                l.contents = Int(beat) % 2 == 0 ? kick : stand
                l.position = CGPoint(x: x, y: ground.y(at: x) - 1 + sin(phase * .pi) * 7)
                CATransaction.commit()
                if Int(e / 0.9) > lastCoin { // a coin glints behind him
                    lastCoin = Int(e / 0.9)
                    let p = SIMD2(Float(x), Float(ground.y(at: x) + 6))
                    self.renderer.particles.fireworks.fountain(at: p, seconds: 0.12, rate: 70, speed: 20...70, spread: 3.1, color: 0.1)
                    Sound.play(.coin, volume: 0.25, minGap: 0.5)
                }
                if u >= 1 { t.invalidate(); l.removeFromSuperlayer(); self.dancer = nil }
            }
        }
        RunLoop.main.add(clock, forMode: .common)
    }

    /// The dancing leprechaun as a clickable spot.
    func spots() -> [CharacterEngine.PropSpot] {
        guard let d = dancer, let host = d.layer.superlayer, let root = characters?.contentView?.layer else { return [] }
        return [CharacterEngine.PropSpot(id: d.id, kind: "stpatrick:leprechaun", frame: host.convert(d.layer.frame, to: root).insetBy(dx: -6, dy: -6))]
    }

    /// Caught! His gold flies up and he's gone in a puff of green.
    func caught(_ id: UUID) {
        guard let d = dancer, d.id == id, let host = d.layer.superlayer, let root = characters?.contentView?.layer else { return }
        dancer = nil
        let f = host.convert(d.layer.frame, to: root)
        d.layer.removeFromSuperlayer()
        burst(at: CGPoint(x: f.midX, y: f.midY), coins: 40)
    }

    /// Gold coins thrown up and a puff of green with shamrocks.
    func burst(at p: CGPoint, coins: Int) {
        Sound.play(.coin, volume: 0.8)
        let at = SIMD2(Float(p.x), Float(p.y))
        renderer.particles.fireworks.bang(at: at, size: 0.6, sound: false)
        for k in 0..<coins {
            let a = Float.random(in: 0.25...(.pi - 0.25))
            var bit = Particle.debris(.shamrocks, at: at, velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 120...320), size: Float.random(in: 6...9))
            bit.phase = k % 4 == 0 ? 0.13 : 0.94 / 2.3 // mostly gold coins, a few shamrocks (see the shader)
            renderer.particles.spray(bit)
        }
        guard let root = characters?.contentView?.layer else { return }
        for _ in 0..<10 {
            let c = CALayer()
            let s = CGFloat.random(in: 14...28)
            c.bounds = CGRect(x: 0, y: 0, width: s, height: s); c.cornerRadius = s / 2
            c.backgroundColor = CGColor(srgbRed: 0.45, green: 0.8, blue: 0.45, alpha: 0.85)
            c.position = p
            root.addSublayer(c)
            let a = CGFloat.random(in: 0...(2 * .pi)), d = CGFloat.random(in: 18...50)
            let end = CGPoint(x: p.x + cos(a) * d, y: p.y + sin(a) * d + 12)
            let move = CABasicAnimation(keyPath: "position"); move.fromValue = NSValue(point: p); move.toValue = NSValue(point: end)
            let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.4; grow.toValue = 1.5
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0.85; fade.toValue = 0
            let g = CAAnimationGroup(); g.animations = [move, grow, fade]; g.duration = 0.8
            CATransaction.begin()
            CATransaction.setCompletionBlock { c.removeFromSuperlayer() }
            c.position = end; c.opacity = 0
            c.add(g, forKey: "puff")
            CATransaction.commit()
        }
    }
}
