import CoreGraphics
import simd

/// The world's physics constants, shared by everything that falls, flies or swings (snow, characters, shovels,
/// lamps, ice). The world is a cartoon scaled ~3x faster than real life (1 m ≈ 28 pt), consistently.
enum Physics {
    static let g: Float = 900                 // pt/s²
    /// The longest physics step for characters and toys (a 120 Hz frame is one step; 60 Hz, two).
    static let maxStep: Float = 1 / 110
    static let grainTerminal: Float = 70      // a few flakes / powder knocked loose: drifts down like snowfall
    static let clumpTerminal: Float = 250     // a packed lump
}

struct Particle {
    var pos: SIMD2<Float>
    var vel: SIMD2<Float>
    var size: Float
    var rot: Float = 0
    var spin: Float = 0
    var phase: Float = .random(in: 0...6.28)
    var depth: Float = 1   // 0 = far/small/slow, 1 = near/large/fast
    var age: Float = 0     // negative = waiting to appear (meteors)
    var kind: WeatherMode
    /// Snow it carries, added exactly to whatever it lands on (0: a snowflake of the weather; < 0: just spray, it
    /// adds nothing). Snow moved around the world is never created or lost.
    var mass: Float = 0
    /// Air drag (1/s, linear): falls at g/drag at most. 0: a thrown lump flying a clean ballistic arc.
    var drag: Float = 0

    /// A particle (spray, shaken-off snow, clump, drip) that flies and falls under gravity and dies when it lands.
    /// Light grains drift down slowly like snowfall, lumps fall faster; `ballistic` ones ignore the air.
    static func debris(_ kind: WeatherMode, at pos: SIMD2<Float>, velocity: SIMD2<Float>, size: Float,
                       mass: Float = -1, ballistic: Bool = false) -> Particle {
        let terminal = size < 2.5 ? Physics.grainTerminal : Physics.clumpTerminal
        return Particle(pos: pos, vel: velocity, size: size, age: 1, kind: kind, mass: mass,
                        drag: ballistic || kind == .rain ? 0 : Physics.g / terminal)
    }

    var instance: Instance {
        let fade = min(age * 1.5, 1)
        let id = Float(kind.shaderID)
        switch kind {
        case .snow:
            return Instance(a: [pos.x, pos.y, size, rot], b: [1, fade * (0.45 + 0.55 * depth), phase, id])
        case .confetti, .clear: // a little paper rectangle (it flips over in the shader)
            return Instance(a: [pos.x, pos.y, size, rot], b: [0.5, fade * (0.6 + 0.4 * depth), phase, id])
        case .rain:
            let stretch = min(max(length(vel) / 85, 1.5), 19)
            return Instance(a: [pos.x, pos.y, size, atan2(vel.y, vel.x)],
                            b: [stretch, fade * (0.35 + 0.45 * depth), phase, id])
        case .blossom, .leaves, .dandelions, .shamrocks:
            return Instance(a: [pos.x, pos.y, size, rot], b: [1, fade * (0.75 + 0.25 * depth), phase, id])
        case .fireflies:
            return Instance(a: [pos.x, pos.y, size, 0], b: [1, fade, phase, id])
        case .meteors:
            return Instance(a: [pos.x, pos.y, size, atan2(vel.y, vel.x)], b: [26, 1, phase, id])
        case .fog:
            return Instance(a: [pos.x, pos.y, size, 0], b: [1, min(age * 0.3, 1) * (0.10 + 0.12 * depth), phase, id])
        }
    }
}

/// GPU instance layout — must match `Instance` in Shaders.metal.
struct Instance {
    var a: SIMD4<Float> // pos.xy, size (half height), rotation
    var b: SIMD4<Float> // stretch (width / height), alpha, phase, kind   (drifts: stretch, left top, right top, kind)

