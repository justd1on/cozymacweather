import CoreGraphics
import QuartzCore
import simd

enum SurfaceID: Hashable {
    case floor, dock, window(CGWindowID)
}

/// A 1D height map along one horizontal edge (window top, Dock top or screen bottom), in display-local points.
struct Surface {
    static let binWidth: Float = 4

    var origin: SIMD2<Float>          // left end of the edge
    var sides: SIMD2<Float>           // x of the owner's vertical sides, where runoff drips down
    var snow: [Float]
    var water: [Float]
    var visible: [Bool]               // false where a window in front covers the edge
    let maxHeight: Float
    let collectsWater: Bool
    var present = true
    var hiddenSince: CFTimeInterval = 0
    var lastVelocity: SIMD2<Float> = .zero
    var reversals: [CFTimeInterval] = []
    var spill: Float = 0
    var drips: SIMD2<Float> = .zero   // runoff waiting at the left / right corner

    init(maxHeight: Float, collectsWater: Bool) {
        (origin, sides, snow, water, visible) = (.zero, .zero, [], [], [])
        self.maxHeight = maxHeight
        self.collectsWater = collectsWater
    }

    var width: Float { Float(snow.count) * Self.binWidth }

    func x(_ i: Int) -> Float { origin.x + (Float(i) + 0.5) * Self.binWidth }

    func bin(at x: Float) -> Int? {
        let i = Int(((x - origin.x) / Self.binWidth).rounded(.down))
        return i >= 0 && i < snow.count ? i : nil
    }

    mutating func resize(width: Float) {
        let n = max(Int(width / Self.binWidth), 1)
        guard n != snow.count else { return }
        func fit(_ a: [Float]) -> [Float] { Array(a.prefix(n)) + Array(repeating: 0, count: max(n - a.count, 0)) }
        snow = fit(snow)
        water = fit(water)
        visible = Array(repeating: true, count: n)
    }

    /// Deposits a particle that crossed this surface (or the drift on top of it) between `a` and `b`.
    mutating func catches(from a: SIMD2<Float>, to b: SIMD2<Float>, kind: WeatherMode, size: Float) -> Bool {
        guard present, let i = bin(at: b.x), visible[i] else { return false }
        let top = origin.y + snow[i]
        guard a.y >= top, b.y < top else { return false }
        if kind == .rain {
            guard collectsWater else { return false }
            water[i] = min(water[i] + 0.3, 2.5)
        } else {
            let amount = size * 0.25
            snow[i] += amount * 0.5
            if i > 0 { snow[i - 1] += amount * 0.25 }
            if i + 1 < snow.count { snow[i + 1] += amount * 0.25 }
        }
        return true
    }

    /// Angle-of-repose smoothing, melting, edge spill and rain runoff.
    mutating func settle(dt: Float, melt: Float, released: inout [Particle]) {
        let n = snow.count, slope: Float = 1.4
        for _ in 0..<2 {
            for i in 0..<(n - 1) {
                let d = snow[i] - snow[i + 1]
                guard abs(d) > slope else { continue }
                let t = (abs(d) - slope) * 0.5 * (d > 0 ? 1 : -1)
                snow[i] -= t
                snow[i + 1] += t
            }
        }
        for e in Set([0, n - 1]) where snow[e] > slope {
            spill += snow[e] - slope
            snow[e] = slope
        }
        if spill > 0.8 {
            spill -= 0.8
            let e = Bool.random() ? 0 : n - 1
            released.append(.debris(.snow, at: [x(e) + (e == 0 ? -3 : 3), origin.y + 1],
                                    velocity: [.random(in: -20...20), 0], size: .random(in: 1.4...2.4)))
        }
        for i in 0..<n {
            snow[i] = min(max(snow[i] - (melt + melt * 0.15 * snow[i]) * dt, 0), maxHeight)
        }

        guard collectsWater else { return }
        // Water flows outward from the middle toward the nearest corner, then drips down the side.
        let k = min(dt * 18, 1), mid = n / 2
        for i in 0..<mid {
            let f = water[i] * k
            water[i] -= f
            if i == 0 { drips.x += f } else { water[i - 1] += f }
        }
        for i in stride(from: n - 1, through: mid, by: -1) {
            let f = water[i] * k
            water[i] -= f
            if i == n - 1 { drips.y += f } else { water[i + 1] += f }
        }
        for i in 0..<n { water[i] *= 1 - min(dt * 0.15, 1) }
        for side in 0..<2 where drips[side] > 0.5 {
            drips[side] -= 0.5
            let x = side == 0 ? sides.x - 1.5 : sides.y + 1.5
            released.append(.debris(.rain, at: [x, origin.y - 2], velocity: [0, -40], size: 0.9))
        }
    }

