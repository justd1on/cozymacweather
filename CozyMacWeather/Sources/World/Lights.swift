import AppKit
import QuartzCore

// A string of Christmas lights between two points: widget to widget, folder to widget, window to window, or simply
// from one side of the screen to the other. Each end is tied to what it was hooked onto (and moves with it); the
// wire sags between them and its bulbs glow and twinkle.

enum Lights {
    static let kind = "lights"            // Christmas: a classic string of coloured bulbs
    static let gold = "lights:gold"       // New Year: gold and white bulbs
    static let bunting = "bunting"        // New Year: a cord of party pennants
    static let fuse = "fuse"              // New Year: a fuse tying fireworks together (its ends are on two of them)
    static let clothesline = "clothesline" // Rain: washing pegged out on a line (left out in the rain)
    static let eggs = "eggs"              // Easter: painted eggs hanging from a ribbon
    static let hearts = "hearts"          // Valentine's: little hearts hanging from a cord

    /// Anything hung between two points like a string of lights.
    static func isString(_ kind: String) -> Bool { kind == Self.kind || kind == gold || kind == bunting || kind == fuse || kind == clothesline || kind == eggs || kind == hearts }
    /// Things hang from the cord (pennants, washing, eggs) rather than glowing bulbs.
    static func isBunting(_ kind: String) -> Bool { kind == bunting || kind == clothesline || kind == eggs || kind == hearts }
    static func isClothesline(_ kind: String) -> Bool { kind == clothesline }
    static let rope = CGColor(srgbRed: 0.93, green: 0.9, blue: 0.82, alpha: 1)
    static func isFuse(_ kind: String) -> Bool { kind == fuse }
    static let fuseColor = CGColor(srgbRed: 0.55, green: 0.4, blue: 0.26, alpha: 1)

