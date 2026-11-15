import AppKit
import simd

enum ToyRequest { case tree, cableCar, snowplow }

/// Interactive toys for one display: snowballs & snowmen, the mini snowplow, Christmas trees and the notch cable car.
/// Toys rest on the same surfaces snow settles on, so they ride along with windows and fall when the support goes away.
@MainActor
final class DesktopToysEngine {
    static let maxSnowballs = 8, maxSnowmen = 3, maxTrees = 3

    /// Popover buttons enqueue here; the display showing the frontmost window picks the request up.
    private static var requests: [(request: ToyRequest, time: CFTimeInterval)] = []
    static func request(_ request: ToyRequest) { requests.append((request, CACurrentMediaTime())) }

    private struct Plow { var x: Float; let direction: Float }

    private struct CableCar {
        let target: SurfaceID
        let dx: Float
        var duration: Float = 4
        var progress: Float = 0
        var alpha: Float = 1
        var end: SIMD2<Float>
        var landed = false
    }

    private let bins: AccumulationBins
    private let bounds: SIMD2<Float>
    private let anchor: SIMD2<Float>   // cable car start: under the notch, or the top centre
    private let isPrimary: Bool

    private(set) var toys: [Toy] = []
    private var nextID = 1
    private var plow: Plow?
    private var plowCooldown: Float = 8
    private var cable: CableCar?

    private var grab: (id: Int, offset: SIMD2<Float>, rolling: Bool)?
    private var dragVelocity: SIMD2<Float> = .zero
    private var lastDrag: (pos: SIMD2<Float>, time: TimeInterval)?

    var isInteracting: Bool { grab != nil }

    init(bins: AccumulationBins, bounds: SIMD2<Float>, anchor: SIMD2<Float>, isPrimary: Bool) {
        self.bins = bins
        self.bounds = bounds
        self.anchor = anchor
        self.isPrimary = isPrimary
    }

    // MARK: Mouse

    /// The overlay only takes mouse events while this is true, so everything else stays click-through.
    func wantsMouse(at p: SIMD2<Float>) -> Bool {
        guard LicenseManager.shared.isPro else { return false }
        return grab != nil || toys.contains { $0.contains(p) } || rollableSurface(at: p) != nil
    }

    func mouseDown(at p: SIMD2<Float>, time: TimeInterval) {
        lastDrag = (p, time)
        dragVelocity = .zero
        if let i = toys.lastIndex(where: { $0.contains(p) }) {
            let id = toys[i].id
            toys[i].support = nil
            toys[i].restsOn = nil
            toys[i].vel = .zero
            toys[i].spin = 0
            if toys[i].kind != .snowball { toys[i].rot = 0 }
            for j in toys.indices where toys[j].restsOn == id { toys[j].restsOn = nil } // whatever sat on it falls
            grab = (id, toys[i].pos - p, false)
        } else if let (id, y) = rollableSurface(at: p), let surface = bins.surfaces[id] {
            // Pressing into the bottom drift starts a new snowball that grows as it is rolled.
            let ball = Toy(id: newID(), kind: .snowball, radius: 5, pos: [p.x, y],
                           support: Support(id: id, dx: p.x - surface.origin.x))
            addSnowball(ball)
            grab = (ball.id, .zero, true)
        }
    }

    func mouseDragged(to p: SIMD2<Float>, time: TimeInterval) {
        guard let g = grab, let i = toys.firstIndex(where: { $0.id == g.id }) else { return }
        if let last = lastDrag, time > last.time {
            dragVelocity = dragVelocity * 0.5 + (p - last.pos) / Float(time - last.time) * 0.5
        }
        lastDrag = (p, time)
        if g.rolling { roll(&toys[i], to: p.x) } else { toys[i].pos = p + g.offset }
    }

    func mouseUp(at p: SIMD2<Float>, time: TimeInterval) {
        defer { grab = nil; lastDrag = nil }
        guard let g = grab, !g.rolling, let i = toys.firstIndex(where: { $0.id == g.id }) else { return }
        // Fling with the recent drag velocity, unless the cursor had already come to rest.
        var v = (lastDrag.map { time - $0.time < 0.08 } ?? false) ? dragVelocity : .zero
        if toys[i].kind != .snowball { v *= 0.35 }
        if length(v) > 2500 { v = normalize(v) * 2500 }
        toys[i].vel = v
        if toys[i].kind == .tree { toys[i].spin = -v.x * 0.002 }
    }