    /// Cursor moving through the drift sprays its snow outward and clears those bins.
    mutating func plow(cursor c: SIMD2<Float>, velocity v: SIMD2<Float>, released: inout [Particle]) {
        guard present, c.y > origin.y - 4, c.y < origin.y + maxHeight + 6 else { return }
        let r: Float = 12
        let lo = max(Int((c.x - r - origin.x) / Self.binWidth), 0)
        let hi = min(Int((c.x + r - origin.x) / Self.binWidth), snow.count - 1)
        guard lo <= hi else { return }
        for i in lo...hi where visible[i] && snow[i] > 0.3 && c.y < origin.y + snow[i] + 4 {
            let away: Float = x(i) < c.x ? -1 : 1
            for _ in 0..<min(Int(snow[i] / 1.5) + 1, 4) {
                released.append(.debris(.snow, at: [x(i), origin.y + .random(in: 0...snow[i])],
                                        velocity: [v.x * 0.35 + away * .random(in: 20...110), .random(in: 90...300)],
                                        size: .random(in: 1.4...2.8)))
            }
            snow[i] = 0
        }
    }

    /// Shaken or flung window: everything on it becomes free-falling particles again.
    mutating func release(velocity: SIMD2<Float>, into released: inout [Particle]) {
        for i in snow.indices where snow[i] > 0.3 {
            for _ in 0..<min(Int(snow[i] / 2) + 1, 3) {
                released.append(.debris(.snow, at: [x(i) + .random(in: -2...2), origin.y + .random(in: 0...snow[i])],
                                        velocity: velocity + [.random(in: -60...60), .random(in: 0...140)],
                                        size: .random(in: 1.5...3.2)))
            }
            snow[i] = 0
        }
        for i in water.indices where water[i] > 0.4 {
            released.append(.debris(.rain, at: [x(i), origin.y], velocity: velocity * 0.5, size: 0.9))
            water[i] = 0
        }
    }

    /// Closed or minimized window: its drift falls as a few heavy clumps.
    func clumps() -> [Particle] {
        stride(from: 0, to: snow.count, by: 3).compactMap { i in
            let mass = snow[i..<min(i + 3, snow.count)].reduce(0, +)
            guard mass > 0.6 else { return nil }
            return .debris(.snow, at: [x(i + 1), origin.y + mass / 6],
                           velocity: [.random(in: -15...15), .random(in: -10...30)], size: min(2.2 + mass * 0.12, 6.5))
        }
    }

    /// Emits one instance per bin: a quad whose top is a slope between the neighbouring heights.
    func write(_ h: [Float], kind: Float, scale: Float, into out: UnsafeMutablePointer<Instance>,
               at start: Int, capacity: Int) -> Int {
        var n = start
        let count = h.count
        for i in 0..<count where visible[i] {
            guard n < capacity else { break }
            let left = i == 0 ? 0 : (h[i - 1] + h[i]) * 0.5 * scale
            let right = i == count - 1 ? 0 : (h[i] + h[i + 1]) * 0.5 * scale
            let top = max(left, right)
            guard top > 0.25 else { continue }
            let half = top * 0.5
            out[n] = Instance(a: [x(i), origin.y + half, half, 0],
                              b: [Self.binWidth * 0.5 / half, left / top, right / top, kind])
            n += 1
        }
        return n
    }
}

/// All accumulation surfaces of one display, kept in sync with `WindowTracker`.
@MainActor
final class AccumulationBins {
    private(set) var surfaces: [SurfaceID: Surface] = [:]
    /// Particles released this frame (spray, shaken-off snow, clumps, drips); drained by `ParticleSystem`.
    var released: [Particle] = []
    private var generation = -1

    func sync(screen: CGRect) {
        let tracker = WindowTracker.shared
        guard tracker.generation != generation else { return }
        generation = tracker.generation
        let now = CACurrentMediaTime()
        let base = SIMD2(Float(screen.minX), Float(screen.minY))
        var seen: Set<SurfaceID> = [.floor]

        let dock = tracker.dockFrame.flatMap { $0.intersects(screen) && $0.maxY - screen.minY > 8 ? $0 : nil }
        update(.floor, edge: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: 0),
               sides: [0, Float(screen.width)], maxHeight: 46, water: false, base: base,
               occluders: dock.map { [$0] } ?? [], now: now)
        if let dock {
            seen.insert(.dock)
            update(.dock, edge: CGRect(x: dock.minX, y: dock.maxY, width: dock.width, height: 0),
                   sides: [Float(dock.minX), Float(dock.maxX)] - base.x, maxHeight: 26, water: true, base: base,
                   occluders: [], now: now)
        }

