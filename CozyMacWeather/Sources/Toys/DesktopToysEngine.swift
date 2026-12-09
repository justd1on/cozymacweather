import AppKit
import simd

enum ToyRequest { case tree, cableCar, snowplow }

/// Interactive toys for one display: snowballs & snowmen, the mini snowplow, Christmas trees, the notch cable car and
/// user-drawn snow clouds. Toys rest on the same surfaces snow settles on, so they ride along with windows and fall when
/// the support goes away.
@MainActor
final class DesktopToysEngine {
    static let maxSnowballs = 8, maxSnowmen = 3, maxTrees = 3, maxClouds = 6

    /// Dashboard buttons enqueue here; the display under the mouse pointer picks the request up.
    private static var requests: [(request: ToyRequest, time: CFTimeInterval)] = []
    static func request(_ request: ToyRequest) { requests.append((request, CACurrentMediaTime())) }

    /// Starts cloud drawing mode on every display: the pointer becomes a cloud and dragging draws one.
    static func beginDrawingCloud() { WeatherSettings.shared.isDrawingCloud = true }

    private struct Plow {
        var x: Float
        let direction: Float
        let surface: SurfaceID
        let from: Float, to: Float   // the stretch it drives along
        let margin: Float            // how far beyond the ends it appears / disappears
    }

    private struct CableCar {
        let target: SurfaceID
        let dx: Float
        var duration: Float = 4
        var progress: Float = 0
        var alpha: Float = 1
        var end: SIMD2<Float>
        var landed = false
    }

    private enum Grab {
        case toy(id: Int, offset: SIMD2<Float>)
        case rolling(id: Int)
        case cloud(id: Int, offset: SIMD2<Float>, start: SIMD2<Float>)
        case drawing(start: SIMD2<Float>)
    }

    private let particles: ParticleSystem
    private var bins: AccumulationBins { particles.bins }
    private let bounds: SIMD2<Float>
    private let anchor: SIMD2<Float>   // cable car start (under the notch); its y is the bottom of the menu bar
    private let isPrimary: Bool

    private(set) var toys: [Toy] = []
    /// Another theme came on: snowballs and snowmen were made of its snow, so they go with it.
    func meltSnow() {
        toys.removeAll { $0.kind == .snowball }
        grab = nil
    }
    private(set) var clouds: [Cloud] = []
    private var nextID = 1
    private var plow: Plow?
    private var plowCooldown: Float = 8
    private var cable: CableCar?
    private var cursor: SIMD2<Float> = .zero

    private var grab: Grab?
    /// A toy or the snow is being dragged right now (it keeps the mouse even over a character).
    var isBusy: Bool { grab != nil || isDrawing }
    #if DEBUG
    private var debugSnowman = false, debugDropMan = false
    private var debugDrop = false
    static let launch = CACurrentMediaTime()
    #endif
    private var dragVelocity: SIMD2<Float> = .zero
    private var lastDrag: (pos: SIMD2<Float>, time: TimeInterval)?

    /// Called with a cloud's id and frame when it is clicked (not dragged), to show its controls.
    var onCloudClicked: ((Int, CGRect) -> Void)?

    var isInteracting: Bool { grab != nil || isDrawing }
    private var isDrawing: Bool { WeatherSettings.shared.isDrawingCloud }
    private var grabbedToyID: Int? {
        switch grab {
        case .toy(let id, _), .rolling(let id): id
        default: nil
        }
    }

    init(particles: ParticleSystem, bounds: SIMD2<Float>, anchor: SIMD2<Float>, isPrimary: Bool) {
        self.particles = particles
        self.bounds = bounds
        self.anchor = anchor
        self.isPrimary = isPrimary
    }

    // MARK: Mouse

    /// The overlay only takes mouse events while this is true, so everything else stays click-through.
    func wantsMouse(at p: SIMD2<Float>) -> Bool {
        guard WeatherSettings.shared.isChristmas else { return false }
        return isDrawing || grab != nil || clouds.contains { $0.contains(p) } || toys.contains { $0.contains(p) }
            || rollableSurface(at: p) != nil
    }