    private func rollableSurface(at p: SIMD2<Float>) -> (SurfaceID, Float)? {
        for id in [SurfaceID.dock, .floor] {
            guard let s = bins.surfaces[id], s.present, let i = s.bin(at: p.x), s.visible[i], s.snow[i] >= 5,
                  p.y >= s.origin.y - 2, p.y <= s.origin.y + s.snow[i] + 3 else { continue }
            return (id, s.origin.y + s.snow[i] * 0.6)
        }
        return nil
    }

    /// Rolls a snowball along its surface, picking up half the snow of every bin it passes.
    private func roll(_ ball: inout Toy, to x: Float) {
        guard let support = ball.support, let surface = bins.surfaces[support.id] else { return }
        let from = surface.origin.x + support.dx
        let target = min(max(x, surface.origin.x), surface.origin.x + surface.width - 1)
        let direction: Float = target > from ? 1 : -1
        var cursor = from
        while abs(target - cursor) >= Surface.binWidth {
            cursor += Surface.binWidth * direction
            let taken = bins.take(from: support.id, at: cursor, fraction: 0.5)
            ball.radius = min((ball.radius * ball.radius + taken * Surface.binWidth * 0.9 / .pi).squareRoot(), 34)
        }
        ball.rot -= (target - from) / ball.radius
        ball.support?.dx = target - surface.origin.x
    }

    // MARK: Simulation

    func update(dt: Float, now: CFTimeInterval) {
        guard LicenseManager.shared.isPro else { // toys are a Pro feature
            if !toys.isEmpty || plow != nil || cable != nil || grab != nil {
                (toys, plow, cable, grab) = ([], nil, nil, nil)
            }
            Self.requests.removeAll()
            return
        }
        handleRequests(now: now)
        for i in toys.indices {
            if let g = grab, g.id == toys[i].id, !g.rolling { continue }
            step(i, dt: dt)
        }
        buildSnowmen()
        snowballHits()
        toys.removeAll { $0.pos.y < -200 || $0.pos.x < -300 || $0.pos.x > bounds.x + 300 }
        updatePlow(dt: dt)
        updateCable(dt: dt)
    }

    private func step(_ i: Int, dt: Float) {
        var t = toys[i]
        defer { toys[i] = t }

        if var support = t.support {
            if t.kind == .snowball, abs(t.vel.x) > 1 { // still rolling after a fling
                t.vel.x *= 1 - min(dt * 1.8, 1)
                support.dx += t.vel.x * dt
                t.rot -= t.vel.x * dt / t.radius
                t.support = support
            }
            guard let surface = bins.surfaces[support.id],
                  let y = bins.restingHeight(on: support.id, at: surface.origin.x + support.dx) else {
                // Window moved out from under it, closed or minimized: gravity takes over.
                t.support = nil
                if t.kind == .tree { t.spin = .random(in: -2.5...2.5) }
                return
            }
            t.pos = [surface.origin.x + support.dx, y]
            return
        }

        if let below = t.restsOn {
            if let base = toys.first(where: { $0.id == below }), !base.isFree {
                t.pos = [base.pos.x, base.stackHeight]
                return
            }
            t.restsOn = nil
        }

        let old = t.pos
        t.vel.y -= 900 * dt
        t.pos += t.vel * dt
        t.rot += t.spin * dt

        // Snowballs dropped onto a resting snowball of similar size stack up.
        if t.kind == .snowball, let base = toys.first(where: { b in
            b.kind == .snowball && b.id != t.id && !b.isFree && b.radius >= t.radius * 0.9
                && abs(b.pos.x - t.pos.x) < b.radius * 0.8 && old.y >= b.stackHeight - 6 && t.pos.y <= b.stackHeight
                && !toys.contains { $0.restsOn == b.id }
        }) {
            t.restsOn = base.id
            t.vel = .zero
            return
        }

        if let hit = bins.support(from: old, to: t.pos), let surface = bins.surfaces[hit.id] {
            t.pos.y = hit.y
            t.support = Support(id: hit.id, dx: t.pos.x - surface.origin.x)
            t.vel.y = 0
            t.spin = 0
            switch t.kind {
            case .snowball: break // keeps rolling with its horizontal speed
            case .tree where hit.id == .floor: t.vel.x = 0; t.rot = min(max(t.rot, -1.2), 1.2) // stuck in the drift
            default: t.vel.x = 0; t.rot = 0
            }
        }
    }

