import AppKit
import QuartzCore

// Summer: now and then a few seagulls glide across the sky, flapping and soaring, calling as they go.
// (In the world's sky: behind app windows, over the desktop.)

@MainActor
final class Gulls {
    private let sky: CALayer
    private let size: CGSize
    private var timer: Timer?
    private var next: CFTimeInterval = 0
    private var flying = false

    init(sky: CALayer, size: CGSize) {
        self.sky = sky
        self.size = size
    }

    private static func image(_ name: String) -> CGImage? { SpriteLibrary.image(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }

    func setEnabled(_ on: Bool) {
        if on, timer == nil {
            next = CACurrentMediaTime() + .random(in: 20...60)
            #if DEBUG
            if CommandLine.arguments.contains("--gulls-now") { next = CACurrentMediaTime() + 1 } // dev aid
            #endif
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, !self.flying, !CozyTV.quiet, CACurrentMediaTime() >= self.next else { return }
                    self.next = CACurrentMediaTime() + .random(in: 90...220)
                    self.fly()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on, let t = timer {
            t.invalidate(); timer = nil
        }
    }

    /// A little flock crossing the sky (they face left as drawn; flying right they're mirrored).
    func fly() {
        guard !flying, let up = Self.image("summer/gull_up"), let down = Self.image("summer/gull_down") else { return }
        flying = true
        let toRight = Bool.random()
        let count = Int.random(in: 3...5)
        let baseY = size.height * .random(in: 0.6...0.82)
        let seconds = Double.random(in: 11...15)
        Sound.play(.gull, volume: 0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds * 0.45) { Sound.play(.gull, volume: 0.35) }
        for k in 0..<count {
            let l = CALayer()
            l.contents = up
            l.contentsGravity = .resizeAspect
            let w = CGFloat.random(in: 46...64)
            l.bounds = CGRect(x: 0, y: 0, width: w, height: w * CGFloat(up.height) / CGFloat(up.width))
            if toRight { l.transform = CATransform3DMakeScale(-1, 1, 1) }
            sky.addSublayer(l)
            // flapping, then gliding a while, then flapping again
            let flap = CAKeyframeAnimation(keyPath: "contents")
            flap.values = [up, down, up, down, up, down, up, up, up, up, up, up]
            flap.calculationMode = .discrete
            flap.duration = Double.random(in: 2.2...2.8); flap.repeatCount = .infinity; flap.preferredFrameRateRange = .decor
            flap.timeOffset = Double(k) * 0.4
            l.add(flap, forKey: "flap")
            let lag = CGFloat(k) * 70, dy = CGFloat(k % 2 == 0 ? k : -k) * 26
            let from = CGPoint(x: toRight ? -80 - lag : size.width + 80 + lag, y: baseY + dy)
            let to = CGPoint(x: toRight ? size.width + 80 + 200 : -80 - 200, y: baseY + dy + .random(in: -60...60))
            let path = CGMutablePath()
            path.move(to: from)
            path.addCurve(to: to, control1: CGPoint(x: from.x + (to.x - from.x) * 0.33, y: from.y + 50),
                          control2: CGPoint(x: from.x + (to.x - from.x) * 0.66, y: to.y - 50))
            let move = CAKeyframeAnimation(keyPath: "position")
            move.path = path; move.duration = seconds; move.calculationMode = .paced
            l.position = to
            CATransaction.begin()
            CATransaction.setCompletionBlock { [weak self] in
                MainActor.assumeIsolated {
                    l.removeFromSuperlayer()
                    if k == count - 1 { self?.flying = false }
                }
            }
            l.add(move, forKey: "fly")
            CATransaction.commit()
        }
    }
}
