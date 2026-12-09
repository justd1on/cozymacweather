import AppKit
import simd

/// The Christmas Cannon: built in Theme Studio and aimed there (drag the white dot at its muzzle: the direction is
/// where it points, the distance how hard it fires). On the desktop, drop or throw anyone — a person, Santa, a
/// reindeer — into its mouth: a second later they're shot along the dashed line. A cannon aimed at another one
/// lands them in that one, which fires them on in turn.
///
/// The pictures come from Blender (`scripts/make_xmas_cannon.py`): the carriage behind the barrel, the barrel (it
/// turns about its trunnion, the centre of its picture) and the near cheek and wheel in front of it.
@MainActor
enum Cannon {
    nonisolated static let kind = "xmas/cannon"

    // The pictures' geometry, in their pixels (all three share one scale; y from the bottom).
    /// The whole object: the carriage's 400 × 210 picture with room above it for the raised barrel.
    static let canvas = CGSize(width: 400, height: 280)
    static let carriage = CGSize(width: 400, height: 210)
    /// The trunnion, in the carriage picture (and so in the canvas).
    static let pivot = CGPoint(x: 200, y: 133.7)
    static let barrel = CGSize(width: 380, height: 90)
    /// From the trunnion to the mouth, along the barrel.
    static let reach: CGFloat = 160
    /// Where it stands: the near wheel's bottom.
    static let foot: CGFloat = 3

    /// Unaimed: up and to the right, firing about a third of the screen far.
    nonisolated static let defaultAim = 0.75
    nonisolated static let defaultPower = 820.0
    nonisolated static let powerRange = 320.0...1700.0
    /// Between something landing in the barrel and the shot.
    static let fuse: Float = 1

    static func aim(_ o: WorldObject) -> CGFloat { CGFloat(o.aim ?? defaultAim) }
    static func power(_ o: WorldObject) -> CGFloat { CGFloat(o.power ?? defaultPower) }

    /// One placed cannon on its display (display-local points).
    struct Geometry {
        var pivot: CGPoint
        var dir: CGVector      // unit, where it fires
        var mouth: CGPoint
        var k: CGFloat         // points per picture pixel
        var power: CGFloat
        var flipped: Bool      // aimed to the left: drawn mirrored
        var velocity: CGVector { CGVector(dx: dir.dx * power, dy: dir.dy * power) }
        /// What it holds onto when something flies or is dropped into it.
        var catchRadius: CGFloat { max(16, 40 * k) }
    }

    static func geometry(_ p: WorldLayout.Placed) -> Geometry {
        let f = p.frame
        let k = f.height / canvas.height
        let a = aim(p.object)
        let flipped = a > .pi / 2
        let px = flipped ? canvas.width - pivot.x : pivot.x
        let pv = CGPoint(x: f.minX + px * k, y: f.minY + pivot.y * k)
        let dir = CGVector(dx: cos(a), dy: sin(a))
        return Geometry(pivot: pv, dir: dir, mouth: CGPoint(x: pv.x + dir.dx * reach * k, y: pv.y + dir.dy * reach * k),
                        k: k, power: power(p.object), flipped: flipped)
    }

    // MARK: Pictures

    private static func picture(_ name: String) -> CGImage? {
        SpriteLibrary.image("xmas/\(name)")?.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }

    /// Theme Studio's picture of it: the three parts put together, aimed the default way.
    static func paletteImage() -> CGImage? {
        guard let back = picture("cannon_base"), let barrelImage = picture("cannon_barrel"), let front = picture("cannon_front"),
              let ctx = CGContext(data: nil, width: Int(canvas.width), height: Int(canvas.height), bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        ctx.interpolationQuality = .high
        let base = CGRect(origin: .zero, size: carriage)
        ctx.draw(back, in: base)
        ctx.saveGState()
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: defaultAim)
        ctx.draw(barrelImage, in: CGRect(x: -barrel.width / 2, y: -barrel.height / 2, width: barrel.width, height: barrel.height))
        ctx.restoreGState()
        ctx.draw(front, in: base)
        return ctx.makeImage()
    }

    /// The object's layers on the desktop: carriage, barrel, front, in a body that mirrors when aimed left.
    static func build(_ node: CALayer, size: CGSize, scale: CGFloat) {
        let k = size.height / canvas.height
        let body = CALayer()
        body.name = "cannonBody"
        body.frame = CGRect(origin: .zero, size: size)
        for (name, image, frame) in [("back", picture("cannon_base"), CGRect(x: 0, y: 0, width: carriage.width * k, height: carriage.height * k)),
                                     ("barrel", picture("cannon_barrel"), CGRect(x: 0, y: 0, width: barrel.width * k, height: barrel.height * k)),
                                     ("front", picture("cannon_front"), CGRect(x: 0, y: 0, width: carriage.width * k, height: carriage.height * k))] {
            let layer = CALayer()
            layer.name = name
            layer.contents = image
            layer.contentsScale = scale
            layer.contentsGravity = .resize
            layer.minificationFilter = .trilinear
            layer.frame = frame
            if name == "barrel" { layer.position = CGPoint(x: pivot.x * k, y: pivot.y * k) } // turns about its centre
            body.addSublayer(layer)
        }
        node.addSublayer(body)
    }

