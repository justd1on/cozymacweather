import Foundation
import simd

struct Particle {
    var pos: SIMD2<Float>
    var vel: SIMD2<Float>
    var size: Float
    var rot: Float = 0
    var spin: Float = 0
    var phase: Float
    var depth: Float   // 0 = far/small/slow, 1 = near/large/fast
    var age: Float = 0
}

/// GPU instance layout — must match `Instance` in Shaders.metal.
struct Instance {
    var a: SIMD4<Float> // pos.xy, size, rotation
    var b: SIMD4<Float> // stretch, alpha, phase, depth
}

/// CPU particle simulation for one display, in that display's local points (origin bottom-left, y up).
final class ParticleSystem {
    var bounds: SIMD2<Float>
    private(set) var mode: WeatherMode = .snow
    private(set) var particles: [Particle] = []
    private var time: Float = 0

    init(bounds: SIMD2<Float>) { self.bounds = bounds }

    func update(dt: Float, mode: WeatherMode, target: Int, wind: Float) {
        if mode != self.mode {
            self.mode = mode
            particles.removeAll(keepingCapacity: true)
        }
        time += dt

        // New particles appear anywhere and fade in, so intensity changes never produce visible bands.
        if particles.count > target { particles.removeLast(particles.count - target) }
        while particles.count < target { particles.append(spawn(wind: wind, atTop: false)) }

        for i in particles.indices {
            step(&particles[i], dt: dt, wind: wind)
            let p = particles[i]
            let margin = p.size * 40
            if p.pos.y < -margin || p.pos.x < -bounds.x * 0.3 || p.pos.x > bounds.x * 1.3 {
                particles[i] = spawn(wind: wind, atTop: true)
            }
        }
    }

    private func step(_ p: inout Particle, dt: Float, wind: Float) {
        p.age += dt
        switch mode {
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
                            size: 0.8 + 0.6 * depth, phase: .random(in: 0...6.28), depth: depth)
        default:
            return Particle(pos: [x, y], vel: [0, -(22 + 58 * depth)],
                            size: 1.4 + 3.4 * depth * depth, spin: .random(in: -1...1),
                            phase: .random(in: 0...6.28), depth: depth)
        }
    }

    /// Writes render instances into a GPU buffer; returns the number written.
    func write(into out: UnsafeMutablePointer<Instance>, capacity: Int) -> Int {
        let n = min(particles.count, capacity)
        for i in 0..<n {
            let p = particles[i]
            let fade = min(p.age * 1.5, 1)
            switch mode {
            case .rain:
                out[i] = Instance(a: [p.pos.x, p.pos.y, p.size, atan2(p.vel.y, p.vel.x)],
                                  b: [11 + 8 * p.depth, fade * (0.35 + 0.45 * p.depth), p.phase, p.depth])
            default:
                out[i] = Instance(a: [p.pos.x, p.pos.y, p.size, p.rot],
                                  b: [1, fade * (0.45 + 0.55 * p.depth), p.phase, p.depth])
            }
        }
        return n
    }
}