    func mouseDown(at p: SIMD2<Float>, time: TimeInterval, clicks: Int = 1) {
        if clicks >= 3, !isDrawing { // a triple click takes a snowman, snowball, tree… or cloud away
            if let i = toys.lastIndex(where: { $0.contains(p) }) {
                let id = toys[i].id
                toys.remove(at: i)
                for j in toys.indices where toys[j].restsOn == id { toys[j].restsOn = nil } // whatever sat on it falls
                grab = nil
                Sound.play(.swoosh, volume: 0.4)
                return
            }
            if let cloud = clouds.last(where: { $0.contains(p) }) {
                removeCloud(cloud.id)
                grab = nil
                Sound.play(.swoosh, volume: 0.4)
                return
            }
        }
        lastDrag = (p, time)
        dragVelocity = .zero
        cursor = p
        if isDrawing {
            grab = .drawing(start: p)
        } else if let cloud = clouds.last(where: { $0.contains(p) }) {
            grab = .cloud(id: cloud.id, offset: cloud.center - p, start: p)
        } else if let i = toys.lastIndex(where: { $0.contains(p) }) {
            let id = toys[i].id
            toys[i].support = nil
            toys[i].restsOn = nil
            toys[i].vel = .zero
            toys[i].spin = 0
            if toys[i].kind != .snowball { toys[i].rot = 0 }
            for j in toys.indices where toys[j].restsOn == id { toys[j].restsOn = nil } // whatever sat on it falls
            grab = .toy(id: id, offset: toys[i].pos - p)
        } else if let (id, y) = rollableSurface(at: p), let surface = bins.surfaces[id] {
            // Pressing into a drift starts a new snowball that grows as it is rolled.
            let ball = Toy(id: newID(), kind: .snowball, radius: 5, pos: [p.x, y],
                           support: Support(id: id, dx: p.x - surface.origin.x))
            addSnowball(ball)
            grab = .rolling(id: ball.id)
        }
    }

    func mouseDragged(to p: SIMD2<Float>, time: TimeInterval) {
        if let last = lastDrag, time > last.time {
            dragVelocity = dragVelocity * 0.5 + (p - last.pos) / Float(time - last.time) * 0.5
        }
        lastDrag = (p, time)
        cursor = p
        switch grab {
        case .toy(let id, let offset):
            if let i = toys.firstIndex(where: { $0.id == id }) { toys[i].pos = p + offset }
        case .rolling(let id):
            if let i = toys.firstIndex(where: { $0.id == id }) { roll(&toys[i], to: p.x) }
        case .cloud(let id, let offset, _):
            if let i = clouds.firstIndex(where: { $0.id == id }) { clouds[i].center = clamped(p + offset, half: clouds[i].half) }
        case .drawing, nil:
            break
        }
    }

    func mouseUp(at p: SIMD2<Float>, time: TimeInterval) {
        defer { grab = nil; lastDrag = nil }
        switch grab {
        case .drawing(let start):
            addCloud(from: start, to: p)
            WeatherSettings.shared.isDrawingCloud = false
        case .cloud(let id, _, let start):
            if length(p - start) < 4, let cloud = clouds.first(where: { $0.id == id }) { onCloudClicked?(id, cloud.rect) }
        case .toy(let id, _):
            guard let i = toys.firstIndex(where: { $0.id == id }) else { return }
            // Fling with the recent drag velocity, unless the cursor had already come to rest.
            var v = (lastDrag.map { time - $0.time < 0.08 } ?? false) ? dragVelocity : .zero
            if toys[i].kind != .snowball { v *= 0.35 }
            if length(v) > 2500 { v = normalize(v) * 2500 }
            toys[i].vel = v
            if toys[i].kind == .tree { toys[i].spin = -v.x * 0.002 }
        case .rolling, nil:
            break
        }
    }

    /// Scrolling over a cloud changes how hard it snows.
    func scroll(at p: SIMD2<Float>, by amount: Float) {
        guard let i = clouds.lastIndex(where: { $0.contains(p) }) else { return }
        clouds[i].intensity = min(max(clouds[i].intensity + amount, 0.05), 1)
    }