    static let snowDrift: Float = 8
    static let waterFilm: Float = 9
    static let snowDriftSoft: Float = 17 // a drift slice on a rounded corner: no rim line
    static let spark: Float = 20         // a firework spark (light)
    static let snowball: Float = 10
    static let snowman: Float = 11
    static let plow: Float = 12
    static let tree: Float = 13
    static let cabin: Float = 14
    static let cable: Float = 15
    static let cloud: Float = 16
}

/// CPU simulation for one display, in that display's local points (origin bottom-left, y up).
@MainActor
final class ParticleSystem {
    static let maxDebris = 3000
    static let maxExtras = 5000

    var bounds: SIMD2<Float>
    let bins = AccumulationBins()
    private(set) var mode: WeatherMode = .snow
    private(set) var particles: [Particle] = []
    private(set) var debris: [Particle] = []
    /// New Year's Eve fireworks (only while it's the weather).
    let fireworks = Fireworks()
    /// The New Year's Eve theme is on (set by the renderer each frame).
    var fireworksOn = false
    /// Weather emitted by user-drawn clouds: moves like normal weather but is never respawned.
    private(set) var extras: [Particle] = []
    private var time: Float = 0
    private var lastCursor: SIMD2<Float>?

    init(bounds: SIMD2<Float>) { self.bounds = bounds }

    /// Another theme came on: nothing of the last one's weather stays, falling or lying.
    func clearAll() {
        particles.removeAll(keepingCapacity: true)
        extras.removeAll(); debris.removeAll()
        bins.clear()
    }

    /// - Parameter plow: whether a fast cursor may plow drifts (off while the user drags a toy).
    func update(dt: Float, mode: WeatherMode, target: Int, wind: Float, cursor: SIMD2<Float>, plow: Bool,
                screen: CGRect, accumulate: Bool, melting: Bool) {
        if mode != self.mode {
            self.mode = mode
            particles.removeAll(keepingCapacity: true)
        }
        time += dt
        bins.sync(screen: screen)
        let collects = accumulate && (mode == .snow || mode == .rain)

        var cursorVelocity = lastCursor.map { (cursor - $0) / max(dt, 0.001) } ?? .zero
        if length(cursorVelocity) > 2500 { cursorVelocity = normalize(cursorVelocity) * 2500 }
        lastCursor = cursor
        // The pointer is an invisible ball: snow lying on the edges gives way to it (see `Surface.push`), and
        // falling snow bounces off it.
        let ball = AccumulationBins.ball(at: cursor)
        let hits = plow && (mode == .snow || mode == .rain)

        // New particles appear anywhere and fade in, so intensity changes never produce visible bands.
        if particles.count > target { particles.removeLast(particles.count - target) }
        while particles.count < target { particles.append(spawn(wind: wind, atTop: false)) }

        for i in particles.indices {
            let old = particles[i].pos
            step(&particles[i], dt: dt, wind: wind, cursor: cursor, cursorVelocity: cursorVelocity)
            if hits { bounce(&particles[i], off: ball, velocity: cursorVelocity, keepVelocity: true) }
            let p = particles[i]
            let landed = collects && bins.land(from: old, to: p.pos, kind: p.kind, size: p.size, depth: p.depth)
            if landed || isGone(p) { particles[i] = spawn(wind: wind, atTop: true) }
        }

        for i in extras.indices {
            let old = extras[i].pos
            step(&extras[i], dt: dt, wind: wind, cursor: cursor, cursorVelocity: cursorVelocity)
            if accumulate && bins.land(from: old, to: extras[i].pos, kind: extras[i].kind, size: extras[i].size, depth: extras[i].depth) {
                extras[i].age = -1
            }
        }
        extras.removeAll { $0.age < 0 || isGone($0) }

        for i in debris.indices {
            var p = debris[i]
            if p.drag > 0 {
                // Exact linear-drag step towards the moving air (it drifts with the wind like the snowfall) at
                // terminal speed g/drag — the same at any frame rate.
                let e = exp(-p.drag * dt)
                let air = SIMD2<Float>(wind * 56, -Physics.g / p.drag)
                p.vel = p.vel * e + air * (1 - e)
            } else {
                p.vel.y -= Physics.g * dt
            }
            if p.kind == .rain { p.vel.y = max(p.vel.y, -1100) }
            let old = p.pos
            p.pos += p.vel * dt
            if plow { bounce(&p, off: ball, velocity: cursorVelocity, keepVelocity: false) }
            if accumulate && bins.land(from: old, to: p.pos, kind: p.kind, size: p.size, mass: p.mass) { p.age = -1 }
            debris[i] = p
        }
        debris.removeAll { $0.age < 0 || $0.pos.y < -20 || $0.pos.x < -50 || $0.pos.x > bounds.x + 50 }

        // Melt fast when accumulation is off or the weather no longer produces snow.
        let melt: Float = !accumulate ? 4 : mode == .rain ? 0.15 : mode != .snow ? 0.5 : melting ? 0.03 : 0
        bins.update(dt: dt, melt: melt, ball: plow ? ball : nil, ballVelocity: cursorVelocity)

        fireworks.update(dt: dt, enabled: fireworksOn, bounds: bounds)
        debris += bins.released.prefix(max(Self.maxDebris - debris.count, 0))
        bins.released.removeAll(keepingCapacity: true)
    }