    /// Three snowballs stacked on a grounded one become a decorated snowman.
    private func buildSnowmen() {
        guard toys.filter({ $0.kind == .snowman }).count < Self.maxSnowmen else { return }
        for bottom in toys where bottom.kind == .snowball && bottom.support != nil {
            guard let middle = toys.first(where: { $0.restsOn == bottom.id }),
                  let head = toys.first(where: { $0.restsOn == middle.id }) else { continue }
            let ids: Set = [bottom.id, middle.id, head.id]
            toys.removeAll { ids.contains($0.id) }
            toys.append(Toy(id: newID(), kind: .snowman, radius: bottom.radius, pos: bottom.pos, support: bottom.support))
            return
        }
    }

    /// A fast thrown snowball knocks a snowman apart.
    private func snowballHits() {
        for ball in toys where ball.kind == .snowball && ball.isFree && length(ball.vel) > 350 && ball.id != grab?.id {
            guard let man = toys.first(where: { $0.kind == .snowman && $0.contains(ball.center) }) else { continue }
            burst(man, count: 70, push: ball.vel * 0.3)
            burst(ball, count: 12, push: ball.vel * 0.2)
            toys.removeAll { $0.id == man.id || $0.id == ball.id }
            return
        }
    }

    private func burst(_ toy: Toy, count: Int, push: SIMD2<Float>) {
        for _ in 0..<count {
            let offset = SIMD2<Float>(.random(in: -1...1), .random(in: -1...1)) * toy.half * 0.8
            bins.released.append(.debris(.snow, at: toy.center + offset,
                                         velocity: push + [.random(in: -160...160), .random(in: 0...260)],
                                         size: .random(in: 1.5...3.5)))
        }
    }

    private func addSnowball(_ ball: Toy) {
        let balls = toys.filter { $0.kind == .snowball }
        if balls.count >= Self.maxSnowballs, let oldest = balls.first(where: { $0.id != grab?.id }) {
            burst(oldest, count: 10, push: .zero)
            toys.removeAll { $0.id == oldest.id }
        }
        toys.append(ball)
    }

    private func newID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    // MARK: Snowplow

    /// Drives along the bottom edge whenever the floor drift gets deep, clearing it and spraying snow ahead.
    private func updatePlow(dt: Float) {
        guard let floor = bins.surfaces[.floor] else { return }
        guard var p = plow else {
            plowCooldown -= dt
            guard plowCooldown <= 0 else { return }
            let visible = floor.snow.indices.filter { floor.visible[$0] }
            let mean = visible.reduce(0) { $0 + floor.snow[$1] } / Float(max(visible.count, 1))
            if mean > 16 {
                startPlow()
            } else {
                plowCooldown = 1 // re-check once a second
            }
            return
        }

        p.x += p.direction * 110 * dt
        let blade = p.x + p.direction * 34
        for dx in stride(from: Float(-6), through: 6, by: Surface.binWidth) {
            let taken = bins.take(from: .floor, at: blade + dx, fraction: 1)
            guard taken > 0.4 else { continue }
            for _ in 0..<min(Int(taken / 3) + 1, 3) {
                bins.released.append(.debris(.snow, at: [blade + p.direction * 4, floor.origin.y + .random(in: 0...max(taken, 2))],
                                             velocity: [p.direction * .random(in: 60...180), .random(in: 80...240)],
                                             size: .random(in: 1.4...2.6)))
            }
        }
        if p.x < -80 || p.x > bounds.x + 80 {
            plow = nil
            plowCooldown = 25
        } else {
            plow = p
        }
    }

    private func startPlow() {
        guard plow == nil else { return }
        let direction: Float = Bool.random() ? 1 : -1
        plow = Plow(x: direction > 0 ? -60 : bounds.x + 60, direction: direction)
    }

