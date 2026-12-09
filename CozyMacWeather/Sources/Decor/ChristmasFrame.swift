import AppKit

/// Festive garland with twinkling lights and corner bows around one display, always above app windows.
/// Drawn once with Core Graphics; the lights twinkle via Core Animation, so it costs no CPU per frame.
final class ChristmasFrameWindow: ClickThroughWindow {
    override init(screen: NSScreen) {
        super.init(screen: screen)
        level = .floating
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        contentView = ChristmasFrameView(size: screen.frame.size, topInset: menuBar)
    }
}

private final class ChristmasFrameView: NSView {
    private static let pad: CGFloat = 17

    init(size: CGSize, topInset: CGFloat) {
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true

        // Centre line of the garland: hangs just below the menu bar and hugs the other three edges.
        let r = CGRect(x: 0, y: 0, width: size.width, height: size.height - topInset).insetBy(dx: 12, dy: 12)
        let p = Self.pad
        let strips = [
            CGRect(x: r.minX - p, y: r.maxY - p, width: r.width + 2 * p, height: 2 * p), // top
            CGRect(x: r.minX - p, y: r.minY - p, width: r.width + 2 * p, height: 2 * p), // bottom
            CGRect(x: r.minX - p, y: r.minY - p, width: 2 * p, height: r.height + 2 * p), // left
            CGRect(x: r.maxX - p, y: r.minY - p, width: 2 * p, height: r.height + 2 * p), // right
        ]
        for (i, rect) in strips.enumerated() { addSubview(GarlandStrip(frame: rect, seed: UInt64(i + 1))) }
        addLights(along: r)
        // Bows sit slightly inside each corner so they are never clipped by the screen edge.
        for corner in [CGPoint(x: r.minX + 10, y: r.maxY - 10), CGPoint(x: r.maxX - 10, y: r.maxY - 10),
                       CGPoint(x: r.minX + 10, y: r.minY + 10), CGPoint(x: r.maxX - 10, y: r.minY + 10)] {
            addSubview(BowView(frame: CGRect(x: corner.x - 28, y: corner.y - 28, width: 56, height: 56)))
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func addLights(along r: CGRect) {
        let colors: [NSColor] = [
            NSColor(srgbRed: 1.0, green: 0.22, blue: 0.20, alpha: 1),
            NSColor(srgbRed: 1.0, green: 0.80, blue: 0.25, alpha: 1),
            NSColor(srgbRed: 0.30, green: 0.85, blue: 0.40, alpha: 1),
            NSColor(srgbRed: 0.30, green: 0.60, blue: 1.0, alpha: 1),
            NSColor(srgbRed: 1.0, green: 0.93, blue: 0.75, alpha: 1),
        ]
        var rng = SeededRandom(state: 7)
        let now = CACurrentMediaTime()
        for (i, point) in Self.perimeter(of: r, spacing: 40).enumerated() {
            let color = colors[i % colors.count].cgColor
            let bulb = CALayer()
            bulb.bounds = CGRect(x: 0, y: 0, width: 9, height: 9)
            bulb.position = point
            bulb.cornerRadius = 4.5
            bulb.backgroundColor = color
            bulb.shadowColor = color
            bulb.shadowOpacity = 1
            bulb.shadowRadius = 8
            bulb.shadowOffset = .zero
            bulb.shadowPath = CGPath(ellipseIn: bulb.bounds, transform: nil)

            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 1
            twinkle.toValue = 0.3
            twinkle.duration = .random(in: 0.7...1.8, using: &rng)
            twinkle.beginTime = now + .random(in: 0...2, using: &rng)
            twinkle.autoreverses = true
            twinkle.repeatCount = .infinity; twinkle.preferredFrameRateRange = .decor
            bulb.add(twinkle, forKey: "twinkle")
            layer?.addSublayer(bulb)
        }
    }

    /// Evenly spaced points clockwise around a rectangle, starting at the top-left corner.
    private static func perimeter(of r: CGRect, spacing: CGFloat) -> [CGPoint] {
        let corners = [CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY),
                       CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.minX, y: r.minY)]
        return corners.indices.flatMap { i -> [CGPoint] in
            let (a, b) = (corners[i], corners[(i + 1) % 4])
            let length = hypot(b.x - a.x, b.y - a.y)
            let count = max(Int(length / spacing), 1)
            // Skip t = 0 so lights don't sit under the corner bows.
            return (1..<count).map { k in
                let t = CGFloat(k) / CGFloat(count)
                return CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }
        }
    }
}