    /// Something thrown into the air that adds nothing where it lands (foam, confetti from a burst balloon).
    func spray(_ particle: Particle) {
        guard debris.count < Self.maxDebris else { return }
        var p = particle
        p.mass = -1
        debris.append(p)
    }

    func emit(_ particle: Particle) {
        if extras.count < Self.maxExtras { extras.append(particle) }
    }

    /// A fresh snowflake or raindrop at `pos`, as the weather itself would spawn it.
    static func precipitation(_ kind: WeatherMode, at pos: SIMD2<Float>) -> Particle {
        let depth = Float.random(in: 0...1)
        return kind == .rain
            ? Particle(pos: pos, vel: [0, -(900 + 700 * depth)], size: 0.8 + 0.6 * depth, depth: depth, kind: .rain)
            : Particle(pos: pos, vel: [0, -(22 + 58 * depth)], size: 1.4 + 3.4 * depth * depth,
                       spin: .random(in: -1...1), depth: depth, kind: .snow)
    }

    private func isGone(_ p: Particle) -> Bool {
        switch p.kind {
        case .fog: false // wraps around horizontally instead
        case .fireflies: p.pos.x < -60 || p.pos.x > bounds.x + 60 || p.pos.y < -60 || p.pos.y > bounds.y + 60
        case .meteors: p.pos.x < -300 || p.pos.y < -300 || p.pos.x > bounds.x + 600
        default:
            p.pos.y < -(p.kind == .rain ? p.size * 40 : p.size * 4 + 20)
                || p.pos.x < -bounds.x * 0.3 || p.pos.x > bounds.x * 1.3
        }
    }