    // MARK: Requests: Christmas tree, cable car & snowplow

    private func handleRequests(now: CFTimeInterval) {
        guard let (request, time) = Self.requests.first else { return }
        let windows = WindowTracker.shared.windows
        let target: SurfaceID
        if let front = windows.first, bins.surfaces[.window(front.id)]?.present == true {
            target = .window(front.id)
        } else if isPrimary, now - time > 0.3 {
            // Nobody owns the frontmost window: use this display's frontmost window, or the screen bottom.
            target = windows.lazy.map { SurfaceID.window($0.id) }.first { self.bins.surfaces[$0]?.present == true } ?? .floor
        } else {
            return
        }
        Self.requests.removeFirst()
        guard let surface = bins.surfaces[target] else { return }

        switch request {
        case .snowplow:
            startPlow()
        case .tree:
            let trees = toys.filter { $0.kind == .tree }
            if trees.count >= Self.maxTrees, let oldest = trees.first { toys.removeAll { $0.id == oldest.id } }
            let dx = surface.width * .random(in: 0.25...0.75)
            toys.append(Toy(id: newID(), kind: .tree, pos: [surface.origin.x + dx, surface.origin.y],
                            support: Support(id: target, dx: dx)))
        case .cableCar:
            toys.removeAll { $0.kind == .cabin }
            let dx = min(max(anchor.x - surface.origin.x, 24), max(surface.width - 24, 24))
            let end = SIMD2(surface.origin.x + dx, surface.origin.y)
            cable = CableCar(target: target, dx: dx, duration: max(3, length(end - anchor) / 110), end: end)
        }
    }

    private func updateCable(dt: Float) {
        guard var c = cable else { return }
        if c.landed {
            c.alpha -= dt / 1.5 // cable retracts once the cabin has landed
            cable = c.alpha > 0 ? c : nil
            return
        }
        if let surface = bins.surfaces[c.target], let y = bins.restingHeight(on: c.target, at: surface.origin.x + c.dx) {
            c.end = [surface.origin.x + c.dx, y] // follow the window if it moves mid-ride
            c.progress = min(c.progress + dt / c.duration, 1)
            if c.progress >= 1 {
                toys.append(Toy(id: newID(), kind: .cabin, pos: c.end, support: Support(id: c.target, dx: c.dx)))
                c.landed = true
            }
        } else {
            // Target window vanished mid-ride: the cabin drops off the cable.
            toys.append(Toy(id: newID(), kind: .cabin, pos: cabinPosition(c)))
            c.landed = true
        }
        cable = c
    }

    /// Quadratic sagging cable from the notch to just above the landing spot.
    private func cablePoint(_ c: CableCar, _ t: Float) -> SIMD2<Float> {
        let end = c.end + [0, ToySprites.pulleyHeight]
        let sag = length(end - anchor) * 0.12 + 15
        let mid = (anchor + end) / 2 - [0, sag]
        let u = 1 - t
        return anchor * u * u + mid * 2 * u * t + end * t * t
    }

    private func cabinPosition(_ c: CableCar) -> SIMD2<Float> {
        let eased = c.progress * c.progress * (3 - 2 * c.progress)
        return cablePoint(c, eased) - [0, ToySprites.pulleyHeight]
    }

    // MARK: Rendering

    func write(into out: UnsafeMutablePointer<Instance>, at start: Int, capacity: Int) -> Int {
        var n = start
        func put(_ instance: Instance) {
            guard n < capacity else { return }
            out[n] = instance
            n += 1
        }
        if let c = cable {
            let segments = 24
            for k in 0..<segments {
                put(ToySprites.cable(from: cablePoint(c, Float(k) / Float(segments)),
                                     to: cablePoint(c, Float(k + 1) / Float(segments)), alpha: c.alpha))
            }
            if !c.landed { put(Toy(id: 0, kind: .cabin, pos: cabinPosition(c)).instance) }
        }
        for toy in toys { put(toy.instance) }
        if let p = plow, let floor = bins.surfaces[.floor] {
            put(ToySprites.plow(x: p.x, ground: floor.origin.y, direction: p.direction))
        }
        return n
    }
}
