import AppKit
import QuartzCore

// Halloween night on the desktop: a few bats flitting about up in the sky — come near them with the pointer and they
// scatter — now and then a ghost drifting across the screen, through the windows (click it: it vanishes in a puff),
// and once in a while the witch flying across the moon on her broom, cackling, sparks trailing behind.
// (Bats and the witch are in the world's sky, behind app windows; the ghost floats over everything.)

@MainActor
final class Spooky {
    private struct Bat {
        let layer: CALayer
        var pos: CGPoint
        var vel: CGVector
        var wander: CGFloat
        var scared: CGFloat = 0
    }

    private let sky: CALayer
    private let renderer: MetalRenderer
    private weak var characters: CharacterWindow?
    private let size: CGSize
    private var bats: [Bat] = []
    private var timer: Timer?
    private var last: CFTimeInterval = 0
    private var nextGhost: CFTimeInterval = 0
    private var nextWitch: CFTimeInterval = 0
    private var ghost: (layer: CALayer, id: UUID)?
    private var witchFlying = false
    private var batsWanted = true

    init(sky: CALayer, renderer: MetalRenderer, characters: CharacterWindow, size: CGSize) {
        self.sky = sky
        self.renderer = renderer
        self.characters = characters
        self.size = size
    }

    private static func image(_ name: String) -> CGImage? { SpriteLibrary.image(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }

    func setEnabled(_ on: Bool, bats wantBats: Bool, visitors: Bool) {
        batsWanted = on && wantBats
        if !batsWanted { bats.forEach { $0.layer.removeFromSuperlayer() }; bats = [] }
        if on, timer == nil {
            let now = CACurrentMediaTime()
            nextGhost = now + .random(in: 40...120)
            nextWitch = now + .random(in: 120...300)
            #if DEBUG
            if CommandLine.arguments.contains("--spooky-now") { nextGhost = now + 2; nextWitch = now + 4 } // dev aid
            #endif
            let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on, let t = timer {
            t.invalidate(); timer = nil
            ghost?.layer.removeFromSuperlayer(); ghost = nil
        }
        if !visitors { nextGhost = .infinity; nextWitch = .infinity }
        else if nextGhost == .infinity { nextGhost = CACurrentMediaTime() + 60; nextWitch = CACurrentMediaTime() + 180 }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(last == 0 ? 0 : min(now - last, 0.1))
        last = now
        if batsWanted, bats.isEmpty { spawnBats() }
        moveBats(dt)
        if CozyTV.quiet { return } // a Cozy TV video without surprises
        if ghost == nil, now >= nextGhost { nextGhost = now + .random(in: 150...360); floatGhost() }
        if !witchFlying, now >= nextWitch { nextWitch = now + .random(in: 480...900); flyWitch() }
    }

    // MARK: Bats

    private func spawnBats() {
        guard let up = Self.image("halloween/bat_up"), let down = Self.image("halloween/bat_down") else { return }
        for k in 0..<5 {
            let l = CALayer()
            l.contents = up
            l.contentsGravity = .resizeAspect
            let w = CGFloat.random(in: 34...48)
            l.bounds = CGRect(x: 0, y: 0, width: w, height: w * CGFloat(up.height) / CGFloat(up.width))
            let flap = CAKeyframeAnimation(keyPath: "contents")
            flap.values = [up, down]; flap.calculationMode = .discrete
            flap.duration = Double.random(in: 0.22...0.3); flap.repeatCount = .infinity; flap.preferredFrameRateRange = .decor
            flap.timeOffset = Double(k) * 0.07
            l.add(flap, forKey: "flap")
            sky.addSublayer(l)
            let p = CGPoint(x: .random(in: 0.15...0.85) * size.width, y: size.height * .random(in: 0.55...0.85))
            bats.append(Bat(layer: l, pos: p, vel: CGVector(dx: .random(in: -60...60), dy: .random(in: -20...20)), wander: .random(in: 0...6.28)))
        }
    }

    private func moveBats(_ dt: CGFloat) {
        guard !bats.isEmpty, dt > 0 else { return }
        let m = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.size == size }?.frame.origin ?? .zero
        let pointer = CGPoint(x: m.x - screen.x, y: m.y - screen.y)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for i in bats.indices {
            var b = bats[i]
            b.wander += CGFloat.random(in: -2...2) * dt
            var ax = cos(b.wander) * 90, ay = sin(b.wander * 1.3) * 60
            // keep to the upper part of the screen, away from the edges
            if b.pos.y < size.height * 0.45 { ay += 120 }
            if b.pos.y > size.height - 50 { ay -= 160 }
            if b.pos.x < 60 { ax += 160 }
            if b.pos.x > size.width - 60 { ax -= 160 }
            let dx = b.pos.x - pointer.x, dy = b.pos.y - pointer.y, d = hypot(dx, dy)
            if d < 150 { // too close: off they go
                if b.scared <= 0 { Sound.play(.batSqueak, volume: 0.4, minGap: 0.8) }
                b.scared = 1.2
                ax += dx / max(d, 1) * 1400; ay += dy / max(d, 1) * 1400
            }
            b.scared -= dt
            b.vel.dx += ax * dt; b.vel.dy += ay * dt
            let top: CGFloat = b.scared > 0 ? 420 : 110
            let speed = hypot(b.vel.dx, b.vel.dy)
            if speed > top { b.vel.dx *= top / speed; b.vel.dy *= top / speed }
            b.vel.dx *= 1 - 0.6 * dt; b.vel.dy *= 1 - 0.6 * dt
            b.pos.x += b.vel.dx * dt; b.pos.y += b.vel.dy * dt
            b.layer.position = CGPoint(x: b.pos.x, y: b.pos.y + sin(b.wander * 7) * 3)
            b.layer.transform = CATransform3DMakeRotation(max(min(b.vel.dy / 300, 0.35), -0.35) * (b.vel.dx < 0 ? -1 : 1), 0, 0, 1)
            bats[i] = b
        }
        CATransaction.commit()
    }

    // MARK: The ghost

    /// A ghost drifts across the screen, through the windows, bobbing; click it and it's gone in a puff.
    func floatGhost() {
        guard ghost == nil, let image = Self.image("halloween/ghost"), let root = characters?.contentView?.layer else { return }
        let l = CALayer()
        l.contents = image
        l.contentsGravity = .resizeAspect
        let h: CGFloat = 70
        l.bounds = CGRect(x: 0, y: 0, width: h * CGFloat(image.width) / CGFloat(image.height), height: h)
        l.opacity = 0.88
        let leftToRight = Bool.random()
        let y = size.height * .random(in: 0.3...0.7)
        let from = CGPoint(x: leftToRight ? -60 : size.width + 60, y: y), to = CGPoint(x: leftToRight ? size.width + 60 : -60, y: y + .random(in: -80...80))
        l.position = from
        if leftToRight { l.transform = CATransform3DMakeScale(-1, 1, 1) }
        root.addSublayer(l)
        let id = UUID()
        ghost = (l, id)
        Sound.play(.boo, volume: 0.5)
        let path = CGMutablePath()
        path.move(to: from)
        let n = 6
        for k in 1...n {
            let u = CGFloat(k) / CGFloat(n)
            let p = CGPoint(x: from.x + (to.x - from.x) * u, y: from.y + (to.y - from.y) * u)
            path.addQuadCurve(to: p, control: CGPoint(x: p.x - (to.x - from.x) / CGFloat(n) / 2, y: p.y + (k % 2 == 0 ? 40 : -40)))
        }
        let drift = CAKeyframeAnimation(keyPath: "position")
        drift.path = path; drift.duration = 16; drift.calculationMode = .paced
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                if self?.ghost?.id == id { self?.ghost = nil }
                l.removeFromSuperlayer()
            }
        }
        l.position = to
        l.add(drift, forKey: "drift")
        CATransaction.commit()
    }

    /// The ghost as a clickable spot (where it is right now).
    func spots() -> [CharacterEngine.PropSpot] {
        guard let g = ghost, let p = g.layer.presentation() else { return [] }
        return [CharacterEngine.PropSpot(id: g.id, kind: "spooky:ghost", frame: p.frame.insetBy(dx: -6, dy: -6))]
    }

    /// Clicked: gone in a puff of smoke, with a spooky laugh.
    func poof(_ id: UUID) {
        guard let g = ghost, g.id == id, let p = g.layer.presentation() else { return }
        ghost = nil
        let at = p.position
        g.layer.removeAllAnimations()
        g.layer.position = at
        Sound.play(.cackle, volume: 0.6)
        puff(at: at)
        let gone = CABasicAnimation(keyPath: "transform.scale"); gone.toValue = 0.1
        let fade = CABasicAnimation(keyPath: "opacity"); fade.toValue = 0
        let group = CAAnimationGroup(); group.animations = [gone, fade]; group.duration = 0.3
        CATransaction.begin()
        CATransaction.setCompletionBlock { g.layer.removeFromSuperlayer() }
        g.layer.opacity = 0
        g.layer.add(group, forKey: "poof")
        CATransaction.commit()
    }

    /// A puff of grey-violet smoke.
    func puff(at p: CGPoint) {
        guard let root = characters?.contentView?.layer else { return }
        for _ in 0..<12 {
            let c = CALayer()
            let s = CGFloat.random(in: 14...30)
            c.bounds = CGRect(x: 0, y: 0, width: s, height: s)
            c.cornerRadius = s / 2
            c.backgroundColor = CGColor(srgbRed: 0.78, green: 0.74, blue: 0.88, alpha: 0.9)
            c.position = p
            root.addSublayer(c)
            let a = CGFloat.random(in: 0...(2 * .pi)), d = CGFloat.random(in: 20...55)
            let end = CGPoint(x: p.x + cos(a) * d, y: p.y + sin(a) * d + 15)
            let move = CABasicAnimation(keyPath: "position"); move.fromValue = NSValue(point: p); move.toValue = NSValue(point: end)
            let grow = CABasicAnimation(keyPath: "transform.scale"); grow.fromValue = 0.4; grow.toValue = 1.6
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 0.9; fade.toValue = 0
            let group = CAAnimationGroup(); group.animations = [move, grow, fade]; group.duration = 0.8
            group.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { c.removeFromSuperlayer() }
            c.position = end; c.opacity = 0
            c.add(group, forKey: "puff")
            CATransaction.commit()
        }
    }

    // MARK: The witch

    /// The witch on her broom, across the moon (right to left: she faces left), sparks trailing behind.
    func flyWitch() {
        guard !witchFlying, let image = Self.image("halloween/witch") else { return }
        witchFlying = true
        let l = CALayer()
        l.contents = image
        l.contentsGravity = .resizeAspect
        let h: CGFloat = 80
        l.bounds = CGRect(x: 0, y: 0, width: h * CGFloat(image.width) / CGFloat(image.height), height: h)
        let moon = WallpaperManager.moon(for: .halloween, on: size)
        let c = moon?.center ?? CGPoint(x: size.width * 0.72, y: size.height * 0.78)
        let from = CGPoint(x: size.width + 80, y: c.y - 60), to = CGPoint(x: -80, y: c.y + 40)
        l.position = from
        sky.addSublayer(l)
        let path = CGMutablePath()
        path.move(to: from)
        path.addQuadCurve(to: to, control: CGPoint(x: c.x, y: c.y + 40)) // passes over the moon's face
        let fly = CAKeyframeAnimation(keyPath: "position")
        fly.path = path; fly.duration = 9; fly.calculationMode = .paced
        let bob = CABasicAnimation(keyPath: "transform.rotation"); bob.fromValue = -0.06; bob.toValue = 0.06; bob.duration = 0.6
        bob.autoreverses = true; bob.repeatCount = .infinity; bob.preferredFrameRateRange = .decor
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in MainActor.assumeIsolated { l.removeFromSuperlayer(); self?.witchFlying = false } }
        l.position = to
        l.add(fly, forKey: "fly"); l.add(bob, forKey: "bob")
        CATransaction.commit()
        Sound.play(.cackle, volume: 0.55)
        for k in 0..<36 { // sparks off the broom's tail
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25 * Double(k)) { [weak self] in
                guard let self, let p = l.presentation() else { return }
                let tail = CGPoint(x: p.position.x + p.bounds.width * 0.45, y: p.position.y - p.bounds.height * 0.2)
                self.renderer.particles.fireworks.fountain(at: [Float(tail.x), Float(tail.y)], seconds: 0.1, rate: 120, speed: 20...70,
                                                           spread: 3.1, color: 0.75)
            }
        }
    }
}