    /// Bulb (or pennant) colours of each kind of string.
    static func colors(_ kind: String) -> [CGColor] {
        switch kind {
        case gold: [CGColor(srgbRed: 1, green: 0.8, blue: 0.3, alpha: 1), CGColor(srgbRed: 1, green: 0.97, blue: 0.88, alpha: 1)]
        case bunting: [CGColor(srgbRed: 1, green: 0.78, blue: 0.28, alpha: 1), CGColor(srgbRed: 0.9, green: 0.22, blue: 0.3, alpha: 1),
                       CGColor(srgbRed: 0.82, green: 0.85, blue: 0.92, alpha: 1), CGColor(srgbRed: 0.28, green: 0.48, blue: 0.92, alpha: 1),
                       CGColor(srgbRed: 0.3, green: 0.75, blue: 0.45, alpha: 1), CGColor(srgbRed: 0.98, green: 0.45, blue: 0.72, alpha: 1)]
        case hearts: [CGColor(srgbRed: 0.88, green: 0.22, blue: 0.29, alpha: 1), CGColor(srgbRed: 0.96, green: 0.56, blue: 0.69, alpha: 1),
                      CGColor(srgbRed: 1, green: 0.95, blue: 0.95, alpha: 1)]
        case eggs: [CGColor(srgbRed: 0.95, green: 0.48, blue: 0.6, alpha: 1), CGColor(srgbRed: 1, green: 0.85, blue: 0.29, alpha: 1),
                    CGColor(srgbRed: 0.5, green: 0.78, blue: 0.94, alpha: 1), CGColor(srgbRed: 0.66, green: 0.54, blue: 0.91, alpha: 1),
                    CGColor(srgbRed: 0.56, green: 0.86, blue: 0.54, alpha: 1), CGColor(srgbRed: 1, green: 0.65, blue: 0.35, alpha: 1)]
        case clothesline: [CGColor(srgbRed: 0.95, green: 0.35, blue: 0.32, alpha: 1), CGColor(srgbRed: 0.4, green: 0.68, blue: 0.95, alpha: 1),
                           CGColor(srgbRed: 0.98, green: 0.84, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.98, green: 0.97, blue: 0.94, alpha: 1),
                           CGColor(srgbRed: 0.45, green: 0.78, blue: 0.5, alpha: 1), CGColor(srgbRed: 0.98, green: 0.6, blue: 0.75, alpha: 1)]
        default: colors
        }
    }
    static let ink = CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 1)
    /// Bulb colours, as on a classic string: red, green, gold, blue, orange.
    static let colors: [CGColor] = [
        CGColor(srgbRed: 1, green: 0.27, blue: 0.24, alpha: 1), CGColor(srgbRed: 0.3, green: 0.9, blue: 0.42, alpha: 1),
        CGColor(srgbRed: 1, green: 0.82, blue: 0.3, alpha: 1), CGColor(srgbRed: 0.36, green: 0.62, blue: 1, alpha: 1),
        CGColor(srgbRed: 1, green: 0.55, blue: 0.2, alpha: 1),
    ]
    static let wire = CGColor(srgbRed: 0.12, green: 0.2, blue: 0.14, alpha: 1)
    static let spacing: CGFloat = 13
    static func spacing(_ kind: String) -> CGFloat { isClothesline(kind) ? 24 : kind == eggs ? 15 : isBunting(kind) ? 17 : spacing }

    /// The cord's length when it's hung across `span` points: slack enough to sag a natural 4 pt + 9 % of the span.
    static func cordLength(span: CGFloat) -> CGFloat { arcLength(span: span, sag: 4 + span * 0.09) }

    /// How far the middle hangs below the straight line for a cord of length `cord` (nil: hung just now) — a
    /// fixed-length cord sags less as its ends are pulled apart, and goes taut once they're as far apart as it's long.
    static func sag(_ a: CGPoint, _ b: CGPoint, cord: CGFloat? = nil) -> CGFloat {
        let span = hypot(b.x - a.x, b.y - a.y)
        let length = cord ?? cordLength(span: span)
        guard length > span + 0.01 else { return 0 }
        // The sag whose parabola is exactly the cord's length (bisection): the closer the ends, the deeper it hangs.
        var lo: CGFloat = 0, hi = length / 2
        for _ in 0..<30 {
            let mid = (lo + hi) / 2
            if arcLength(span: span, sag: mid) < length { lo = mid } else { hi = mid }
        }
        return (lo + hi) / 2
    }

    /// Length of a parabola hung across `span` with its middle `sag` below the chord.
    static func arcLength(span S: CGFloat, sag d: CGFloat) -> CGFloat {
        guard d > 0.001, S > 0.001 else { return max(S, 2 * d) }
        let r = (S * S + 16 * d * d).squareRoot()
        return r / 2 + S * S / (8 * d) * log((4 * d + r) / S)
    }

    /// The hanging wire (a parabola: for this much sag a catenary is the same within 1 %).
    static func path(_ a: CGPoint, _ b: CGPoint, cord: CGFloat? = nil) -> CGPath {
        let p = CGMutablePath()
        p.move(to: a)
        p.addQuadCurve(to: b, control: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 2 * sag(a, b, cord: cord)))
        return p
    }

    /// A point on the wire and the direction it runs there, `t` in 0…1.
    static func point(_ a: CGPoint, _ b: CGPoint, _ t: CGFloat, cord: CGFloat? = nil) -> (p: CGPoint, angle: CGFloat) {
        let c = CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 - 2 * sag(a, b, cord: cord)), u = 1 - t
        let p = CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        let d = CGPoint(x: 2 * u * (c.x - a.x) + 2 * t * (b.x - c.x), y: 2 * u * (c.y - a.y) + 2 * t * (b.y - c.y))
        // The things on it hang down whichever end was hooked first: a string hung right to left runs the other way
        // (its angle near ±180°), which would turn every bulb upside down.
        return (p, d.x < 0 ? atan2(-d.y, -d.x) : atan2(d.y, d.x))
    }

    /// Where the bulbs hang: evenly along the wire, not on the knots at either end.
    static func bulbs(_ a: CGPoint, _ b: CGPoint, cord: CGFloat? = nil, kind: String = Lights.kind) -> [(p: CGPoint, angle: CGFloat)] {
        let length = cord ?? cordLength(span: hypot(b.x - a.x, b.y - a.y))
        let n = max(Int(length / spacing(kind)), 1)
        return (1...n).map { point(a, b, CGFloat($0) / CGFloat(n + 1), cord: cord) }
    }

    /// A pennant hanging from the cord (point down), in its own coordinates: the cord runs along x at y = 0.
    static let pennant: CGPath = {
        let p = CGMutablePath()
        p.addLines(between: [CGPoint(x: -5.5, y: 0), CGPoint(x: 5.5, y: 0), CGPoint(x: 0, y: -12)]); p.closeSubpath()
        return p
    }()

    /// What hangs at place `i` along a string: a pennant, or a piece of washing (shirt, sock, towel, shorts, dress)
    /// — its top edge on the cord (y = 0), hanging down.
    static func flag(_ kind: String, _ i: Int) -> CGPath {
        if kind == hearts { // a heart on a short thread
            let p = CGMutablePath()
            p.move(to: .zero); p.addLine(to: CGPoint(x: 0, y: -3))
            p.move(to: CGPoint(x: 0, y: -15))
            p.addCurve(to: CGPoint(x: -5.5, y: -6), control1: CGPoint(x: -2.5, y: -12), control2: CGPoint(x: -5.5, y: -10))
            p.addCurve(to: CGPoint(x: 0, y: -5), control1: CGPoint(x: -5.5, y: -3), control2: CGPoint(x: -1.5, y: -2.5))
            p.addCurve(to: CGPoint(x: 5.5, y: -6), control1: CGPoint(x: 1.5, y: -2.5), control2: CGPoint(x: 5.5, y: -3))
            p.addCurve(to: CGPoint(x: 0, y: -15), control1: CGPoint(x: 5.5, y: -10), control2: CGPoint(x: 2.5, y: -12))
            p.closeSubpath()
            return p
        }
        if kind == eggs { // an egg on a short thread, a band round its middle
            let p = CGMutablePath()
            p.move(to: .zero); p.addLine(to: CGPoint(x: 0, y: -3))
            p.addEllipse(in: CGRect(x: -4.6, y: -15.5, width: 9.2, height: 12.5))
            p.move(to: CGPoint(x: -4.4, y: -9.6)); p.addLine(to: CGPoint(x: 4.4, y: -9.6))
            return p
        }
        guard isClothesline(kind) else { return pennant }
        let p = CGMutablePath()
        switch i % 5 {
        case 0: // T-shirt
            p.addLines(between: [CGPoint(x: -4, y: 0), CGPoint(x: -9, y: -3), CGPoint(x: -7, y: -7), CGPoint(x: -5, y: -6),
                                 CGPoint(x: -5, y: -16), CGPoint(x: 5, y: -16), CGPoint(x: 5, y: -6), CGPoint(x: 7, y: -7),
                                 CGPoint(x: 9, y: -3), CGPoint(x: 4, y: 0), CGPoint(x: 2, y: -2), CGPoint(x: -2, y: -2)])
        case 1: // sock
            p.addLines(between: [CGPoint(x: -3, y: 0), CGPoint(x: 3, y: 0), CGPoint(x: 3, y: -10), CGPoint(x: 6, y: -13),
                                 CGPoint(x: 5, y: -16), CGPoint(x: -1, y: -16), CGPoint(x: -3, y: -12)])
        case 2: // towel
            p.addRoundedRect(in: CGRect(x: -6, y: -17, width: 12, height: 17), cornerWidth: 1.2, cornerHeight: 1.2)
        case 3: // shorts
            p.addLines(between: [CGPoint(x: -6, y: 0), CGPoint(x: 6, y: 0), CGPoint(x: 7, y: -11), CGPoint(x: 1.5, y: -11),
                                 CGPoint(x: 0, y: -5), CGPoint(x: -1.5, y: -11), CGPoint(x: -7, y: -11)])
        default: // little dress
            p.addLines(between: [CGPoint(x: -3, y: 0), CGPoint(x: 3, y: 0), CGPoint(x: 4, y: -6), CGPoint(x: 8, y: -17),
                                 CGPoint(x: -8, y: -17), CGPoint(x: -4, y: -6)])
        }
        p.closeSubpath()
        return p
    }

    /// Draws a string (wire, sockets, bulbs — or pennants) into a context: the palette tile and the editor's preview.
    static func draw(_ ctx: CGContext, from a: CGPoint, to b: CGPoint, alpha: CGFloat = 1, kind: String = Lights.kind) {
        ctx.saveGState()
        ctx.setAlpha(alpha)
        if isFuse(kind) { // a thick twisted cord with the ink outline, nothing hanging on it
            ctx.addPath(path(a, b)); ctx.setStrokeColor(ink); ctx.setLineWidth(3.4); ctx.setLineCap(.round); ctx.strokePath()
            ctx.addPath(path(a, b)); ctx.setStrokeColor(fuseColor); ctx.setLineWidth(1.8); ctx.strokePath()
            ctx.restoreGState()
            return
        }
        if isClothesline(kind) { ctx.addPath(path(a, b)); ctx.setStrokeColor(ink); ctx.setLineWidth(2.6); ctx.strokePath() }
        ctx.addPath(path(a, b)); ctx.setStrokeColor(isClothesline(kind) ? rope : isBunting(kind) ? ink : wire)
        ctx.setLineWidth(1.4); ctx.strokePath()
        let colors = colors(kind)
        if isBunting(kind) {
            for (i, flag) in bulbs(a, b, kind: kind).enumerated() {
                ctx.saveGState()
                ctx.translateBy(x: flag.p.x, y: flag.p.y); ctx.rotate(by: flag.angle)
                let shape = Self.flag(kind, i)
                ctx.addPath(shape); ctx.setFillColor(colors[i % colors.count]); ctx.fillPath()
                ctx.addPath(shape); ctx.setStrokeColor(ink); ctx.setLineWidth(1.2); ctx.setLineJoin(.round); ctx.strokePath()
                if isClothesline(kind) { peg(ctx) }
                ctx.restoreGState()
            }
            for end in [a, b] { ctx.setFillColor(ink); ctx.fillEllipse(in: CGRect(x: end.x - 2.2, y: end.y - 2.2, width: 4.4, height: 4.4)) }
            ctx.restoreGState()
            return
        }
        for (i, bulb) in bulbs(a, b, kind: kind).enumerated() {
            ctx.saveGState()
            ctx.translateBy(x: bulb.p.x, y: bulb.p.y)
            ctx.rotate(by: bulb.angle)
            let color = colors[i % colors.count]
            ctx.setShadow(offset: .zero, blur: 6, color: color)
            ctx.setFillColor(color); ctx.fillEllipse(in: CGRect(x: -2.2, y: -7.5, width: 4.4, height: 6.5))
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.setFillColor(wire); ctx.fill(CGRect(x: -1.6, y: -2, width: 3.2, height: 2.4))
            ctx.restoreGState()
        }
        for end in [a, b] { ctx.setFillColor(wire); ctx.fillEllipse(in: CGRect(x: end.x - 2.2, y: end.y - 2.2, width: 4.4, height: 4.4)) }
        ctx.restoreGState()
    }

    /// A wooden clothes peg on the cord.
    static func peg(_ ctx: CGContext) {
        let r = CGRect(x: -1.4, y: -3, width: 2.8, height: 5.5)
        ctx.setFillColor(CGColor(srgbRed: 0.78, green: 0.58, blue: 0.36, alpha: 1)); ctx.fill(r)
        ctx.setStrokeColor(ink); ctx.setLineWidth(0.8); ctx.stroke(r)
    }

    /// The palette tile.
    static let tile: CGImage = tile(kind)
    static func tile(_ kind: String) -> CGImage {
        let size = CGSize(width: 90, height: 40), k: CGFloat = 3
        let ctx = CGContext(data: nil, width: Int(size.width * k), height: Int(size.height * k), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: k, y: k)
        draw(ctx, from: CGPoint(x: 4, y: 34), to: CGPoint(x: 86, y: 34), kind: kind)
        return ctx.makeImage()!
    }
}