/// One straight run of fir garland: short needle strokes plus a few red berries.
/// Rendered once into a bitmap on a background queue and cached, then simply shown: drawing it in `draw(_:)`
/// stroked ~18 000 needles on the main thread whenever the window was (re)created, freezing the app for seconds.
private final class GarlandStrip: NSView {
    private static let cache = NSCache<NSString, CGImage>()

    init(frame: CGRect, seed: UInt64) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resize
        let size = frame.size, scale: CGFloat = 2
        let key = "\(Int(size.width))x\(Int(size.height))-\(seed)" as NSString
        if let image = Self.cache.object(forKey: key) {
            layer?.contents = image
        } else {
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let image = Self.render(size: size, seed: seed, scale: scale) else { return }
                Self.cache.setObject(image, forKey: key)
                DispatchQueue.main.async { self?.layer?.contents = image }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static func render(size: CGSize, seed: UInt64, scale: CGFloat) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        var rng = SeededRandom(state: seed)
        let horizontal = size.width > size.height
        let length = horizontal ? size.width : size.height
        func point(_ along: CGFloat, _ across: CGFloat) -> CGPoint {
            horizontal ? CGPoint(x: along, y: size.height / 2 + across) : CGPoint(x: size.width / 2 + across, y: along)
        }
        let greens = [(0.04, 0.24, 0.11), (0.07, 0.34, 0.15), (0.11, 0.44, 0.19), (0.22, 0.56, 0.29)]
            .map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 0.95) }
        let paths = greens.map { _ in CGMutablePath() }
        for along in stride(from: CGFloat(4), to: length - 4, by: 2.2) {
            let wobble = sin(along * 0.08) * 1.5
            for _ in 0..<5 {
                let start = point(along, wobble + .random(in: -3...3, using: &rng))
                let angle = CGFloat.random(in: 0..<2 * .pi, using: &rng)
                let needle = CGFloat.random(in: 5...11, using: &rng)
                let path = paths[Int.random(in: 0..<paths.count, using: &rng)]
                path.move(to: start)
                path.addLine(to: CGPoint(x: start.x + cos(angle) * needle, y: start.y + sin(angle) * needle))
            }
        }
        ctx.setLineCap(.round)
        ctx.setLineWidth(1.6)
        for (path, color) in zip(paths, greens) {
            ctx.addPath(path); ctx.setStrokeColor(color); ctx.strokePath()
        }
        ctx.setFillColor(CGColor(srgbRed: 0.80, green: 0.07, blue: 0.10, alpha: 1))
        for along in stride(from: CGFloat(30), to: length - 20, by: 61) {
            for dx: CGFloat in [-2.5, 2.5] {
                let c = point(along + dx, .random(in: -5...5, using: &rng))
                ctx.fillEllipse(in: CGRect(x: c.x - 2.5, y: c.y - 2.5, width: 5, height: 5))
            }
        }
        return ctx.makeImage()
    }
}

/// Red ribbon bow for the frame corners.
private final class BowView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let red = NSColor(srgbRed: 0.82, green: 0.08, blue: 0.12, alpha: 1)
        let dark = NSColor(srgbRed: 0.50, green: 0.03, blue: 0.06, alpha: 1)
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let k = bounds.width / 40 // drawn on a 40 pt grid, scaled to the view

        for side: CGFloat in [-1, 1] {
            let tail = NSBezierPath()
            tail.move(to: c)
            tail.line(to: CGPoint(x: c.x + side * 9 * k, y: c.y - 15 * k))
            tail.line(to: CGPoint(x: c.x + side * 3 * k, y: c.y - 13 * k))
            tail.close()
            red.setFill(); tail.fill()

            let loop = NSBezierPath(ovalIn: CGRect(x: -8 * k, y: -5 * k, width: 16 * k, height: 10 * k))
            var t = AffineTransform(translationByX: c.x + side * 8 * k, byY: c.y + 3 * k)
            t.rotate(byRadians: side * 0.4)
            loop.transform(using: t)
            red.setFill(); loop.fill()
            dark.setStroke(); loop.lineWidth = 1.2; loop.stroke()
        }
        let knot = NSBezierPath(ovalIn: CGRect(x: c.x - 3.5 * k, y: c.y - 3.5 * k, width: 7 * k, height: 7 * k))
        dark.setFill(); knot.fill()
    }
}

/// Deterministic SplitMix64, so the garland looks identical on every redraw.
struct SeededRandom: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