    /// Aims the barrel (and mirrors the cannon aimed left); shakes while loaded, kicks back when it fires.
    static func pose(_ node: CALayer, _ o: WorldObject, time: CFTimeInterval) {
        guard let body = node.sublayers?.first(where: { $0.name == "cannonBody" }),
              let barrelLayer = body.sublayers?.first(where: { $0.name == "barrel" }) else { return }
        let a = aim(o)
        let flipped = a > .pi / 2
        body.setAffine(flipped ? CGAffineTransform(scaleX: -1, y: 1) : .identity) // (about its centre)
        var angle = flipped ? .pi - a : a
        var kick: CGFloat = 0
        if let loaded = loadedAt[o.id] { angle += CGFloat(sin((time - loaded) * 60)) * 0.025 } // rumbling, about to go
        if let fired = firedAt[o.id], time - fired < 0.45 {
            let t = CGFloat((time - fired) / 0.45)
            kick = (1 - t) * (1 - t) * 14 * node.bounds.height / canvas.height
        }
        barrelLayer.setAffine(CGAffineTransform(rotationAngle: angle).translatedBy(x: -kick, y: 0))
    }

    /// Animals placed in Theme Studio (reindeer) that were picked up on the desktop: out as characters now (they
    /// can be thrown into a cannon), so their placed picture hides. Back in place in Theme Studio and next launch.
    static var freed: Set<UUID> = []
    nonisolated static func isAnimal(_ kind: String) -> Bool { kind.hasPrefix("reindeer/reindeer_idle") }

    /// Cannons with something in them (since when) and ones that just fired — the engine tells the world here.
    static var loadedAt: [UUID: CFTimeInterval] = [:]
    static var firedAt: [UUID: CFTimeInterval] = [:]
    /// Whether a cannon's barrel still moves (so the frame rate stays smooth meanwhile).
    static func isBusy(time: CFTimeInterval) -> Bool {
        !loadedAt.isEmpty || firedAt.values.contains { time - $0 < 0.5 }
    }

    // MARK: The way it fires

    /// The flight from `start` under the characters' gravity, until it comes down on something (`blocked` says
    /// whether the step from one point to the next crosses something that would stop it), leaves the screen, or
    /// reaches another cannon's mouth (that cannon's index in `mouths`).
    static func flight(from start: CGPoint, velocity: CGVector, bounds: CGSize, mouths: [(point: CGPoint, radius: CGFloat)],
                       blocked: (CGPoint, CGPoint) -> Bool) -> (points: [CGPoint], into: Int?) {
        var p = start, v = velocity
        var out = [p]
        let dt: CGFloat = 1 / 60, g = CGFloat(Physics.g)
        for step in 0..<360 {
            let old = p
            v.dy -= g * dt
            p = CGPoint(x: p.x + v.dx * dt, y: p.y + v.dy * dt)
            out.append(p)
            if step > 6, let i = mouths.firstIndex(where: { hypot($0.point.x - p.x, $0.point.y - p.y) < $0.radius }) { return (out, i) }
            if p.x < -20 || p.x > bounds.width + 20 || p.y < -20 { break }
            if v.dy < 0, blocked(old, p) { break }
        }
        return (out, nil)
    }

    /// Draws a flight as a dashed line (white over a dark edge, to read on any wallpaper), with a ring where it ends
    /// up in another cannon.
    static func drawFlight(_ ctx: CGContext, _ points: [CGPoint], into: CGPoint?, alpha: CGFloat = 1) {
        guard points.count > 1 else { return }
        let path = CGMutablePath()
        path.addLines(between: points)
        ctx.saveGState()
        ctx.setLineCap(.round)
        ctx.setLineDash(phase: 0, lengths: [7, 7])
        ctx.addPath(path); ctx.setStrokeColor(CGColor(gray: 0.08, alpha: 0.55 * alpha)); ctx.setLineWidth(4.5); ctx.strokePath()
        ctx.addPath(path); ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.95 * alpha)); ctx.setLineWidth(2.2); ctx.strokePath()
        ctx.restoreGState()
        if let into {
            let r = CGRect(x: into.x - 13, y: into.y - 13, width: 26, height: 26)
            ctx.setStrokeColor(CGColor(srgbRed: 1, green: 0.85, blue: 0.3, alpha: alpha)); ctx.setLineWidth(3)
            ctx.strokeEllipse(in: r)
        }
    }

    /// The same as a path for a shape layer (the flight shown on the desktop while a cannon is loaded).
    static func flightPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: points)
        return path
    }
}