/// The lit string on the desktop: wire plus one glowing layer per bulb, twinkling on their own (no CPU).
@MainActor
final class LightsNode {
    let layer = CALayer()
    private let wire = CAShapeLayer()
    private var bulbs: [CALayer] = []
    private var ends: (CGPoint, CGPoint)?

    let kind: String
    private let outline = CAShapeLayer()

    init(bounds: CGRect, kind: String = Lights.kind) {
        self.kind = kind
        layer.frame = bounds
        wire.frame = bounds
        wire.fillColor = nil
        wire.strokeColor = Lights.isFuse(kind) ? Lights.fuseColor : Lights.isClothesline(kind) ? Lights.rope
            : Lights.isBunting(kind) ? Lights.ink : Lights.wire
        wire.lineWidth = Lights.isFuse(kind) ? 1.8 : 1.4
        wire.lineCap = .round
        if Lights.isFuse(kind) || Lights.isClothesline(kind) { // the cord's dark outline under it
            outline.frame = bounds; outline.fillColor = nil; outline.strokeColor = Lights.ink
            outline.lineWidth = Lights.isFuse(kind) ? 3.4 : 2.6; outline.lineCap = .round
            layer.addSublayer(outline)
        }
        layer.addSublayer(wire)
    }

    /// Re-hangs the string between `a` and `b` (only when an end has moved).
    private var frozenCord: CGFloat?