    private func step(_ p: inout Particle, dt: Float, wind: Float, cursor: SIMD2<Float>, cursorVelocity cv: SIMD2<Float>) {
        p.age += dt
        switch p.kind {
        case .snow:
            // A slow drift from side to side plus the quick flutter of a tumbling flake (~1.5 s).
            let sway = sin(time * (0.5 + p.depth * 0.7) + p.phase) * 22 * (0.4 + p.depth)
                + sin(time * 4.2 + p.phase * 3.1) * 5 * (0.5 + p.depth)
            p.vel.x = wind * 70 * (0.3 + p.depth) + sway
            p.rot += p.spin * dt

        case .confetti, .clear:
            break // (a burst of confetti is debris: it flies under gravity, not as weather)

        case .rain:
            p.vel.x += (wind * 380 * (0.6 + 0.4 * p.depth) - p.vel.x) * min(dt * 2, 1)

        case .blossom, .leaves, .dandelions, .shamrocks:
            let leaves = p.kind == .leaves || p.kind == .shamrocks
            // Leaves get periodic gusts; everything relaxes toward wind + sway, so cursor kicks fade out naturally.
            let gust: Float = leaves ? 1 + 0.9 * max(sin(time * 0.35) * sin(time * 0.13 + 1), 0) : 1
            let (fall, sway, push): (Float, Float, Float) =
                leaves ? (55, 40, 150) : p.kind == .blossom ? (32, 28, 130) : (10, 16, 110)
            var target = SIMD2<Float>(wind * push * gust * (0.4 + p.depth) + sin(time * (0.5 + p.depth * 0.6) + p.phase) * sway,
                                      -fall * (0.5 + p.depth))
            if p.kind == .dandelions { target.y += sin(time * 0.35 + p.phase) * 16 } // occasional lift
            p.vel += (target - p.vel) * min(dt * 1.5, 1)
            turbulence(&p, cursor: cursor, velocity: cv, radius: leaves ? 150 : 110, dt: dt)
            p.spin += (-p.spin * 0.5) * dt * (abs(p.spin) > 3 ? 1 : 0)
            p.rot += p.spin * dt * gust

        case .fireflies:
            var accel = SIMD2<Float>(sin(time * 0.8 + p.phase * 3), cos(time * 0.6 + p.phase * 5)) * 70
            let toCursor = cursor - p.pos
            let d = length(toCursor)
            if d < 450, d > 1 {
                let dir = toCursor / d
                accel += dir * (d < 50 ? -120 : 160 * (1 - d / 450))          // gather, with a little personal space
                accel += SIMD2(-dir.y, dir.x) * 70 * (p.phase > 3.14 ? 1 : -1) // and circle the cursor
            }
            if p.pos.x < 20 { accel.x += 80 } else if p.pos.x > bounds.x - 20 { accel.x -= 80 }
            if p.pos.y < 20 { accel.y += 80 } else if p.pos.y > bounds.y - 20 { accel.y -= 80 }
            p.vel += accel * dt
            p.vel *= 1 - min(dt * 0.8, 1)
            if length(p.vel) > 140 { p.vel = normalize(p.vel) * 140 }

        case .meteors:
            guard p.age >= 0 else { return } // still waiting for its time slot

        case .fog:
            p.vel.x += (wind * 25 + 6 * sin(p.phase) - p.vel.x) * min(dt * 0.5, 1)
            p.vel.y = sin(time * 0.1 + p.phase) * 3
            let away = p.pos - cursor, d = length(away)
            if d < p.size, d > 1 {
                let f = 1 - d / p.size
                p.vel += (away / d * 60 + cv * 0.6) * f * dt
            }
            if p.pos.x > bounds.x + p.size { p.pos.x = -p.size } else if p.pos.x < -p.size { p.pos.x = bounds.x + p.size }
        }
        p.pos += p.vel * dt
    }

    /// Something inside the pointer's ball is put back on its surface; a lump of snow also bounces off it (a
    /// little — snow is soft) and is carried along by a moving ball. A falling flake just slips round it
    /// (`keepVelocity`: its fall is its own, set every frame).
    private func bounce(_ p: inout Particle, off ball: SIMD2<Float>, velocity v: SIMD2<Float>, keepVelocity: Bool) {
        let d = p.pos - ball, r = AccumulationBins.ballRadius
        let dist = length(d)
        guard dist < r else { return }
        let normal = dist > 0.001 ? d / dist : SIMD2<Float>(0, 1)
        p.pos = ball + normal * (r + 0.3)
        guard !keepVelocity else { return }
        let into = dot(p.vel - v, normal)
        if into < 0 { p.vel -= normal * into * 1.25 }
    }

