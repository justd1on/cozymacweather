import CoreGraphics
import simd

struct Particle {
    var pos: SIMD2<Float>
    var vel: SIMD2<Float>
    var size: Float
    var rot: Float = 0
    var spin: Float = 0
    var phase: Float = .random(in: 0...6.28)
    var depth: Float = 1   // 0 = far/small/slow, 1 = near/large/fast
    var age: Float = 0
    var kind: WeatherMode

    /// A ballistic particle (spray, shaken-off snow, clump, drip) that dies when it lands.
    static func debris(_ kind: WeatherMode, at pos: SIMD2<Float>, velocity: SIMD2<Float>, size: Float) -> Particle {
        Particle(pos: pos, vel: velocity, size: size, age: 1, kind: kind)
    }

    var instance: Instance {
        let fade = min(age * 1.5, 1)
        let kindID = Float(kind.shaderID)
        switch kind {
        case .rain:
            let stretch = min(max(length(vel) / 85, 1.5), 19)
            return Instance(a: [pos.x, pos.y, size, atan2(vel.y, vel.x)],
                            b: [stretch, fade * (0.35 + 0.45 * depth), phase, kindID])
        default:
            return Instance(a: [pos.x, pos.y, size, rot], b: [1, fade * (0.45 + 0.55 * depth), phase, kindID])
        }
    }
}

/// GPU instance layout — must match `Instance` in Shaders.metal.
struct Instance {
    var a: SIMD4<Float> // pos.xy, size, rotation
    var b: SIMD4<Float> // stretch, alpha, phase, kind  (drifts: stretch, left top, right top, kind)

    static let snowDrift: Float = 8
    static let waterFilm: Float = 9
}

/// CPU simulation for one display, in that display's local points (origin bottom-left, y up).
@MainActor
final class ParticleSystem {
    static let maxDebris = 3000

    var bounds: SIMD2<Float>
    let bins = AccumulationBins()
    private(set) var mode: WeatherMode = .snow
    private(set) var particles: [Particle] = []
    private(set) var debris: [Particle] = []
    private var time: Float = 0
    private var lastCursor: SIMD2<Float>?

    init(bounds: SIMD2<Float>) { self.bounds = bounds }

    func update(dt: Float, mode: WeatherMode, target: Int, wind: Float, cursor: SIMD2<Float>,
                screen: CGRect, accumulate: Bool, melting: Bool) {
        if mode != self.mode {
            self.mode = mode
            particles.removeAll(keepingCapacity: true)
        }
        time += dt
        bins.sync(screen: screen)
        let collects = accumulate && (mode == .snow || mode == .rain)

        // New particles appear anywhere and fade in, so intensity changes never produce visible bands.
        if particles.count > target { particles.removeLast(particles.count - target) }
        while particles.count < target { particles.append(spawn(wind: wind, atTop: false)) }

        for i in particles.indices {
            let old = particles[i].pos
            step(&particles[i], dt: dt, wind: wind)
            let p = particles[i]
            let landed = collects && bins.land(from: old, to: p.pos, kind: p.kind, size: p.size)
            if landed || p.pos.y < -p.size * 40 || p.pos.x < -bounds.x * 0.3 || p.pos.x > bounds.x * 1.3 {
                particles[i] = spawn(wind: wind, atTop: true)
            }
        }

        for i in debris.indices {
            var p = debris[i]
            p.vel.y -= 600 * dt
            p.vel.x *= 1 - min(dt * 1.5, 1)
            p.vel.y = max(p.vel.y, p.kind == .rain ? -1100 : -(120 + p.size * 40))
            let old = p.pos
            p.pos += p.vel * dt
            if accumulate && bins.land(from: old, to: p.pos, kind: p.kind, size: p.size) { p.age = -1 }
            debris[i] = p
        }
        debris.removeAll { $0.age < 0 || $0.pos.y < -20 || $0.pos.x < -50 || $0.pos.x > bounds.x + 50 }

        // Melt fast when accumulation is off or the weather no longer produces snow.
        let melt: Float = !accumulate ? 4 : mode == .rain ? 0.15 : mode != .snow ? 0.5 : melting ? 0.03 : 0
        let cursorVelocity = lastCursor.map { (cursor - $0) / max(dt, 0.001) } ?? .zero
        lastCursor = cursor
        bins.update(dt: dt, melt: melt, cursor: length(cursorVelocity) > 40 ? cursor : nil,
                    cursorVelocity: cursorVelocity)

        debris += bins.released.prefix(max(Self.maxDebris - debris.count, 0))
        bins.released.removeAll(keepingCapacity: true)
    }

    private func step(_ p: inout Particle, dt: Float, wind: Float) {
        p.age += dt
        switch p.kind {
        case .rain:
            p.vel.x += (wind * 380 * (0.6 + 0.4 * p.depth) - p.vel.x) * min(dt * 2, 1)
        default: // snow (other modes get their own motion in Milestone 3)
            let sway = sin(time * (0.5 + p.depth * 0.7) + p.phase) * 22 * (0.4 + p.depth)
            p.vel.x = wind * 70 * (0.3 + p.depth) + sway
            p.rot += p.spin * dt
        }
        p.pos += p.vel * dt
    }

    private func spawn(wind: Float, atTop: Bool) -> Particle {
        let depth = Float.random(in: 0...1)
        // Bias spawn x upwind so a steady wind still covers the whole screen.
        let x = Float.random(in: -bounds.x * 0.15...bounds.x * 1.15) - wind * bounds.x * 0.25
        let y = atTop ? bounds.y + Float.random(in: 10...80) : Float.random(in: 0...bounds.y)
        switch mode {
        case .rain:
            return Particle(pos: [x, y], vel: [wind * 380, -(900 + 700 * depth)],
                            size: 0.8 + 0.6 * depth, depth: depth, kind: .rain)
        default:
            return Particle(pos: [x, y], vel: [0, -(22 + 58 * depth)], size: 1.4 + 3.4 * depth * depth,
                            spin: .random(in: -1...1), depth: depth, kind: .snow)
        }
    }

    /// Writes drifts first (so falling particles draw over them), then weather, then debris.
    func write(into out: UnsafeMutablePointer<Instance>, capacity: Int) -> Int {
        var n = bins.write(into: out, capacity: capacity)
        for p in particles where n < capacity { out[n] = p.instance; n += 1 }
        for p in debris where n < capacity { out[n] = p.instance; n += 1 }
        return n
    }
}