    func update(_ a: CGPoint, _ b: CGPoint, cord saved: CGFloat?) {
        if let e = ends, hypot(e.0.x - a.x, e.0.y - a.y) < 0.4, hypot(e.1.x - b.x, e.1.y - b.y) < 0.4 { return }
        // A string hung before cords had a length: its cord is fixed the first time it's seen.
        if saved == nil, frozenCord == nil { frozenCord = Lights.cordLength(span: hypot(b.x - a.x, b.y - a.y)) }
        let cord = saved ?? frozenCord
        ends = (a, b)
        wire.path = Lights.path(a, b, cord: cord)
        if Lights.isClothesline(kind) { outline.path = wire.path }
        if Lights.isFuse(kind) { outline.path = wire.path; return } // nothing hangs on a fuse
        let spots = Lights.bulbs(a, b, cord: cord, kind: kind)
        if spots.count != bulbs.count { rebuild(spots.count) }
        for (bulb, spot) in zip(bulbs, spots) {
            bulb.position = spot.p
            bulb.setAffineTransform(CGAffineTransform(rotationAngle: spot.angle))
        }
    }

    private func rebuild(_ count: Int) {
        bulbs.forEach { $0.removeFromSuperlayer() }
        let palette = Lights.colors(kind)
        if Lights.isBunting(kind) { // pennants: no glow, each flutters a little
            bulbs = (0..<count).map { i in
                let holder = CALayer()
                holder.bounds = CGRect(x: -6, y: -13, width: 12, height: 13)
                holder.anchorPoint = CGPoint(x: 0.5, y: 1) // its top edge (y 0, where the pennant hangs from) on the cord
                let flag = CAShapeLayer()
                flag.path = Lights.flag(kind, i)
                flag.fillColor = palette[i % palette.count]
                flag.strokeColor = Lights.ink; flag.lineWidth = 1.2; flag.lineJoin = .round
                if Lights.isClothesline(kind) { // its peg, and the wet washing sways a little more
                    let peg = CALayer()
                    peg.frame = CGRect(x: -1.4, y: -3, width: 2.8, height: 5.5)
                    peg.backgroundColor = CGColor(srgbRed: 0.78, green: 0.58, blue: 0.36, alpha: 1)
                    peg.borderColor = Lights.ink; peg.borderWidth = 0.8
                    flag.addSublayer(peg)
                }
                let flutter = CABasicAnimation(keyPath: "transform.rotation")
                let swing = Lights.isClothesline(kind) ? 0.13 : 0.08
                flutter.fromValue = -swing; flutter.toValue = swing
                flutter.duration = Double.random(in: 1.2...2); flutter.autoreverses = true; flutter.repeatCount = .infinity; flutter.preferredFrameRateRange = .decor
                flutter.timeOffset = Double.random(in: 0...2)
                flag.add(flutter, forKey: "flutter")
                holder.addSublayer(flag)
                layer.addSublayer(holder)
                return holder
            }
            return
        }
        bulbs = (0..<count).map { i in
            let color = palette[i % palette.count]
            let holder = CALayer() // turns with the wire; the bulb hangs below it
            holder.bounds = CGRect(x: -4, y: -9, width: 8, height: 9)
            holder.anchorPoint = CGPoint(x: 0.5, y: 1) // its top edge (y 0, the socket) on the wire, the bulb hanging below
            let socket = CALayer()
            socket.frame = CGRect(x: -1.6, y: -2, width: 3.2, height: 2.4)
            socket.backgroundColor = Lights.wire
            let bulb = CALayer()
            bulb.frame = CGRect(x: -2.2, y: -7.5, width: 4.4, height: 6.5)
            bulb.cornerRadius = 2.2
            bulb.backgroundColor = color
            bulb.shadowColor = color; bulb.shadowOpacity = 1; bulb.shadowRadius = 5; bulb.shadowOffset = .zero
            bulb.shadowPath = CGPath(roundedRect: bulb.bounds, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil) // (known shape: cheap)
            let twinkle = CABasicAnimation(keyPath: "opacity")
            twinkle.fromValue = 1; twinkle.toValue = 0.45
            twinkle.duration = Double.random(in: 0.9...2.2); twinkle.autoreverses = true; twinkle.repeatCount = .infinity; twinkle.preferredFrameRateRange = .decor
            twinkle.timeOffset = Double.random(in: 0...2)
            bulb.add(twinkle, forKey: "twinkle")
            holder.addSublayer(bulb)
            holder.addSublayer(socket)
            layer.addSublayer(holder)
            return holder
        }
    }
}