    /// The cursor's motion kicks nearby light particles along and sets them tumbling.
    private func turbulence(_ p: inout Particle, cursor: SIMD2<Float>, velocity cv: SIMD2<Float>, radius: Float, dt: Float) {
        let d = length(p.pos - cursor)
        guard d < radius else { return }
        let f = 1 - d / radius
        p.vel += cv * f * 0.7 * min(dt * 6, 1)
        p.spin = min(max(p.spin + (cv.x > 0 ? -1 : 1) * f * length(cv) * 0.004 * dt * 30, -8), 8)
    }

    private func spawn(wind: Float, atTop: Bool) -> Particle {
        let depth = Float.random(in: 0...1)
        // Bias spawn x upwind so a steady wind still covers the whole screen.
        let x = Float.random(in: -bounds.x * 0.15...bounds.x * 1.15) - wind * bounds.x * 0.25
        let y = atTop ? bounds.y + Float.random(in: 10...80) : Float.random(in: 0...bounds.y)
        let anywhere = SIMD2<Float>(.random(in: 0...bounds.x), .random(in: 0...bounds.y))

        switch mode {
        case .snow:
            return Particle(pos: [x, y], vel: [0, -(22 + 58 * depth)], size: 1.4 + 3.4 * depth * depth,
                            spin: .random(in: -1...1), depth: depth, kind: .snow)
        case .confetti, .clear: // (never asked for: no theme rains these)
            return Particle(pos: [x, y], vel: [0, -(28 + 40 * depth)], size: 2.0 + 2.2 * depth,
                            spin: .random(in: -4...4), depth: depth, kind: .confetti)
        case .rain:
            return Particle(pos: [x, y], vel: [wind * 380, -(900 + 700 * depth)],
                            size: 0.8 + 0.6 * depth, depth: depth, kind: .rain)
        case .blossom:
            return Particle(pos: [x, y], vel: [wind * 60, -30], size: 3.8 + 2.6 * depth,
                            spin: .random(in: -2...2), depth: depth, kind: .blossom)
        case .leaves:
            return Particle(pos: [x, y], vel: [wind * 80, -50], size: 6.5 + 5.5 * depth,
                            spin: .random(in: -3...3), depth: depth, kind: .leaves)
        case .shamrocks:
            return Particle(pos: [x, y], vel: [wind * 80, -50], size: 6 + 4.5 * depth,
                            spin: .random(in: -3...3), depth: depth, kind: .shamrocks)
        case .dandelions:
            return Particle(pos: [x, y], vel: [wind * 60, -10], size: 7 + 5 * depth,
                            spin: .random(in: -0.3...0.3), depth: depth, kind: .dandelions)
        case .fireflies:
            return Particle(pos: anywhere, vel: [.random(in: -30...30), .random(in: -30...30)],
                            size: 12 + 10 * depth, depth: depth, kind: .fireflies)
        case .fog:
            return Particle(pos: [anywhere.x, .random(in: 0...bounds.y * 0.8)], vel: [wind * 25, 0],
                            size: 120 + 140 * depth, depth: depth, kind: .fog)
        case .meteors:
            // Time-hashed: each meteor waits a random slot before streaking across the upper sky.
            let dir = normalize(SIMD2<Float>(-1, .random(in: -0.6 ... -0.3)))
            return Particle(pos: [.random(in: bounds.x * 0.2...bounds.x * 1.1), .random(in: bounds.y * 0.45...bounds.y * 1.05)],
                            vel: dir * Float.random(in: 900...1500), size: 2 + 1.2 * depth, depth: depth,
                            age: -.random(in: 0...(atTop ? 7 : 10)), kind: .meteors)
        }
    }

    /// Writes weather particles, then debris (drifts and toys are written before this by the renderer).
    func write(into out: UnsafeMutablePointer<Instance>, at start: Int, capacity: Int) -> Int {
        var n = start
        for p in particles where n < capacity && p.age >= 0 { out[n] = p.instance; n += 1 }
        for p in extras where n < capacity { out[n] = p.instance; n += 1 }
        for p in debris where n < capacity { out[n] = p.instance; n += 1 }
        return n
    }
}