        var occluders = dock.map { [$0] } ?? []
        for w in tracker.windows {
            defer { occluders.append(w.frame) }
            let f = w.frame
            guard f.maxY > screen.minY, f.maxY < screen.maxY, f.maxX > screen.minX, f.minX < screen.maxX else { continue }
            let inset: CGFloat = 8 // keep drifts off the rounded window corners
            seen.insert(.window(w.id))
            update(.window(w.id), edge: CGRect(x: f.minX + inset, y: f.maxY, width: f.width - inset * 2, height: 0),
                   sides: [Float(f.minX), Float(f.maxX)] - base.x, maxHeight: 22, water: true, base: base,
                   occluders: occluders, velocity: w.velocity, now: now)
        }

        for (id, surface) in surfaces where surface.present && !seen.contains(id) {
            if now - tracker.lastSpaceChange < 1 {
                // Switched Spaces: keep the drift for when the window comes back.
                surfaces[id]?.present = false
                surfaces[id]?.hiddenSince = now
            } else {
                released += surface.clumps()
                surfaces[id] = nil
            }
        }
        surfaces = surfaces.filter { $0.value.present || now - $0.value.hiddenSince < 600 }
    }

    private func update(_ id: SurfaceID, edge: CGRect, sides: SIMD2<Float>, maxHeight: Float, water: Bool,
                        base: SIMD2<Float>, occluders: [CGRect], velocity: CGVector = .zero, now: CFTimeInterval) {
        var s = surfaces.removeValue(forKey: id) ?? Surface(maxHeight: maxHeight, collectsWater: water)
        s.origin = SIMD2(Float(edge.minX), Float(edge.minY)) - base
        s.sides = sides
        s.present = true
        s.resize(width: Float(edge.width))
        for i in s.visible.indices {
            let p = CGPoint(x: edge.minX + CGFloat((Float(i) + 0.5) * Surface.binWidth), y: edge.minY + 1)
            s.visible[i] = !occluders.contains { $0.contains(p) }
        }

        // Fast fling or a back-and-forth shake throws the drift off; slow moves just carry it along.
        let v = SIMD2(Float(velocity.dx), Float(velocity.dy))
        if length(v) > 350, length(s.lastVelocity) > 350, dot(v, s.lastVelocity) < 0 { s.reversals.append(now) }
        s.reversals.removeAll { now - $0 > 1.2 }
        if length(v) > 2400 || s.reversals.count >= 2 {
            s.release(velocity: v * 0.5, into: &released)
            s.reversals.removeAll()
        }
        s.lastVelocity = v
        surfaces[id] = s
    }

    func land(from a: SIMD2<Float>, to b: SIMD2<Float>, kind: WeatherMode, size: Float) -> Bool {
        guard b.y < a.y else { return false }
        for i in surfaces.values.indices {
            if surfaces.values[i].catches(from: a, to: b, kind: kind, size: size) { return true }
        }
        return false
    }

    func update(dt: Float, melt: Float, cursor: SIMD2<Float>?, cursorVelocity: SIMD2<Float>) {
        for i in surfaces.values.indices where surfaces.values[i].present {
            surfaces.values[i].settle(dt: dt, melt: melt, released: &released)
            if let cursor { surfaces.values[i].plow(cursor: cursor, velocity: cursorVelocity, released: &released) }
        }
    }

    /// Height a toy rests at on `id` at local x (sunk a little into the drift), or nil when x is off the surface.
    func restingHeight(on id: SurfaceID, at x: Float) -> Float? {
        guard let s = surfaces[id], s.present, let i = s.bin(at: x) else { return nil }
        return s.origin.y + s.snow[i] * 0.6
    }

    /// The highest visible surface a falling body crossed between `a` and `b`.
    func support(from a: SIMD2<Float>, to b: SIMD2<Float>) -> (id: SurfaceID, y: Float)? {
        guard b.y <= a.y else { return nil }
        var best: (id: SurfaceID, y: Float)?
        for (id, s) in surfaces where s.present {
            guard let i = s.bin(at: b.x), s.visible[i] else { continue }
            let top = s.origin.y + s.snow[i] * 0.6
            if a.y >= top, b.y <= top, top > best?.y ?? -.infinity { best = (id, top) }
        }
        return best
    }

    /// Removes a fraction of the snow in the bin under x and returns how much was taken.
    func take(from id: SurfaceID, at x: Float, fraction: Float) -> Float {
        guard let i = surfaces[id]?.bin(at: x), let h = surfaces[id]?.snow[i] else { return 0 }
        surfaces[id]?.snow[i] = h * (1 - fraction)
        return h * fraction
    }

    func write(into out: UnsafeMutablePointer<Instance>, capacity: Int) -> Int {
        var n = 0
        for s in surfaces.values where s.present {
            n = s.write(s.snow, kind: Instance.snowDrift, scale: 1, into: out, at: n, capacity: capacity)
            if s.collectsWater {
                n = s.write(s.water, kind: Instance.waterFilm, scale: 1.2, into: out, at: n, capacity: capacity)
            }
        }
        return n
    }
}
