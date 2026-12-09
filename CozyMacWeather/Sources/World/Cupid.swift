import AppKit
import QuartzCore

// Valentine's Day: now and then Cupid flutters across the top of the screen and shoots his arrows. Whoever he hits
// falls in love — hearts float up from them and they go looking for someone of the other kind; when they meet,
// it's a date, and they walk on together side by side. An arrow that finds nobody sticks in the top of a window or
// a widget (or the Dock), heart first, quivering, for a while. Placed in Theme Studio, he shoots when clicked.
// (Drawn in the world's sky: behind app windows, over the desktop.)

@MainActor
final class Cupid {
    private let sky: CALayer
    private let renderer: MetalRenderer
    private weak var characters: CharacterWindow?
    private let size: CGSize
    private var timer: Timer?
    private var nextVisit: CFTimeInterval = 0
    private var flying = false

    init(sky: CALayer, renderer: MetalRenderer, characters: CharacterWindow, size: CGSize) {
        self.sky = sky
        self.renderer = renderer
        self.characters = characters
        self.size = size
    }

    func setEnabled(_ on: Bool) {
        if on, timer == nil {
            nextVisit = CACurrentMediaTime() + .random(in: 60...150)
            #if DEBUG
            if CommandLine.arguments.contains("--cupid-now") { nextVisit = CACurrentMediaTime() + 1.5 } // dev aid
            #endif
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.flying, !CozyTV.quiet, CACurrentMediaTime() >= self.nextVisit else { return }
                    self.nextVisit = CACurrentMediaTime() + .random(in: 420...900)
                    self.visit()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on, let t = timer {
            t.invalidate(); timer = nil
        }
    }

    private static func image(_ name: String) -> CGImage? { SpriteLibrary.image(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }

    /// Where his bow is in his picture (fractions from the bottom-left): the arrow leaves from there.
    static let bow = CGPoint(x: 0.06, y: 0.5)

    /// He flutters across the top of the screen (right to left: he faces left), shooting three arrows on the way.
    func visit() {
        guard !flying, let image = Self.image("valentine/cupid") else { return }
        flying = true
        let cupid = CALayer()
        cupid.contents = image
        cupid.contentsGravity = .resizeAspect
        let h: CGFloat = 96
        cupid.bounds = CGRect(x: 0, y: 0, width: h * CGFloat(image.width) / CGFloat(image.height), height: h)
        let y = size.height - 150
        cupid.position = CGPoint(x: size.width + 80, y: y)
        sky.addSublayer(cupid)
        let bob = CABasicAnimation(keyPath: "transform.translation.y")
        bob.fromValue = -6; bob.toValue = 6; bob.duration = 0.5; bob.autoreverses = true; bob.repeatCount = .infinity; bob.preferredFrameRateRange = .decor
        cupid.add(bob, forKey: "bob")
        let seconds = 14.0
        let fly = CABasicAnimation(keyPath: "position.x")
        fly.fromValue = size.width + 80; fly.toValue = -80; fly.duration = seconds
        cupid.position.x = -80
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in cupid.removeFromSuperlayer(); self?.flying = false }
        cupid.add(fly, forKey: "fly")
        CATransaction.commit()
        Sound.play(.harp, volume: 0.6)
        for k in 0..<3 {
            let at = 3.0 + Double(k) * 3.5
            DispatchQueue.main.asyncAfter(deadline: .now() + at) { [weak self] in
                guard let self else { return }
                let x = (self.size.width + 80) - (self.size.width + 160) * at / seconds
                let f = CGRect(x: x - cupid.bounds.width / 2, y: y - h / 2, width: cupid.bounds.width, height: h)
                self.shoot(from: CGPoint(x: f.minX + Self.bow.x * f.width, y: f.minY + Self.bow.y * f.height))
            }
        }
    }

    /// An arrow from `from` to the nearest person not yet in love (or anyone); with nobody about, into a window top.
    func shoot(from: CGPoint) {
        guard let arrowImage = Self.image("valentine/arrow"), let root = characters?.contentView?.layer else { return }
        let people = renderer.characters.hearts
        let target: CGPoint
        var victim: Int?
        if let p = people.randomElement() {
            target = CGPoint(x: CGFloat(p.at.x), y: CGFloat(p.at.y)); victim = p.id
        } else if let s = characters?.worldLayout?.surfaces.filter({ if case .floor = $0.kind { return false }; return $0.from.y < size.height - 60 }).randomElement() {
            target = s.point(at: .random(in: 0.15...0.85))
        } else { return }
        Sound.play(.twang, volume: 0.6)
        let arrow = CALayer()
        arrow.contents = arrowImage
        arrow.contentsGravity = .resizeAspect
        arrow.bounds = CGRect(x: 0, y: 0, width: 40, height: 11)
        arrow.anchorPoint = CGPoint(x: 0.02, y: 0.5) // its heart tip
        arrow.position = from
        root.addSublayer(arrow) // in flight: over everything
        let angle = atan2(target.y - from.y, target.x - from.x) - .pi // as drawn it points left
        arrow.setAffineTransform(CGAffineTransform(rotationAngle: angle))
        let flight = CABasicAnimation(keyPath: "position")
        flight.fromValue = NSValue(point: from); flight.toValue = NSValue(point: target)
        let d = hypot(target.x - from.x, target.y - from.y)
        flight.duration = Double(min(max(d / 900, 0.35), 1.0))
        flight.timingFunction = CAMediaTimingFunction(name: .easeIn)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { arrow.removeFromSuperlayer(); return }
                self.burst(at: target)
                if let victim {
                    arrow.removeFromSuperlayer()
                    self.renderer.characters.strikeWithLove(victim)
                    Sound.play(.kiss, volume: 0.7)
                } else {
                    self.stick(arrow, at: target, angle: angle)
                }
            }
        }
        arrow.position = target
        arrow.add(flight, forKey: "fly")
        CATransaction.commit()
    }

    /// Stuck in the top of something, quivering, then gone after a while.
    private func stick(_ arrow: CALayer, at p: CGPoint, angle: CGFloat) {
        Sound.play(.thunk, volume: 0.6)
        if let host = characters?.worldLayout?.surfaces.first(where: { abs($0.y(at: p.x) - p.y) < 2 && $0.from.x <= p.x && p.x <= $0.to.x })
            .flatMap({ characters?.layer(for: $0) }) {
            host.addSublayer(arrow)
        }
        let quiver = CAKeyframeAnimation(keyPath: "transform.rotation")
        quiver.values = [angle, angle + 0.12, angle - 0.09, angle + 0.05, angle - 0.02, angle]
        quiver.duration = 0.6
        arrow.add(quiver, forKey: "quiver")
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1; fade.toValue = 0; fade.beginTime = CACurrentMediaTime() + 50; fade.duration = 1.5
        fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { arrow.removeFromSuperlayer() }
        arrow.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    /// A puff of little hearts.
    func burst(at p: CGPoint, count: Int = 8) {
        guard let heart = Self.image("valentine/heart"), let root = characters?.contentView?.layer else { return }
        for _ in 0..<count {
            let l = CALayer()
            l.contents = heart
            l.contentsGravity = .resizeAspect
            let s = CGFloat.random(in: 7...12)
            l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
            l.position = p
            root.addSublayer(l)
            let a = CGFloat.random(in: 0.2...(.pi - 0.2)), d = CGFloat.random(in: 25...60)
            let end = CGPoint(x: p.x + cos(a) * d, y: p.y + sin(a) * d)
            let move = CABasicAnimation(keyPath: "position"); move.fromValue = NSValue(point: p); move.toValue = NSValue(point: end)
            move.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
            let group = CAAnimationGroup(); group.animations = [move, fade]; group.duration = 0.9
            CATransaction.begin()
            CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
            l.position = end; l.opacity = 0
            l.add(group, forKey: "burst")
            CATransaction.commit()
        }
    }
}