    /// Any snowy surface (the Dock, the ground, a window or widget top, an island) under the pointer.
    private func rollableSurface(at p: SIMD2<Float>) -> (SurfaceID, Float)? {
        for (id, s) in bins.surfaces where s.present && !s.hangs {
            guard let i = s.bin(at: p.x), s.visible[i], s.snow[i] >= 4,
                  p.y >= s.base(i) - 2, p.y <= s.base(i) + s.snow[i] + 4 else { continue }
            return (id, s.base(i) + s.snow[i] * 0.6)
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

    func update(dt: Float, now: CFTimeInterval, cursor: SIMD2<Float>) {
        guard WeatherSettings.shared.isChristmas else { // toys belong to the Christmas theme (Unlimited)
            if !toys.isEmpty || !clouds.isEmpty || plow != nil || cable != nil || grab != nil {
                (toys, clouds, plow, cable, grab) = ([], [], nil, nil, nil)
            }
            Self.requests.removeAll()
            return
        }
        if grab == nil { self.cursor = cursor }
        handleRequests(now: now)
        #if DEBUG // dev aid: `--build-snowman <s>` drops three balls (big, middle, small) onto each other on the Dock
        if isPrimary, !debugSnowman, let i = CommandLine.arguments.firstIndex(of: "--build-snowman"), i + 1 < CommandLine.arguments.count,
           let at = Double(CommandLine.arguments[i + 1]), now - Self.launch > at, let dock = bins.surfaces[.dock] {
            debugSnowman = true
            let x = dock.origin.x + 300
            for (k, r) in [Float(16), 11, 7].enumerated() {
                toys.append(Toy(id: newID(), kind: .snowball, radius: r, pos: [x, dock.origin.y + 40 + Float(k) * 60]))
            }
        }
        // `--drop-snowball <s>`: a big snowball falls from near the top onto the Dock (it bursts into a heap).
        if isPrimary, !debugDrop, let i = CommandLine.arguments.firstIndex(of: "--drop-snowball"), i + 1 < CommandLine.arguments.count,
           let at = Double(CommandLine.arguments[i + 1]), now - Self.launch > at, let dock = bins.surfaces[.dock] {
            debugDrop = true
            toys.append(Toy(id: newID(), kind: .snowball, radius: 22, pos: [dock.origin.x + 200, bounds.y - 80], vel: [60, -200]))
        }
        // `--drop-snowman <s>`: a snowman falls from halfway up the screen onto the Dock (it breaks).
        if isPrimary, !debugDropMan, let i = CommandLine.arguments.firstIndex(of: "--drop-snowman"), i + 1 < CommandLine.arguments.count,
           let at = Double(CommandLine.arguments[i + 1]), now - Self.launch > at, let dock = bins.surfaces[.dock] {
            debugDropMan = true
            var man = Toy(id: newID(), kind: .snowman, radius: 16, pos: [dock.origin.x + 300, bounds.y * 0.5])
            man.middle = 11; man.head = 7
            toys.append(man)
        }
        #endif
        // Semi-fixed timestep: never more than 1/120 s of physics at once, so throws, landings and stacking come
        // out the same at 30, 60 or 120 frames a second.
        let steps = max(1, Int((dt / Physics.maxStep).rounded(.up)))
        for i in toys.indices {
            if case .toy(let id, _) = grab, id == toys[i].id { continue }
            for _ in 0..<steps { step(i, dt: dt / Float(steps)) }
        }
        toys.removeAll { shattered.contains($0.id) }
        shattered.removeAll()
        buildSnowmen()
        snowballHits()
        toys.removeAll { $0.pos.y < -200 || $0.pos.x < -300 || $0.pos.x > bounds.x + 300 }
        updateClouds(dt: dt)
        updatePlow(dt: dt)
        updateCable(dt: dt)
    }

    private func step(_ i: Int, dt: Float) {
        guard !shattered.contains(toys[i].id) else { return }
        var t = toys[i]
        defer { toys[i] = t }

        if var support = t.support {
            if t.kind == .snowball, abs(t.vel.x) > 1 { // still rolling after a fling
                t.vel.x *= 1 - min(dt * 1.8, 1)
                support.dx += t.vel.x * dt
                t.rot -= t.vel.x * dt / t.radius
                t.support = support
            }
            if bins.onHold(support.id) { return } // its surface dropped out for a moment: wait right there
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
        t.vel.y -= Physics.g * dt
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

        if t.pos.y < -2, let floor = bins.surfaces[.floor] { // fell past everything (behind the Dock): the nearest open ground
            if t.kind == .snowman, -t.vel.y > Self.snowmanBreakSpeed {
                shatter(t, at: SIMD2(t.pos.x, 0))
                shattered.insert(t.id)
                return
            }
            let b = floor.bin(at: t.pos.x) ?? 0
            let open = floor.visible.indices.filter { floor.visible[$0] }.min { abs($0 - b) < abs($1 - b) } ?? b
            t.pos = [floor.x(open), floor.base(open)]
            t.support = Support(id: .floor, dx: t.pos.x - floor.origin.x)
            t.vel = .zero; t.spin = 0
            if t.kind != .snowball { t.rot = 0 }
            return
        }
        if let hit = bins.support(from: old, to: t.pos), let surface = bins.surfaces[hit.id] {
            // A snowball that smacks into something hard bursts: lumps fly out and fall into a heap right there.
            if t.kind == .snowball && (-t.vel.y > Self.shatterSpeed || length(t.vel) > Self.shatterSpeed * 1.25)
                || t.kind == .snowman && -t.vel.y > Self.snowmanBreakSpeed { // a snowman breaks from any real fall
                shatter(t, at: SIMD2(t.pos.x, hit.y))
                shattered.insert(t.id)
                return
            }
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
            // Only the right way up: the biggest at the bottom, the smallest on top.
            guard let middle = toys.first(where: { $0.restsOn == bottom.id }),
                  let head = toys.first(where: { $0.restsOn == middle.id }),
                  middle.radius < bottom.radius * 0.97, head.radius < middle.radius * 0.97 else { continue }
            let ids: Set = [bottom.id, middle.id, head.id]
            toys.removeAll { ids.contains($0.id) }
            var man = Toy(id: newID(), kind: .snowman, radius: bottom.radius, pos: bottom.pos, support: bottom.support)
            man.middle = middle.radius
            man.head = head.radius
            toys.append(man)
            Sound.play(.sparkle, volume: 0.6)
            return
        }
    }

    /// A fast thrown snowball knocks a snowman apart.
    private func snowballHits() {
        for ball in toys where ball.kind == .snowball && ball.isFree && length(ball.vel) > 350 && ball.id != grabbedToyID {
            guard let man = toys.first(where: { $0.kind == .snowman && $0.contains(ball.center) }) else { continue }
            burst(man, count: 70, push: ball.vel * 0.3)
            burst(ball, count: 12, push: ball.vel * 0.2)
            toys.removeAll { $0.id == man.id || $0.id == ball.id }
            return
        }
    }

    /// How hard a snowball must hit to burst (pt/s): thrown, or dropped from about a third of the screen.
    static let shatterSpeed: Float = 760
    /// A snowman is more fragile: a drop of ~80 pt (off a window that went away, or let go of) breaks it.
    static let snowmanBreakSpeed: Float = 380
    private var shattered: Set<Int> = []

    /// The snowball breaks into lumps that carry its snow: they spray out low and fall round where it hit, so a
    /// little heap builds up there; fine powder puffs up over it.
    private func shatter(_ ball: Toy, at p: SIMD2<Float>) {
        // A snowman: all three of its balls (as one ball holding as much snow).
        let radii = ball.kind == .snowman ? [ball.radius, ball.middle, ball.head] : [ball.radius]
        let r = radii.reduce(0) { $0 + $1 * $1 }.squareRoot()
        let snow = Float.pi * r * r / (Surface.binWidth * 0.9) // what rolling it took up
        let lumps = max(Int(r * 0.9), 6)
        let forward = SIMD2(ball.vel.x * 0.25, 0)
        for k in 0..<lumps {
            let a = Float.random(in: 0.25...(.pi - 0.25)) // an upward fan
            let speed = Float.random(in: 0.25...1) * min(110 + r * 9, 380)
            let size = Float.random(in: 2.6...min(3 + r * 0.18, 6))
            bins.released.append(.debris(.snow, at: p + [.random(in: -0.5...0.5) * ball.radius, 2 + Float(k % 3)],
                                         velocity: forward + [cos(a) * speed, sin(a) * speed * 0.8],
                                         size: size, mass: snow / Float(lumps), ballistic: true))
        }
        for _ in 0..<Int(10 + r) { // powder, adds nothing
            particles.spray(.debris(.snow, at: p + [.random(in: -1...1) * ball.radius, .random(in: 0...r)],
                                    velocity: forward * 0.5 + [.random(in: -120...120), .random(in: 40...200)], size: .random(in: 1.2...2)))
        }
        Sound.play(.snowCrunch, volume: min(0.35 + r / 40, 0.8))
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
        if balls.count >= Self.maxSnowballs, let oldest = balls.first(where: { $0.id != grabbedToyID }) {
            burst(oldest, count: 10, push: .zero)
            toys.removeAll { $0.id == oldest.id }
        }
        toys.append(ball)
    }

    private func newID() -> Int {
        defer { nextID += 1 }
        return nextID
    }

    // MARK: Clouds

    private func addCloud(from a: SIMD2<Float>, to b: SIMD2<Float>) {
        var size = abs(b - a), center = (a + b) / 2
        if size.x < 40 { // a click instead of a drag: a medium cloud right there
            size = [240, 100]
            center = b
        }
        size.x = max(size.x, 90)
        size.y = min(max(size.y, 44), size.x / 1.6) // puffs need a wide-ish shape
        if clouds.count >= Self.maxClouds { clouds.removeFirst() }
        clouds.append(Cloud(id: newID(), center: clamped(center, half: size / 2), half: size / 2, intensity: 0.5))
    }

    /// Keeps a cloud on screen and below the menu bar.
    private func clamped(_ center: SIMD2<Float>, half: SIMD2<Float>) -> SIMD2<Float> {
        [min(max(center.x, half.x), bounds.x - half.x), min(max(center.y, half.y), anchor.y - half.y)]
    }

    func cloudIntensity(_ id: Int) -> Float? { clouds.first { $0.id == id }?.intensity }

    func setCloudIntensity(_ id: Int, _ intensity: Float) {
        if let i = clouds.firstIndex(where: { $0.id == id }) { clouds[i].intensity = min(max(intensity, 0.05), 1) }
    }

    func removeCloud(_ id: Int) { clouds.removeAll { $0.id == id } }

    /// Each cloud sheds flakes (or drops, in Rain mode) from its underside, proportional to its width and intensity.
    private func updateClouds(dt: Float) {
        let kind: WeatherMode = WeatherSettings.shared.effectiveMode == .rain ? .rain : .snow
        for i in clouds.indices {
            clouds[i].pending += clouds[i].intensity * clouds[i].half.x * 2 * (kind == .rain ? 0.6 : 0.35) * dt
            while clouds[i].pending >= 1 {
                clouds[i].pending -= 1
                let c = clouds[i]
                particles.emit(ParticleSystem.precipitation(kind, at: [c.center.x + .random(in: -0.8...0.8) * c.half.x,
                                                                       c.center.y - c.half.y * 0.55]))
            }
        }
    }

    // MARK: Snowplow

    private func meanSnow(_ id: SurfaceID) -> Float {
        guard let s = bins.surfaces[id], s.present else { return 0 }
        let open = s.snow.indices.filter { s.visible[$0] }
        return open.reduce(0) { $0 + s.snow[$1] } / Float(max(open.count, 1))
    }

    /// The plow drives along the top of the Dock when it's visible, otherwise along the bottom of the screen.
    private func startPlow(on id: SurfaceID) {
        guard plow == nil, let s = bins.surfaces[id], s.present else { return }
        let direction: Float = Bool.random() ? 1 : -1
        let (from, to, margin): (Float, Float, Float) =
            id == .floor ? (0, bounds.x, 60) : (s.origin.x, s.origin.x + s.width, 36)
        plow = Plow(x: direction > 0 ? from - margin : to + margin, direction: direction, surface: id,
                    from: from, to: to, margin: margin)
    }

    private func updatePlow(dt: Float) {
        guard var p = plow else { return } // only when asked for: the user places snowplows in Theme Studio
        guard let surface = bins.surfaces[p.surface], surface.present else {
            plow = nil
            return
        }

        p.x += p.direction * 110 * dt
        let blade = p.x + p.direction * 34
        for dx in stride(from: Float(-6), through: 6, by: Surface.binWidth) {
            let taken = bins.take(from: p.surface, at: blade + dx, fraction: 1)
            guard taken > 0.4 else { continue }
            let pieces = min(Int(taken / 3) + 1, 3)
            for _ in 0..<pieces {
                bins.released.append(.debris(.snow, at: [blade + p.direction * 4, surface.origin.y + .random(in: 0...max(taken, 2))],
                                             velocity: [p.direction * .random(in: 60...180), .random(in: 80...240)],
                                             size: .random(in: 1.4...2.6), mass: taken / Float(pieces)))
            }
        }
        if p.x < p.from - p.margin - 1 || p.x > p.to + p.margin + 1 {
            plow = nil
            plowCooldown = 25
        } else {
            plow = p
        }
    }

    // MARK: Requests: Christmas tree, cable car & snowplow

    private func handleRequests(now: CFTimeInterval) {
        guard let (request, time) = Self.requests.first else { return }
        let pointerHere = cursor.x >= 0 && cursor.x < bounds.x && cursor.y >= 0 && cursor.y < bounds.y
        guard pointerHere || (isPrimary && now - time > 0.3) else { return }
        Self.requests.removeFirst()

        switch request {
        case .snowplow:
            startPlow(on: bins.surfaces[.dock]?.present == true ? .dock : .floor)
        case .tree:
            guard let spot = placementSpot(height: 56), let surface = bins.surfaces[spot.id] else { return }
            let trees = toys.filter { $0.kind == .tree }
            if trees.count >= Self.maxTrees, let oldest = trees.first { toys.removeAll { $0.id == oldest.id } }
            toys.append(Toy(id: newID(), kind: .tree, pos: [surface.origin.x + spot.dx, surface.origin.y], support: spot))
        case .cableCar:
            guard let spot = placementSpot(height: ToySprites.cabinHeight + 30), let surface = bins.surfaces[spot.id] else { return }
            toys.removeAll { $0.kind == .cabin }
            let end = SIMD2(surface.origin.x + spot.dx, surface.origin.y)
            cable = CableCar(target: spot.id, dx: spot.dx, duration: max(3, length(end - anchor) / 110), end: end)
        }
    }

    /// A visible spot with room for a sprite of `height` below the menu bar: the frontmost window top that has it,
    /// else the top of the Dock, else the bottom of the screen. (A maximised window's top edge sits right under the
    /// menu bar, where anything placed would be hidden.)
    private func placementSpot(height: Float) -> Support? {
        let candidates = WindowTracker.shared.windows.map { SurfaceID.window($0.id) } + [.dock, .floor]
        for id in candidates {
            guard let s = bins.surfaces[id], s.present, s.origin.y + height + 8 <= anchor.y else { continue }
            let open = s.visible.indices.filter { s.visible[$0] }
            guard open.count >= 10 else { continue } // at least 40 pt of uncovered edge
            let i = open[open.count / 4 + Int.random(in: 0..<max(open.count / 2, 1))]
            return Support(id: id, dx: (Float(i) + 0.5) * Surface.binWidth)
        }
        return nil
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
        if let p = plow, let surface = bins.surfaces[p.surface] {
            // Fade in/out at the ends of the Dock instead of popping into existence.
            let inside = min(p.x - (p.from - p.margin), (p.to + p.margin) - p.x)
            let alpha = p.surface == .floor ? 1 : min(max(inside / 40, 0), 1)
            put(ToySprites.plow(x: p.x, ground: surface.origin.y, direction: p.direction, alpha: alpha))
        }
        for cloud in clouds { put(cloud.instance()) }
        if case .drawing(let start) = grab { // live preview while drawing
            let half = max(abs(cursor - start) / 2, [20, 12])
            put(Cloud(id: 0, center: (start + cursor) / 2, half: [half.x, min(half.y, half.x / 1.6)], intensity: 0.3)
                .instance(alpha: 0.55))
        }
        return n
    }
}
