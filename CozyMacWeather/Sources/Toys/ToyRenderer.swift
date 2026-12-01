import AppKit
import simd

/// Where a toy rests: a surface plus its x offset from that surface's left end, so it rides along with windows.
struct Support {
    var id: SurfaceID
    var dx: Float
}

/// One interactive desktop entity. Sprites are drawn procedurally by the matching kind in Shaders.metal.
struct Toy {
    enum Kind { case snowball, snowman, tree, cabin }

    let id: Int
    var kind: Kind
    var radius: Float = 0          // snowball radius, or a snowman's bottom-ball radius
    var pos: SIMD2<Float>          // bottom centre, display-local points
    var vel: SIMD2<Float> = .zero
    var rot: Float = 0
    var spin: Float = 0
    var support: Support?
    var restsOn: Int?              // id of the snowball this one is stacked on
    var middle: Float = 0, head: Float = 0 // a snowman: the radii of its middle and top balls (as rolled)

    var isFree: Bool { support == nil && restsOn == nil }

    /// Half width / half height of the sprite. Snowman proportions match the shader (balls of r, 0.72r, 0.5r + hat).
    var half: SIMD2<Float> {
        switch kind {
        case .snowball: [radius, radius]
        case .snowman: [radius * 1.75, snowmanHeight / 2]
        case .tree: [17, 26]
        case .cabin: [15, 20]
        }
    }

    var center: SIMD2<Float> { pos + [0, half.y] }

    /// Each ball sinks a little into the one below (by 36 % of its own radius), like packed snow.
    var snowmanHeight: Float { 2 * radius + 1.64 * middle + 1.64 * head + head * 0.25 /* scarf knot room */ }

    /// Top of a snowball where the next one sits when stacking.
    var stackHeight: Float { pos.y + radius * 1.7 }

    /// Generous axis-aligned hit box, so small toys are easy to grab.
    func contains(_ p: SIMD2<Float>) -> Bool {
        let d = abs(p - center)
        return d.x < half.x + 4 && d.y < half.y + 4
    }

    var instance: Instance {
        let c = center
        switch kind {
        case .snowball: return Instance(a: [c.x, c.y, radius + 1, rot], b: [1, 1, Float(id), Instance.snowball])
        case .snowman:
            // The shader gets the balls' sizes in `phase`: whole part = middle/bottom × 100, fraction = top/bottom.
            let ratio = Float(Int(middle / max(radius, 0.1) * 100)) + min(head / max(radius, 0.1), 0.99)
            return Instance(a: [c.x, c.y, half.y, rot], b: [half.x / half.y, 1, ratio, Instance.snowman])
        case .tree: return Instance(a: [c.x, c.y, half.y, rot], b: [half.x / half.y, 1, Float(id), Instance.tree])
        case .cabin: return Instance(a: [c.x, c.y, half.y, rot], b: [half.x / half.y, 1, Float(id), Instance.cabin])
        }
    }
}

enum ToySprites {
    static let plowHalf = SIMD2<Float>(36, 20)
    static let cabinHeight: Float = 40
    /// The pulley sits this far above the cabin's bottom edge.
    static let pulleyHeight: Float = 36

    /// Mini snowplow; a negative stretch mirrors it so it always faces the way it drives.
    static func plow(x: Float, ground: Float, direction: Float, alpha: Float = 1) -> Instance {
        Instance(a: [x, ground + plowHalf.y, plowHalf.y, 0], b: [plowHalf.x / plowHalf.y * direction, alpha, 0, Instance.plow])
    }

    /// One straight piece of cable between two points.
    static func cable(from a: SIMD2<Float>, to b: SIMD2<Float>, alpha: Float) -> Instance {
        let d = b - a, thickness: Float = 1
        return Instance(a: [(a.x + b.x) / 2, (a.y + b.y) / 2, thickness, atan2(d.y, d.x)],
                        b: [length(d) / 2 / thickness + 0.5, alpha, 0, Instance.cable])
    }
}

/// A user-drawn cloud that snows (or rains) from its underside at its own intensity.
struct Cloud {
    let id: Int
    var center: SIMD2<Float>
    var half: SIMD2<Float>
    var intensity: Float          // 0.05…1
    var pending: Float = 0        // fractional particles carried to the next frame

    func contains(_ p: SIMD2<Float>) -> Bool {
        let d = abs(p - center)
        return d.x < half.x && d.y < half.y
    }

    var rect: CGRect {
        CGRect(x: CGFloat(center.x - half.x), y: CGFloat(center.y - half.y), width: CGFloat(half.x * 2), height: CGFloat(half.y * 2))
    }

    /// The shader reads the puff layout seed from the integer part of `phase` and the intensity from its fraction.
    func instance(alpha: Float = 0.97) -> Instance {
        Instance(a: [center.x, center.y, half.y, 0],
                 b: [half.x / half.y, alpha, Float(id % 97) + min(max(intensity, 0), 0.99), Instance.cloud])
    }
}

@MainActor
extension NSCursor {
    /// Little white cloud with a dark outline, shown while drawing a new cloud.
    static let cloud: NSCursor = {
        let size = NSSize(width: 34, height: 28)
        let image = NSImage(size: size, flipped: false) { _ in
            let config = NSImage.SymbolConfiguration(pointSize: 22, weight: .medium)
            guard let fill = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: nil)?
                    .withSymbolConfiguration(config.applying(.init(paletteColors: [.white]))),
                  let line = NSImage(systemSymbolName: "cloud", accessibilityDescription: nil)?
                    .withSymbolConfiguration(config.applying(.init(paletteColors: [.darkGray]))) else { return false }
            let r = CGRect(x: (size.width - fill.size.width) / 2, y: (size.height - fill.size.height) / 2,
                           width: fill.size.width, height: fill.size.height)
            fill.draw(in: r)
            line.draw(in: r)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }()
}
