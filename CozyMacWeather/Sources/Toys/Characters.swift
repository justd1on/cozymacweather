import AppKit
import simd

/// One sprite the overlay shows this frame. Sizes come from the sprite's pixels × `scale`, so frames cut from
/// the same sheet keep their relative proportions (a man lying in the snow is wider and lower than standing).
struct ActorSprite {
    let id: Int
    var sprite: String
    var bottom: SIMD2<Float>  // bottom-centre, display-local points
    var scale: Float          // points per sprite pixel
    var flip = false          // the art faces right; flipped faces left
    var alpha: Float = 1
    var rotation: Float = 0
    var host: UUID?           // belongs to this world object (Santa's sleigh on a roof): hidden with it behind windows
    var sky = false           // far off in the wallpaper's sky: behind every window and everything in the world

    @MainActor var size: SIMD2<Float> {
        guard let image = SpriteLibrary.image(sprite) else { return .zero }
        return SIMD2(Float(image.size.width), Float(image.size.height)) * scale
    }

    @MainActor func contains(_ p: SIMD2<Float>) -> Bool {
        let s = size, d = p - (bottom + [0, s.y / 2])
        return abs(d.x) < s.x / 2 + 4 && abs(d.y) < s.y / 2 + 4
    }
}

/// Where the unlocked Santa lives, so he is back on the same spot after a relaunch.
struct SantaSpot: Codable, Equatable {
    var surface: String  // "dock", "floor", "window|<app>", "widget|<name>" or "island|<id>"
    var fraction: Float  // position along that edge, 0…1
    var screen: String
}

/// A jointed cut-out character to pose this frame (see Puppet.swift).
struct PuppetFrame {
    let id: Int
    let style: PuppetStyle
    var origin: SIMD2<Float>  // feet, display-local points
    var facing: Float         // 1 = right, -1 = left (in between while turning round)
    var pose: PuppetPose
    var alpha: Float = 1
    var scale: Float = 1      // on top of CharacterEngine.puppetScale (stepping into a doorway)
    var inside: UUID?         // waving from this house's window
    var doorway: UUID?        // going through this house's door: clipped by the door frame
    var surface: SurfaceID?   // what it stands on: it's hidden by the same windows (nil: in the air, above all)
}

extension Notification.Name {
    static let santaUnlocked = Notification.Name("CozyMacWeather.santaUnlocked")
}

/// The Christmas theme's cast on one display: two snow shovellers, Santa's visit (the easter egg) and, once he
/// has been knocked into the snow, Santa himself as a character who stays wherever the user puts him.
@MainActor
final class CharacterEngine {
    /// Debug aids: start a visit right away / knock the visiting Santa over as a click would.
    static var summonRequested = false
    static var knockRequested = false
    /// Debug aids: knock a shoveller off its feet / lift one by the jacket and let go.
    static var knockPersonRequested = false, liftPersonRequested = false, pullSantaRequested = false
    /// Debug aids: drop a person into the first cannon / a reindeer into the last one.
    static var cannonTestRequested = false, reindeerTestRequested = false
    /// How often a shoveller pops into a house on its surface instead of shovelling (`--visit-houses` = always, for testing).
    #if DEBUG
    static let visitChance: Float = CommandLine.arguments.contains("--visit-houses") ? 1 : 0.3
    #else
    static let visitChance: Float = 0.3
    #endif
    /// The jointed people are drawn at this size: their door fits them (the design's figure is ~61 pt).
    static let puppetScale: Float = 0.75

    private enum Kind {
        case man, woman, santa, reindeer
        /// The jointed shovellers (Santa and the reindeer are drawn from the design's pictures).
        var isPerson: Bool { self == .man || self == .woman }
    }

    private struct Walker {
        enum State: Equatable {
            case walking, working(Float), resting(Float), angry(Float), waving(Float), settingSack(Float)
            case chatting(Float)      // met someone: a chat (time so far), then back the way it came
            case falling, dazed(Float), carried, gettingUp(Float), landing(Float)
            case entering(Float), inside(Float), exiting(Float) // into a house (time so far), waving (time left), out (so far)
        }
        let id: Int
        let kind: Kind
        var pos: SIMD2<Float> = .zero
        var vel: SIMD2<Float> = .zero
        var dir: Float = 1
        var support: Support?
        var state: State = .walking
        var timer: Float = .random(in: 2...4)  // until the next shovelful / wave
        var home: Float?                       // wanders around this x on its surface
        var visitor = false                    // Santa on his visit: knock him into the snow to unlock him
        var carrying = false                   // Santa with his sack on his back
        var knocked = false
        var fallTop: Float = 0
        var clock: Float = .random(in: 0...10)
        var lastClick: TimeInterval = 0
        var phase: Float = 0      // walk cycle
        var house: UUID?          // the house this character is heading into (or is in)
        var person: UUID?         // placed in Theme Studio (not one of the theme's own two shovellers)
        var size: Float = 1       // made bigger or smaller in Theme Studio
        var load: Float = 0       // snow on the shovel
        var facing: Float = 1     // as drawn: follows `dir` through a quick card-flip turn
        var blink: Float = 0, nextBlink: Float = .random(in: 1...4)
        var nextBreath: Float = .random(in: 0.5...3)
        var idleKind = 0          // 0 leaning on the shovel, 1 looking around, 2 warming the hands
        var pushing = false       // walking behind the shovel through snow (else carrying it on the shoulder)
        var lastPose: PuppetPose? // as last drawn
        var blendFrom: PuppetPose?
        var blendAge: Float = 9
        var poseKey = -1
        var groundOnly = false    // knocked off: falls past the windows (in front of them) to the Dock or the bottom
        var airborne = false      // falling or carried: the design's drawing flies and turns as one body
        var tilt: Float = 0, spin: Float = 0
        var pin: SIMD2<Float>?    // the mouse holding it by the jacket
        var dropped: DroppedShovel?
        var drawOffset: SIMD2<Float> = .zero // eases away a jump between the physics body and the walking figure
        // Secondary motion: the pompom and the scarf tail swing on springs, pushed by the body's acceleration.
        var pom: Float = 0, pomV: Float = 0, scarf: Float = 0, scarfV: Float = 0
        var lastPos: SIMD2<Float>?, lastVel: SIMD2<Float> = .zero, lastFacing: Float = 1
        // Clearing snow: the stretch of its surface it keeps clear (offsets along it), where it's heading to dig,
        // and which way it throws the snow (off the cleared stretch).
        var zone: ClosedRange<Float>?
        var workTarget: Float?
        var throwDir: Float = 1
        var footStep = 0
        var cameFrom: Float = 1   // chatting: the way back (opposite to how it was walking when they met)
        var chatCooldown: Float = 0
        var seeking: Int?         // walking over to someone for a chat (their id)
        var partner: Int?         // Valentine's: walking beside them, hand in hand (the woman follows the man)
        var inLove: Float = 0     // Valentine's: seconds of being in love left (hearts float up)
        var nextHeart: Float = 0
        // The Christmas Cannon: in one (which, how long so far), and the one that just fired it (it can't swallow
        // them again on the way out).
        var cannon: (id: UUID, t: Float)?
        var shotFrom: UUID?
        var shotAge: Float = 9
        var animal: UUID?         // a reindeer picked up off its spot in the scene (Theme Studio's object)
        var hover = false         // a reindeer as it was put: just stands (or flies) there until it's moved
    }

    private struct Effect {
        let id: Int
        let sprite: String
        var bottom: SIMD2<Float>
        var scale: Float
        var age: Float = 0
        let life: Float
        let grow: Float
        var velocity: SIMD2<Float> = .zero
    }

    /// A house in the world, as Santa and the characters see it (display-local points, from Blender's anchors).
    struct HouseSpot {
        let id: UUID
        let chimney: SIMD2<Float>
        let ridgeLeft: SIMD2<Float>, ridgeRight: SIMD2<Float>
        let door: SIMD2<Float>
        let height: Float
        let surface: SurfaceID?   // what the house stands on, when characters can walk there too

        func ridge(_ u: Float) -> SIMD2<Float> { ridgeLeft + (ridgeRight - ridgeLeft) * u }
        var chimneyU: Float { (chimney.x - ridgeLeft.x) / max(ridgeRight.x - ridgeLeft.x, 1) }
        var k: Float { height / 150 } // sprite scale relative to a 150 pt house
    }

    /// Houses on this display, refreshed by the overlay from the world every frame.
    var houses: [HouseSpot] = []

    /// A character placed in Theme Studio (x is display-local, on `surface`).
    struct PersonSpot {
        let id: UUID
        let style: PuppetStyle
        var santa = false
        let surface: SurfaceID?   // nil: put in mid-air, it falls to whatever is below
        let x: Float
        var y: Float = 0
        var size: Float = 1       // its height in Theme Studio against the usual one
    }
    var people: [PersonSpot] = []

    /// Snowplows placed in Theme Studio: each drives up and down its surface, clearing the snow.
    struct PlowSpot {
        let id: UUID
        let surface: SurfaceID
        let x: Float      // display-local, where it was put
        let height: Float
    }
    var plows: [PlowSpot] = []
    /// Party things that react to a click (display-local frames).
    struct PropSpot { let id: UUID; let kind: String; let frame: CGRect }
    var props: [PropSpot] = []
    #if DEBUG
    private var firedProps = false
    #endif
    var onProp: ((PropSpot, SIMD2<Float>) -> Void)?
    private func prop(at p: SIMD2<Float>) -> PropSpot? {
        props.last { $0.frame.insetBy(dx: -3, dy: -3).contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) }
    }
    private var plowState: [UUID: (dx: Float, dir: Float, surface: SurfaceID)] = [:]
    private var plowSpill: [UUID: Float] = [:]

    private func updatePlows(dt: Float) {
        let live = WorldEditor.shared.isEditing ? [] : plows
        plowState = plowState.filter { id, _ in live.contains { $0.id == id } }
        for spot in live {
            guard let s = bins.surfaces[spot.surface], s.present, s.width > 60 else { continue }
            var st = plowState[spot.id] ?? (spot.x - s.origin.x, Bool.random() ? 1 : -1, spot.surface)
            if st.surface != spot.surface { st = (spot.x - s.origin.x, st.dir, spot.surface) } // moved in Theme Studio
            let half = spot.height / 40 * 36 // to the blade
            st.dx += st.dir * 34 * dt
            let ahead = st.dx + st.dir * half
            // Out in the open it turns round at the end of the surface or a window in front. Hidden itself (a window
            // moved over it), it drives on out instead — turning at hidden snow both ways it would shake on the spot.
            let inOpen = s.bin(at: s.origin.x + st.dx).map { s.visible[$0] } ?? true
            if ahead < 6 || ahead > s.width - 6 { st.dir = -st.dir }
            else if inOpen, let b = s.bin(at: s.origin.x + ahead), !s.visible[b] { st.dir = -st.dir }
            // The blade scrapes the surface clean and shoves what it scraped up into a berm just ahead of it. The
            // berm is pushed along (the blade keeps reaching it) and grows; once it's as high as snow can stand,
            // the excess spills over its top and tumbles forward and to the sides.
            let k = spot.height / 40, dir = st.dir
            let front = s.origin.x + st.dx + dir * 34 * k // the blade's leading face
            var load: Float = 0
            for off in Swift.stride(from: Float(0), through: 8 * k, by: Surface.binWidth) {
                load += bins.take(from: spot.surface, at: front - dir * off, fraction: 1)
            }
            var spill: Float = 0
            if load > 0 {
                for (ahead, share) in [(Float(3), Float(0.5)), (7, 0.3), (11, 0.2)] {
                    spill += bins.add(to: spot.surface, at: front + dir * ahead * k, amount: load * share)
                }
            }
            plowSpill[spot.id, default: 0] += spill
            while plowSpill[spot.id, default: 0] > 0.6 {
                plowSpill[spot.id, default: 0] -= 0.6
                let ahead = front + dir * 12 * k
                if ahead < s.origin.x || ahead > s.origin.x + s.width { // at the end: it's shoved over the side in lumps
                    bins.dropOff(on: spot.surface, 0.6, side: dir > 0 ? 1 : 0, carry: [dir * 34, 0])
                } else { // over the top of the berm, rolling down its front
                    let top = bins.restingHeight(on: spot.surface, at: front + dir * 6 * k) ?? s.base(at: front)
                    bins.released.append(.debris(.snow, at: [front + dir * .random(in: 6...10) * k, top + .random(in: 1...3)],
                                                 velocity: [dir * .random(in: 30...70), .random(in: 10...50)],
                                                 size: .random(in: 1.4...2.8), mass: 0.6))
                }
            }
            // The heavier the berm, the slower it goes.
            let berm = (0..<4).compactMap { bins.restingHeight(on: spot.surface, at: front + dir * Float($0 * 4)) }.max() ?? s.base(at: front)
            st.dx -= dir * 34 * dt * min(max((berm - s.base(at: front)) / max(s.maxHeight, 1), 0), 0.5)
            plowState[spot.id] = st
        }
    }

    private func plowSprites() -> [ActorSprite] {
        plows.compactMap { spot in
            guard let st = plowState[spot.id], let s = bins.surfaces[st.surface] else { return nil }
            let x = s.origin.x + st.dx
            let bob = abs(sin(clock * 14 + Float(abs(spot.id.hashValue % 10)))) * 0.6
            // Its wheels run on the scraped surface (what's under the plow is cleared), the beacon blinks. It's set
            // 1.5 of its 40 units into the ground: only a hairline of a round wheel's bottom shows at this size, so
            // otherwise the wheels look lifted off it; the blade's flat bottom is drawn that much higher, on the ground.
            let sink = 1.5 * spot.height / 40
            return ActorSprite(id: 700_000 + abs(spot.id.hashValue % 99_000), sprite: "xmas/snowplow_\(Int(clock * 3) % 2)",
                               bottom: [x, s.base(at: x) + bob - sink], scale: spot.height / 360, flip: st.dir < 0, host: spot.id)
        }
    }

    /// Santa only ever visits houses: lands on the roof, dives down the chimney, pops back out and flies off.
    private struct Visit {
        enum Phase: Equatable { case flyby(Float), arriving(Float), onRoof, departing(Float, empty: Bool) }
        enum Step: Equatable { case toChimney, crouch(Float), jump(Float), dive(Float), stuck(Float), inside(Float), popOut(Float), toSleigh, board(Float) }
        var phase: Phase = .flyby(0)
        var step: Step = .toChimney
        let house: UUID
        var santaU: Float = 0.3     // Santa's place along the ridge, 0…1
        var knockedOff = false      // the sleigh leaves without him
        var pullStart: SIMD2<Float>? // stuck in the chimney: where the user grabbed his legs
        var pull: Float = 0          // how far he's been pulled up so far
        static let sleighU: Float = 0.18
    }

    private let particles: ParticleSystem
    private var bins: AccumulationBins { particles.bins }
    private let bounds: SIMD2<Float>
    private let isPrimary: Bool
    private let screenName: String

    private var walkers: [Walker] = []
    private var effects: [Effect] = []
    private var glass: [Effect] = []
    private var visit: Visit?
    private var untilVisit: Float = 45
    private var nextID = 10_000
    private var started: CFTimeInterval = 0
    private var clock: Float = 0

    private var grab: (id: Int, offset: SIMD2<Float>, start: SIMD2<Float>, moved: Bool)?
    private var liftTest: (index: Int, time: Float, start: SIMD2<Float>)?
    private var deepSnowDone = false
    private var dragVelocity: SIMD2<Float> = .zero
    private var lastDrag: (pos: SIMD2<Float>, time: TimeInterval)?

    /// This frame's figures (shown above app windows) and the snow splats on the screen glass.
    private(set) var sprites: [ActorSprite] = []
    private(set) var puppets: [PuppetFrame] = []
    private(set) var glassSprites: [ActorSprite] = []

    init(particles: ParticleSystem, bounds: SIMD2<Float>, isPrimary: Bool, screenName: String) {
        self.particles = particles
        self.bounds = bounds
        self.isPrimary = isPrimary
        self.screenName = screenName
        knownScreens = Set(NSScreen.screens.map(\.localizedName)) // the engine is rebuilt when displays change
    }

    private let knownScreens: Set<String>

    // MARK: Frame

    func update(dt: Float, now: CFTimeInterval, cursor: SIMD2<Float>) {
        guard WeatherSettings.shared.hasWorld else {
            if !walkers.isEmpty || visit != nil || !effects.isEmpty || !glass.isEmpty {
                (walkers, effects, glass, visit, grab) = ([], [], [], nil, nil)
                (sprites, glassSprites) = ([], [])
            }
            return
        }
        if started == 0 { started = now }
        #if DEBUG // dev aid: `--fire-props-at <seconds>` clicks every party thing once, that long after launch
        if !firedProps, let i = CommandLine.arguments.firstIndex(of: "--fire-props-at"), i + 1 < CommandLine.arguments.count,
           let at = Double(CommandLine.arguments[i + 1]), now - started > at, !props.isEmpty {
            firedProps = true
            for spot in props where !spot.kind.hasPrefix("newyear/balloon") { onProp?(spot, SIMD2(Float(spot.frame.midX), Float(spot.frame.midY))) }
        }
        #endif
        clock += dt
        syncCast(now: now, dt: dt)
        if Self.pullSantaRequested, let v = visit, case .stuck = v.step, let h = houses.first(where: { $0.id == v.house }) {
            Self.pullSantaRequested = false // as if grabbed by the legs, pulled up and let go
            let p = h.chimney + [0, 10]
            popOutOfChimney(h, at: p, time: 0)
            mouseUp(at: p + [20, 60], time: 0.01)
        }
        if Self.knockRequested, var v = visit, let h = houses.first(where: { $0.id == v.house }), let santa = roofSanta(v, h) {
            Self.knockRequested = false
            knockSantaOffRoof(&v, h, from: santa.bottom + [-10, 0])
            visit = v
        }
        #if DEBUG
        if Self.knockPersonRequested, let i = walkers.firstIndex(where: { w in
            if case .window? = w.support?.id { return w.kind.isPerson } else { return false } // one on a window first
        }) ?? walkers.firstIndex(where: { $0.kind.isPerson && $0.state != .falling }) {
            Self.knockPersonRequested = false
            walkers[i].knocked = true
            startFalling(&walkers[i], push: [walkers[i].dir * -90, 220])
        }
        if Self.cannonTestRequested, let spot = cannons.first,
           let i = walkers.firstIndex(where: { $0.kind.isPerson && $0.cannon == nil && $0.house == nil }) {
            Self.cannonTestRequested = false
            walkers[i].state = .falling; walkers[i].support = nil; walkers[i].vel = [0, -60]
            walkers[i].pos = spot.mouth + [0, 30] - (centre(of: walkers[i]) - walkers[i].pos)
        }
        if Self.reindeerTestRequested, let spot = cannons.last, let a = animals.first(where: { !Cannon.freed.contains($0.id) }) {
            Self.reindeerTestRequested = false
            _ = free(a)
            let i = walkers.count - 1
            walkers[i].hover = false; walkers[i].state = .falling; walkers[i].vel = [0, -60]
            walkers[i].pos = spot.mouth + [0, 40] - (centre(of: walkers[i]) - walkers[i].pos)
        }
        if Self.liftPersonRequested, let i = walkers.firstIndex(where: { $0.kind.isPerson }) {
            Self.liftPersonRequested = false
            walkers[i].state = .carried
            walkers[i].support = nil
            walkers[i].pin = walkers[i].pos + [0, 120]
            liftTest = (i, 0, walkers[i].pos + [0, 120])
        }
        if var t = liftTest, t.index < walkers.count { // swing it about for 1.6 s, then fling it
            t.time += dt
            walkers[t.index].pin = t.start + [sin(t.time * 5) * 60, cos(t.time * 3) * 20]
            if t.time > 1.6 { walkers[t.index].pin = nil; walkers[t.index].state = .falling; walkers[t.index].fallTop = walkers[t.index].pos.y; liftTest = nil }
            else { liftTest = t }
        }
        #endif
        #if DEBUG
        if CommandLine.arguments.contains("--deep-snow"), !deepSnowDone, WindowTracker.shared.generation > 0, bins.surfaces.count > 1 {
            bins.fill(0.45); deepSnowDone = true
        }
        #endif
        // Semi-fixed timestep for the ones flying through the air: at most 1/120 s of physics at a time, so falls
        // and landings come out the same at any frame rate. (Walking needs no more than a step a frame.)
        let steps = max(1, Int((dt / Physics.maxStep).rounded(.up)))
        for i in walkers.indices {
            if walkers[i].state != .falling { step(i, dt: dt); continue }
            for _ in 0..<steps { step(i, dt: dt / Float(steps)) }
        }
        meetings(dt: dt)
        #if DEBUG
        if CommandLine.arguments.contains("--surface-report") { report(dt: dt) }
        #endif
        updateVisit(dt: dt)
        updateEffects(dt: dt)
        updatePlows(dt: dt)
        buildSprites()
    }

    /// Spawns or removes the shovellers and the pet Santa to match the settings.
    private func syncCast(now: CFTimeInterval, dt: Float) {
        let settings = WeatherSettings.shared
        // Nobody is on the desktop unless the user put them there in Theme Studio.
        walkers.removeAll { $0.kind.isPerson && $0.person == nil && $0.state != .carried && $0.cannon == nil }

        // Reindeer picked up off their spots: back in place in Theme Studio, gone with their object. Cannons are
        // emptied while editing.
        if WorldEditor.shared.isEditing {
            if !Cannon.freed.isEmpty || !Cannon.loadedAt.isEmpty {
                walkers.removeAll { $0.animal != nil || $0.cannon != nil }
                Cannon.freed.removeAll(); Cannon.loadedAt.removeAll(); flights.removeAll()
            }
        } else {
            let here = Set(animals.map(\.id))
            walkers.removeAll { w in w.animal.map { !here.contains($0) && grab?.id != w.id } ?? false }
        }
        // Placed people: Theme Studio shows them as pictures while editing; otherwise they live on their surface.
        let placed = WorldEditor.shared.isEditing ? [] : people
        #if DEBUG // dev aid: `--log-people` — the placed people and why each is or isn't out
        if CommandLine.arguments.contains("--log-people"), Int(now * 2) != Int((now - Double(dt)) * 2) {
            let info = placed.map { spot -> String in
                let s = spot.surface.flatMap { bins.surfaces[$0] }
                return "\(spot.style) on \(spot.surface.map { "\($0)" } ?? "air") x=\(Int(spot.x)) bins=\(s == nil ? "none" : s!.present ? "present" : "gone") out=\(walkers.contains { $0.person == spot.id })"
            }
            FileHandle.standardError.write("people \(people.count) editing=\(WorldEditor.shared.isEditing): \(info.joined(separator: "; "))\n".data(using: .utf8)!)
        }
        #endif
        let ids = Set(placed.map(\.id))
        walkers.removeAll { w in w.person.map { !ids.contains($0) && grab?.id != w.id } ?? false }
        for i in walkers.indices { // resized in Theme Studio while out
            if let id = walkers[i].person, let spot = placed.first(where: { $0.id == id }) { walkers[i].size = spot.size }
        }
        for spot in placed where !walkers.contains(where: { $0.person == spot.id }) {
            guard let surface = spot.surface else { // in mid-air: falls from there
                guard WindowTracker.shared.generation > 0, bins.surfaces[.floor] != nil else { continue }
                var w = Walker(id: newID(), kind: spot.santa ? .santa : spot.style == .man ? .man : .woman)
                w.pos = [spot.x, spot.y]
                w.state = .falling
                w.fallTop = spot.y
                w.person = spot.id
                w.size = spot.size
                walkers.append(w)
                continue
            }
            guard let s = bins.surfaces[surface], s.present else { continue } // e.g. an island's first frame
            spawn(spot.santa ? .santa : spot.style == .man ? .man : .woman, on: surface, dx: spot.x - s.origin.x)
            walkers[walkers.count - 1].person = spot.id
            walkers[walkers.count - 1].size = spot.size
            walkers[walkers.count - 1].home = spot.x - s.origin.x
        }

        // The unlocked Santa is never put out on his own: he's in Theme Studio's People, placed like anyone else.
        // (The one just knocked into the snow stays for the rest of this run.)

        if isPrimary, settings.isChristmas, !settings.santaUnlocked, visit == nil, !houses.isEmpty { // (Santa only comes at Christmas)
            if !CozyTV.quiet { untilVisit -= dt }
            if (untilVisit <= 0 && !CozyTV.quiet) || Self.summonRequested { startVisit() }
        }
    }

    private func spawn(_ kind: Kind, on id: SurfaceID, at fraction: Float) {
        guard let s = bins.surfaces[id] else { return }
        spawn(kind, on: id, dx: s.width * fraction)
    }

    private func spawn(_ kind: Kind, on id: SurfaceID, dx: Float) {
        guard let s = bins.surfaces[id] else { return }
        var w = Walker(id: newID(), kind: kind)
        w.support = Support(id: id, dx: min(max(dx, 20), s.width - 20))
        w.pos = [s.origin.x + w.support!.dx, s.base(at: s.origin.x + w.support!.dx)]
        w.dir = Bool.random() ? 1 : -1
        w.facing = w.dir
        walkers.append(w)
    }

    private func newID() -> Int { nextID += 1; return nextID }

    // MARK: Walking, working, falling

    private func step(_ i: Int, dt: Float) {
        var w = walkers[i]
        defer { walkers[i] = w }
        w.clock += dt
        // The Christmas Cannon: waiting in one to be fired; or flying, and caught by one's mouth on the way.
        if w.cannon != nil { stepLoaded(&w, dt: dt); return }
        if w.state == .falling {
            w.shotAge += dt
            if let spot = catcher(for: w) { load(&w, spot); return }
        }
        if w.kind == .reindeer { stepAnimal(&w, dt: dt); return }
        // Turning round: the figure flips through its profile in a quarter of a second, standing still meanwhile.
        if w.facing != w.dir {
            w.facing = w.dir > w.facing ? min(w.facing + dt / 0.12, w.dir) : max(w.facing - dt / 0.12, w.dir)
        }
        let turning = w.facing != w.dir
        w.blink = max(0, w.blink - dt)
        w.nextBlink -= dt
        if w.nextBlink <= 0 { w.blink = 0.13; w.nextBlink = .random(in: 1.8...5.5) }
        defer { // what the figure is doing changed: ease into the new pose from the last one drawn
            let key = poseKey(w)
            if key != w.poseKey { w.poseKey = key; w.blendFrom = w.lastPose; w.blendAge = 0 } else { w.blendAge += dt }
        }

        if w.kind != .santa {
            swing(&w, dt: dt)
            w.drawOffset *= exp(-dt * 7)
            if var d = w.dropped { // the lost shovel lies there until its owner is back on its feet
                d.step(dt: dt, ground: ground)
                if w.state == .walking || w.state == .working(0) { d.fade -= dt / 0.35 }
                w.dropped = d.fade > 0 ? d : nil
            }
            if w.state == .carried || w.state == .falling {
                stepBody(&w, dt: dt)
                return
            }
        }
        if w.state == .carried { return }
        if w.state == .falling {
            let old = w.pos
            w.vel.y -= Physics.g * dt
            w.pos += w.vel * dt
            w.tilt += w.spin * dt
            w.pos.x = min(max(w.pos.x, 12), bounds.x - 12)
            if let hit = bins.support(from: old, to: w.pos, groundOnly: w.groundOnly), let s = bins.surfaces[hit.id] {
                w.pos.y = hit.y
                w.support = Support(id: hit.id, dx: w.pos.x - s.origin.x)
                w.vel = .zero
                w.groundOnly = false
                w.tilt = 0; w.spin = 0
                landed(&w, drop: w.fallTop - hit.y)
            } else if w.pos.y < -30, let s = bins.surfaces[.floor] { // nothing caught it
                w.support = Support(id: .floor, dx: min(max(w.pos.x, 20), s.width - 20))
                landed(&w, drop: w.fallTop)
            }
            return
        }

        if let sup = w.support, bins.onHold(sup.id) { return } // its surface dropped out for a moment: wait there
        guard var support = w.support, let s = bins.surfaces[support.id], s.present,
              bins.restingHeight(on: support.id, at: s.origin.x + support.dx) != nil else {
            startFalling(&w, push: .zero) // its window closed or moved away
            return
        }

        switch w.state {
        case .walking:
            if w.kind != .santa { w.pushing = false } // walks to the snow, then digs with the design's shovelling
            // Wading through deep snow is slow going (up to half speed in knee-deep snow).
            let depth = s.bin(at: s.origin.x + support.dx).map { s.snow[$0] } ?? 0
            let wading = 1 - min(depth / 30, 0.5)
            let speed: Float = (w.kind == .santa ? (w.carrying ? 26 : 32) : (w.pushing ? 18 : 20)) * wading
            // Hand in hand: she walks beside him, the same way.
            if let pid = w.partner, let lead = walkers.first(where: { $0.id == pid }), lead.state == .walking,
               let ls = lead.support, ls.id == support.id, abs(ls.dx - support.dx) < 70, w.inLove > 0 {
                w.dir = lead.dir
                let target = ls.dx - lead.dir * 13 * Self.puppetScale
                let step = max(min(target - support.dx, speed * 1.6 * dt), -speed * 1.6 * dt)
                support.dx += step
                w.phase += abs(step) / (Self.stride * Self.puppetScale * w.size)
                w.timer = max(w.timer, 1)
            } else if w.partner != nil {
                w.partner = nil
            } else if !turning || w.kind == .santa {
                support.dx += w.dir * speed * dt
                // Feet step exactly as far as the body moves: no sliding.
                w.phase += speed * dt / (Self.stride * (w.kind == .santa ? 1 : Self.puppetScale * w.size))
            }
            let margin: Float = 18
            if support.dx < margin { support.dx = margin; w.dir = 1 }
            if support.dx > s.width - margin { support.dx = s.width - margin; w.dir = -1 }
            if let home = w.home, abs(support.dx - home) > 46 { w.dir = support.dx > home ? -1 : 1 }
            if let b = s.bin(at: s.origin.x + support.dx), !s.visible[b] { // a window or the Dock covers it: turn back
                let behind = s.bin(at: s.origin.x + support.dx - w.dir * 12).map { s.visible[$0] } ?? false
                if behind {
                    support.dx -= w.dir * speed * dt * 2
                    w.dir = -w.dir
                } else if w.house == nil, w.kind != .santa {
                    w.state = .resting(.random(in: 2...4)) // covered all round (behind a window): just waits there
                }
            }
            if w.kind != .santa, w.house == nil { clear(&w, surface: s, id: support.id, dx: &support.dx, dt: dt, turning: turning) }
            if let target = w.house, let h = houses.first(where: { $0.id == target }) {
                let dx = h.door.x - (s.origin.x + support.dx)
                w.dir = dx < 0 ? -1 : 1
                if abs(dx) < 2.5 { w.state = .entering(0); support.dx = h.door.x - s.origin.x }
            } else {
                w.house = nil
                w.timer -= dt
                if w.timer <= 0 { beginActivity(&w, surface: s, dx: support.dx) }
            }
        case .working(let t):
            let next = t + dt
            let u0 = CGFloat(t / Self.shovelTime), u1 = CGFloat(next / Self.shovelTime)
            if u0 < PuppetMotion.scoop, u1 >= PuppetMotion.scoop {
                w.load += scoop(&w, surface: support.id, from: s.origin.x + support.dx)
                // Throw it off the cleared stretch: to whichever end is nearer.
                let zone = workZone(&w, surface: s)
                w.throwDir = support.dx - zone.lowerBound < zone.upperBound - support.dx ? -1 : 1
            }
            if u0 < 0.42, u1 >= 0.42, w.throwDir != w.dir { w.dir = w.throwDir } // turns with the load as it lifts
            if u0 < PuppetMotion.release, u1 >= PuppetMotion.release { fling(&w, at: u1, surface: s, id: support.id) }
            if next >= Self.shovelTime { w.state = .walking; w.timer = .random(in: 0.2...0.6) } else { w.state = .working(next) } // on to the next drift
        case .entering(let t):
            if t == 0 { Sound.play(.doorOpen, volume: 0.45) }
            if t < 1.0, t + dt >= 1.0 { Sound.play(.doorClose, volume: 0.45) }
            w.state = t + dt >= Self.doorTime ? .inside(.random(in: 3.5...5.5)) : .entering(t + dt)
        case .inside(let t):
            w.state = t - dt <= 0 ? .exiting(0) : .inside(t - dt)
        case .exiting(let t):
            if t == 0 { Sound.play(.doorOpen, volume: 0.45) }
            if t < 1.0, t + dt >= 1.0 { Sound.play(.doorClose, volume: 0.45) }
            if t > 0.65 { // out of the door: walking away while it swings shut behind
                support.dx += w.dir * 20 * dt
                w.phase += 20 * dt / (Self.stride * Self.puppetScale)
            }
            if t + dt >= Self.doorTime { w.state = .walking; w.house = nil; w.timer = .random(in: 4...8) } else { w.state = .exiting(t + dt) }
        case .gettingUp(let t):
            w.state = t + dt >= 0.9 ? .walking : .gettingUp(t + dt)
        case .landing(let t):
            w.state = t + dt >= 0.35 ? .walking : .landing(t + dt)
        case .chatting(let t):
            if t + dt >= Self.chatTime, WeatherSettings.shared.effectiveTheme == .valentine,
               let other = walkers.first(where: { $0.kind != w.kind && $0.kind.isPerson && $0.support?.id == w.support?.id
                                                    && abs($0.pos.x - w.pos.x) < 50 }) {
                // A date: they go on together, side by side (she keeps beside him), in love for a while.
                w.state = .walking
                let man = w.kind == .man ? w : other
                w.dir = man.cameFrom // off together the way he came
                if w.kind == .woman { w.partner = other.id }
                w.inLove = max(w.inLove, 40)
                w.timer = 40
                w.chatCooldown = 60
            } else if t + dt >= Self.chatTime { // goodbye: each goes back the way it came
                w.state = .walking
                w.dir = w.cameFrom
                w.timer = .random(in: 3...6)
                w.chatCooldown = 25
            } else {
                // They take turns: a mumble and a bubble for whoever is talking.
                let turn = Int(t / 1.25), next = Int((t + dt) / 1.25)
                if next != turn || t == 0, (next % 2 == 0) == (w.kind == .man), t + dt < Self.chatTime - 0.4 {
                    Sound.play(w.kind == .man ? .mumbleMan : .mumbleWoman, volume: 0.45, minGap: 0.5)
                }
                if WeatherSettings.shared.effectiveTheme == .valentine { w.inLove = max(w.inLove, 6) } // a date: hearts
                w.state = .chatting(t + dt)
            }
        case .resting(let t), .angry(let t), .waving(let t), .settingSack(let t), .dazed(let t):
            let left = t - dt
            if case .resting = w.state, w.idleKind == 1, t > 1.6, left <= 1.6 { w.dir = -w.dir } // looks behind him
            if left <= 0 {
                if case .dazed = w.state, w.kind != .santa {
                    w.state = .gettingUp(0)
                } else { w.state = .walking }
                w.knocked = false
            } else {
                switch w.state {
                case .resting: w.state = .resting(left)
                case .angry: w.state = .angry(left)
                case .waving: w.state = .waving(left)
                case .settingSack: w.state = .settingSack(left)
                default: w.state = .dazed(left)
                }
            }
        case .falling, .carried:
            break
        }
        w.support = support
        w.pos = [s.origin.x + support.dx, bins.restingHeight(on: support.id, at: s.origin.x + support.dx) ?? s.base(at: s.origin.x + support.dx)]
        breathe(&w, dt: dt)
        hearts(&w, dt: dt)
    }

    /// In love (Valentine's): little hearts float up from above the head now and then.
    private func hearts(_ w: inout Walker, dt: Float) {
        guard w.inLove > 0 else { return }
        w.inLove -= dt
        if w.inLove <= 0 { w.partner = nil; return }
        w.nextHeart -= dt
        guard w.nextHeart <= 0 else { return }
        w.nextHeart = .random(in: 0.5...1.1)
        let k = Self.puppetScale
        effects.append(Effect(id: newID(), sprite: "valentine/heart", bottom: w.pos + [.random(in: -6...6) * k, 66 * k], scale: 0.026, life: 1.8,
                              grow: 0.6, velocity: [.random(in: -5...5), 16]))
    }

    /// Cupid's targets: where each person's heart is (display-local), by walker id.
    var hearts: [(id: Int, at: SIMD2<Float>)] {
        walkers.filter { $0.kind.isPerson && $0.house == nil && ($0.state == .walking || { if case .resting = $0.state { return true }; return false }($0)) }
            .map { ($0.id, $0.pos + [0, 34 * Self.puppetScale]) }
    }

    /// Struck by Cupid's arrow: in love, and off to find someone of the other kind on the same surface.
    func strikeWithLove(_ id: Int) {
        guard let i = walkers.firstIndex(where: { $0.id == id }) else { return }
        walkers[i].inLove = 45
        walkers[i].nextHeart = 0
        walkers[i].chatCooldown = 0
        let me = walkers[i]
        for _ in 0..<5 {
            effects.append(Effect(id: newID(), sprite: "valentine/heart", bottom: me.pos + [.random(in: -10...10), 50 * Self.puppetScale],
                                  scale: 0.03, life: 1.4, grow: 0.8, velocity: [.random(in: -30...30), .random(in: 20...45)]))
        }
        if let other = walkers.filter({ $0.kind.isPerson && $0.kind != me.kind && $0.support?.id == me.support?.id && $0.id != me.id })
            .min(by: { abs($0.pos.x - me.pos.x) < abs($1.pos.x - me.pos.x) }) {
            walkers[i].seeking = other.id
            walkers[i].dir = other.pos.x > me.pos.x ? 1 : -1
            walkers[i].timer = 30
            if let j = walkers.firstIndex(where: { $0.id == other.id }) { walkers[j].chatCooldown = 0 }
        }
    }

    /// Seconds a door takes for someone to go through it: open, step in (or out), shut.
    static let doorTime: Float = 1.3

    /// Snow on the surface just ahead, deepest bin.
    private func snowAhead(_ s: Surface, dx: Float, dir: Float) -> Float {
        (1...6).compactMap { k in s.bin(at: s.origin.x + dx + dir * Float(8 + k * 4)) }.map { s.snow[$0] }.max() ?? 0
    }

    /// Cold air: a little cloud of breath now and then (often while warming the hands).
    private func breathe(_ w: inout Walker, dt: Float) {
        guard w.kind.isPerson, w.cannon == nil, WeatherSettings.shared.isChristmas else { return } // (only winter air shows breath)
        switch w.state {
        case .walking, .working, .resting, .angry: break
        default: return
        }
        w.nextBreath -= dt
        guard w.nextBreath <= 0 else { return }
        let warming = { if case .resting = w.state { return w.idleKind == 2 }; return false }()
        w.nextBreath = warming ? .random(in: 0.7...1.1) : .random(in: 2.2...4)
        let k = Self.puppetScale, f: Float = w.facing < 0 ? -1 : 1
        let mouth = w.pos + [f * (warming ? 4 : 5) * k, (warming ? 34 : 39) * k]
        effects.append(Effect(id: newID(), sprite: "rig/breath", bottom: mouth, scale: 0.13, life: 1.4, grow: 1.3,
                              velocity: [f * (warming ? 3 : 9), 7]))
    }

    private func rig(_ w: Walker) -> RigModel { w.kind == .woman ? .woman : .man }

    static let chatTime: Float = 5
    #if DEBUG
    static let chatChance: Float = CommandLine.arguments.contains("--chat-soon") ? 1 : 0.2
    #else
    static let chatChance: Float = 0.2
    #endif

    private func id_(_ w: Walker) -> SurfaceID? { w.support?.id }

    /// A man and a woman walking towards each other on the same surface stop for a chat.
    private func meetings(dt: Float) {
        for i in walkers.indices { walkers[i].chatCooldown = max(0, walkers[i].chatCooldown - dt) }
        for i in walkers.indices {
            for j in walkers.indices where j > i {
                let a = walkers[i], b = walkers[j]
                guard a.kind.isPerson, b.kind.isPerson, a.kind != b.kind, a.state == .walking, b.state == .walking,
                      a.house == nil, b.house == nil, a.chatCooldown == 0, b.chatCooldown == 0,
                      let sa = a.support, let sb = b.support, sa.id == sb.id else { continue }
                let gap = b.pos.x - a.pos.x
                let k = Self.puppetScale
                guard abs(gap) < 44 * k, abs(gap) > 26 * k else { continue }
                // Coming towards each other (or one walking up to the other).
                guard a.dir * gap > 0 || b.dir * -gap > 0 else { continue }
                for (n, other) in [(i, b), (j, a)] {
                    walkers[n].cameFrom = -walkers[n].dir
                    walkers[n].dir = other.pos.x > walkers[n].pos.x ? 1 : -1 // face each other
                    walkers[n].state = .chatting(0)
                    walkers[n].workTarget = nil
                    walkers[n].seeking = nil
                }
                if WeatherSettings.shared.effectiveTheme == .newYear { Sound.play(.glassClink, volume: 0.5, minGap: 1) } // cheers!
            }
        }
    }

    #if DEBUG
    private var reportClock: Float = 0
    /// Dev aid (`--surface-report`): twice a second, where every figure's feet are against what it stands on.
    private func report(dt: Float) {
        reportClock += dt
        guard reportClock >= 0.5 else { return }
        reportClock = 0
        var lines: [String] = []
        for w in walkers where w.kind.isPerson {
            var line = "walker \(w.id) \(w.state) pos=(\(Int(w.pos.x)),\(String(format: "%.1f", w.pos.y)))"
            if let sup = w.support, let s = bins.surfaces[sup.id] {
                let x = s.origin.x + sup.dx
                let snow = s.bin(at: x).map { s.snow[$0] } ?? -1
                let vis = s.bin(at: x).map { s.visible[$0] } ?? false
                let ground = s.base(at: x)
                line += " on=\(sup.id) top=\(String(format: "%.1f", ground)) snow=\(String(format: "%.1f", snow)) visible=\(vis)"
                line += " gap=\(String(format: "%.2f", w.pos.y - ground - snow * 0.6))"
            } else { line += " on=nothing" }
            if let z = w.zone, let sup = w.support, let s = bins.surfaces[sup.id] {
                let inZone = s.snow.indices.filter { s.visible[$0] && z.contains(s.x($0) - s.origin.x) }.map { s.snow[$0] }
                line += String(format: " zoneSnow=%.0f zoneMax=%.1f load=%.1f", inZone.reduce(0, +), inZone.max() ?? 0, w.load)
            }
            lines.append(line)
        }
        let windows = WindowTracker.shared.windows.map { "\($0.owner)\($0.isWidget ? "[widget]" : "") \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height))" }
        FileHandle.standardError.write(("--- t=\(String(format: "%.1f", clock)) windows: \(windows.joined(separator: " | "))\n" + lines.joined(separator: "\n") + "\n").data(using: .utf8)!)
    }
    #endif

    /// Surfaces for physics points: the top of whatever the point fell through (the screen bottom at worst).
    private var ground: (SIMD2<Float>, SIMD2<Float>) -> Float? {
        { [bins] a, b in bins.support(from: a, to: b)?.y ?? (b.y < 0 ? 0 : nil) }
    }

    /// Falling or carried: the design's drawing of it falling (or stumbling) flies as one body — thrown, it spins;
    /// held by the jacket, it swings under the pointer. It lands on whatever it falls onto.
    private func stepBody(_ w: inout Walker, dt: Float) {
        let k = Self.puppetScale
        let f: Float = w.facing < 0 ? -1 : 1
        if !w.airborne { // just left its feet: lets go of the shovel
            w.airborne = true
            w.fallTop = w.pos.y
            w.tilt = 0
            w.spin = w.knocked ? (w.vel.x >= 0 ? -1 : 1) * f * .random(in: 3...5) : .random(in: -1.2...1.2)
            if w.dropped == nil, WeatherSettings.shared.isChristmas { // (only Christmas's people carry a shovel)
                let tip = w.pos + [f * 17 * k, 3 * k]
                // It leaves the hands with the body's own speed (give or take a little): they land close together.
                w.dropped = DroppedShovel(tip: tip, end: tip + [f * 5 * k, 38 * k], velocity: w.vel + [.random(in: -15...15), .random(in: -15...15)],
                                          dt: max(dt, 1 / 120))
            }
        }
        if w.state == .carried {
            guard let pin = w.pin else { return }
            // Hangs by the jacket: the body below the hand, swinging against the pointer's motion.
            let feet = pin - [0, 38 * k]
            let v = (feet - w.pos) / max(dt, 1 / 240)
            w.vel = v
            w.pos = feet
            w.spin += (-38 * w.tilt - 3.5 * w.spin - v.x * 0.02 * f) * dt
            w.tilt = min(max(w.tilt + w.spin * dt, -1.2), 1.2)
            w.fallTop = max(w.fallTop, w.pos.y)
            return
        }
        // The tumbling drawing turns about its middle, so whichever part is lowest right now meets the ground first.
        func lowest(_ tilt: Float) -> Float {
            let k = Self.puppetScale
            return 22 * k - (23 * k * abs(cos(tilt)) + 12 * k * abs(sin(tilt)))
        }
        let old = w.pos + [0, lowest(w.tilt)]
        w.vel.y -= Physics.g * dt
        w.pos += w.vel * dt
        w.pos.x = min(max(w.pos.x, 12), bounds.x - 12)
        w.tilt += w.spin * dt
        if let hit = bins.support(from: old, to: w.pos + [0, lowest(w.tilt)], groundOnly: w.groundOnly), let s = bins.surfaces[hit.id] {
            w.pos.y = hit.y
            w.support = Support(id: hit.id, dx: w.pos.x - s.origin.x)
            land(&w, drop: w.fallTop - hit.y)
        } else if w.pos.y < -30, let s = bins.surfaces[.floor] { // nothing caught it
            w.support = Support(id: .floor, dx: min(max(w.pos.x, 20), s.width - 20))
            w.pos = [s.origin.x + w.support!.dx, s.base(at: s.origin.x + w.support!.dx)]
            land(&w, drop: w.fallTop)
        }
    }

    private func land(_ w: inout Walker, drop: Float) {
        w.vel = .zero
        w.groundOnly = false
        w.airborne = false
        w.tilt = 0; w.spin = 0
        landed(&w, drop: drop)
    }

    /// Springs for the pompom and the scarf tail: they lag behind when the body speeds up, stops or turns.
    private func swing(_ w: inout Walker, dt: Float) {
        guard dt > 0 else { return }
        let v = w.lastPos.map { (w.pos - $0) / dt } ?? .zero
        var a = (v - w.lastVel) / dt
        a = simd_clamp(a, SIMD2(repeating: -2500), SIMD2(repeating: 2500))
        w.lastPos = w.pos; w.lastVel = v
        let forward = a.x * (w.facing < 0 ? -1 : 1)
        if (w.facing < 0) != (w.lastFacing < 0) { w.pomV += 7; w.scarfV += 5 } // whipped round in a turn
        w.lastFacing = w.facing
        let bob = Float(w.state == .walking ? sin(w.phase * .pi * 4) : 0)
        w.pomV += (-110 * w.pom - 6 * w.pomV - forward * 0.0016 + bob * 1.5) * dt
        w.scarfV += (-32 * w.scarf - 3.2 * w.scarfV - forward * 0.0022) * dt
        w.pom = min(max(w.pom + w.pomV * dt, -0.7), 0.7)
        w.scarf = min(max(w.scarf + w.scarfV * dt, -1), 1)
    }

    /// Which motion the figure is in: a change starts a blend from the last pose drawn.
    private func poseKey(_ w: Walker) -> Int {
        switch w.state {
        case .walking: return w.pushing ? 1 : 2
        case .working: return 3
        case .resting: return 4 + w.idleKind
        case .angry: return 8
        case .waving: return 9
        case .falling: return 10
        case .dazed: return 11
        case .carried: return 12
        case .entering: return 13
        case .inside: return 14
        case .exiting: return 15
        case .gettingUp: return 16
        case .settingSack: return 17
        case .landing: return 18
        case .chatting: return 19
        }
    }

    private func beginActivity(_ w: inout Walker, surface s: Surface, dx: Float) {
        w.timer = .random(in: 2.5...5.5)
        if w.visitor { w.timer = 99; return } // the visit script steers him
        switch w.kind {
        case .man, .woman:
            // Now and then: over to the other one for a chat.
            if let support = w.support, w.chatCooldown == 0, Float.random(in: 0...1) < Self.chatChance,
               let other = walkers.first(where: { $0.kind.isPerson && $0.kind != w.kind && $0.support?.id == support.id }) {
                w.seeking = other.id
                w.dir = other.pos.x > w.pos.x ? 1 : -1
                w.timer = 30
                return
            }
            if let support = w.support, Float.random(in: 0...1) < Self.visitChance,
               let h = houses.filter({ $0.surface == support.id }).randomElement() {
                w.house = h.id // go in, wave from the window, come back out
                return
            }
            if WeatherSettings.shared.isChristmas, let target = deepestSnow(&w, surface: s), target.depth > 1.0 { // (snow only: no digging at a party)
                w.workTarget = target.dx // walk over and dig in
                w.dir = target.dx > dx ? 1 : -1
                w.timer = 8
            } else if Bool.random() {
                w.idleKind = Int.random(in: 0...2)
                w.state = .resting(w.idleKind == 0 ? .random(in: 1.2...2.4) : .random(in: 3.2...4.6))
            } else {
                w.dir = -w.dir
            }
        case .santa:
            if Float.random(in: 0...1) < 0.45 { w.state = .waving(1.4) } else { w.dir = -w.dir }
        case .reindeer:
            break
        }
    }

    static let shovelTime: Float = 2.0, stride: Float = 18 // short cartoon legs: quick, short steps (feet never slide)

    /// The blade digs in: snow ahead of it comes off the surface onto the shovel.
    private func scoop(_ w: inout Walker, surface id: SurfaceID, from x: Float) -> Float {
        var taken: Float = 0
        for k in 0..<7 { taken += bins.take(from: id, at: x + w.dir * Float(24 + k * 4) * Self.puppetScale, fraction: 0.6) }
        return taken
    }

    /// Where the snow sits on the blade at point `u` of the shovelling cycle, in display points.
    private func bladeLoad(_ w: Walker, _ u: CGFloat) -> SIMD2<Float> {
        let pose = PuppetMotion.shovelling(u, clock: 0) // the snow on the blade in the design's carry drawing
        let lift = Float(pose.spriteOffset.y), push = Float(pose.spriteOffset.x)
        return w.pos + [w.dir * (33 + push), 40 + lift] * Self.puppetScale
    }

    /// The fling: the snow leaves the blade in a ballistic arc that lands just past the end of the cleared stretch,
    /// where it piles up (the particles land on whatever is there and add to its snow: nothing is lost).
    private func fling(_ w: inout Walker, at u: CGFloat, surface s: Surface, id: SurfaceID) {
        Sound.play(.swoosh, volume: 0.18, minGap: 0.8)
        let b = bladeLoad(w, u)
        let zone = workZone(&w, surface: s)
        // Onto the lowest spot 20–60 pt past the end of its stretch (so the pile spreads instead of towering).
        let from = s.origin.x + (w.throwDir < 0 ? zone.lowerBound : zone.upperBound)
        let edge = Swift.stride(from: Float(20), through: 60, by: 4).map { from + w.throwDir * $0 }
            .min { (bins.restingHeight(on: id, at: $0) ?? .infinity) < (bins.restingHeight(on: id, at: $1) ?? .infinity) } ?? from + w.throwDir * 30
        let landY = bins.restingHeight(on: id, at: edge) ?? w.pos.y
        // The shovelful leaves the blade as a few packed lumps (most of the snow) breaking up into a spray of
        // crumbs, all on one ballistic arc under the world's gravity.
        guard w.load > 0.05 else { return }
        let lumps = min(Int(w.load / 6) + 2, 5), crumbs = min(Int(w.load * 0.8) + 8, 40)
        let flight: Float = .random(in: 0.5...0.62)
        for k in 0..<(lumps + crumbs) {
            let lump = k < lumps
            let tx = edge + .random(in: lump ? -5...5 : -12...12), tf = flight * .random(in: lump ? 0.97...1.03 : 0.9...1.1)
            let v = SIMD2<Float>((tx - b.x) / tf, (landY - b.y + 0.5 * Physics.g * tf * tf) / tf)
            bins.released.append(.debris(.snow, at: b + [.random(in: -3...3), .random(in: -2...3)],
                                         velocity: v + (lump ? .zero : [.random(in: -12...12), .random(in: -10...10)]),
                                         size: lump ? .random(in: 3.6...5.4) : .random(in: 1.4...2.6),
                                         mass: w.load * (lump ? 0.8 / Float(lumps) : 0.2 / Float(crumbs)), ballistic: true))
        }
        w.load = 0
    }

    /// The stretch of its surface a shoveller keeps clear (offsets along the surface).
    private func workZone(_ w: inout Walker, surface s: Surface) -> ClosedRange<Float> {
        if let z = w.zone, z.upperBound <= s.width { return z }
        let centre = w.home ?? (w.support?.dx ?? s.width / 2)
        let half: Float = w.person != nil ? 60 : 110
        let lo = max(centre - half, 16), hi = min(centre + half, s.width - 16)
        let zone = lo...max(hi, lo + 1)
        w.zone = zone
        return zone
    }

    /// The deepest visible snow in the shoveller's stretch.
    private func deepestSnow(_ w: inout Walker, surface s: Surface) -> (dx: Float, depth: Float)? {
        let zone = workZone(&w, surface: s)
        var best: (Float, Float)?
        for i in s.snow.indices where s.visible[i] {
            let dx = s.x(i) - s.origin.x
            guard zone.contains(dx), s.snow[i] > (best?.1 ?? 0) else { continue }
            best = (dx, s.snow[i])
        }
        return best
    }

    /// Walking about its stretch: the blade on the ground plows the snow ahead of it (it heaps up on the blade and
    /// a cleared path is left behind), boots leave prints, and it digs in where the snow is deep.
    private func clear(_ w: inout Walker, surface s: Surface, id: SurfaceID, dx: inout Float, dt: Float, turning: Bool) {
        let k = Self.puppetScale
        let x = s.origin.x + dx
        if w.pushing, !turning {
            let blade = x + w.dir * 24 * k
            for off in [-4, 0, 4] as [Float] { w.load += bins.take(from: id, at: blade + off, fraction: min(1, 2.6 * dt)) }
            if w.load > 12 { // a full blade: lift it and throw
                w.state = .working(Self.shovelTime * Float(PuppetMotion.scoop))
                let zone = workZone(&w, surface: s)
                w.throwDir = dx - zone.lowerBound < zone.upperBound - dx ? -1 : 1
                return
            }
        }
        // Footprints: each planted boot presses the snow down.
        let step = Int(w.phase * 2)
        if step != w.footStep {
            w.footStep = step
            let foot = x + w.dir * (step % 2 == 0 ? -3 : 3) * k
            if let i = s.bin(at: foot), s.snow[i] > 1.5 { // pressed down: the snow is pushed aside, not lost
                let pressed = bins.take(from: id, at: foot, fraction: 0.18)
                var back: Float = 0
                for side: Float in [-1, 1] { back += bins.add(to: id, at: foot + side * Surface.binWidth, amount: pressed / 2) }
                if back > 0 { _ = bins.add(to: id, at: foot, amount: back) } // no room aside: it stays where it was
            }
        }
        // Heading for deep snow: dig in when it's under the blade.
        if let target = w.workTarget {
            let ahead = (target - dx) * w.dir
            if ahead < 0 { w.dir = -w.dir } // walked past it
            if abs(ahead) < 30 * k {
                w.workTarget = nil
                w.state = .working(0)
            }
        }
        if let id = w.seeking { // off to see the other one
            if let other = walkers.first(where: { $0.id == id }), other.support?.id == id_(w), other.kind.isPerson {
                w.dir = other.pos.x > x ? 1 : -1
                return
            }
            w.seeking = nil
        }
        if let zone = w.zone, !zone.contains(dx), w.house == nil { w.dir = dx < zone.lowerBound ? 1 : -1 } // stays on its stretch
    }

    private func startFalling(_ w: inout Walker, push: SIMD2<Float>) {
        Sound.play(.whoosh, volume: 0.7)
        if w.knocked { w.groundOnly = true } // knocked off a window or a roof: all the way down
        w.state = .falling
        w.vel = push
        w.pos.y -= 2 // just below its own edge, so it can't land on it again at once
        w.fallTop = w.pos.y
        w.support = nil
    }

    private func landed(_ w: inout Walker, drop: Float) {
        w.shotFrom = nil
        // Landed somewhere hidden (the screen bottom behind the Dock): step out to the nearest visible spot.
        if var support = w.support, let s = bins.surfaces[support.id], let b = s.bin(at: s.origin.x + support.dx), !s.visible[b],
           let open = s.visible.indices.filter({ s.visible[$0] }).min(by: { abs($0 - b) < abs($1 - b) }) {
            support.dx = min(max(s.x(open) - s.origin.x + (open < b ? -16 : 16), 18), s.width - 18)
            w.support = support
            w.pos = [s.origin.x + support.dx, s.base(at: s.origin.x + support.dx)]
        }
        let hard = w.knocked || drop > 70
        if hard {
            splash(at: w.pos, size: w.kind == .santa ? 1.4 : 1)
            Sound.play(.land, volume: 0.8)
            if WeatherSettings.shared.isChristmas { Sound.play(.snowCrunch, volume: 0.6) }
            if !w.visitor { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { Sound.play(.dizzy, volume: 0.5) } }
        } else if drop > 8, WeatherSettings.shared.isChristmas {
            Sound.play(.snowCrunch, volume: 0.35)
        }
        if w.visitor, drop > 30 || WeatherSettings.shared.santaUnlocked { // (pulled out of the chimney: unlocked already)
            unlockSanta(&w)
            return
        }
        w.state = hard ? .dazed(w.kind == .santa ? 1.6 : 2.6) : (w.kind == .santa ? .walking : .landing(0))
        // Santa thrown or dropped into the snow: it bursts out of that spot and buries the screen; he lies in it,
        // seeing stars, until the plow has dug him out.
        if hard, w.kind == .santa, let buried = snowBlast(at: w) { w.state = .dazed(buried) }
        if w.kind == .santa, !w.visitor, let support = w.support {
            w.home = support.dx
            saveSpot(of: support)
        }
    }

    // MARK: The Christmas Cannon

    /// A cannon placed in Theme Studio (display-local): its mouth and the speed it fires at.
    struct CannonSpot {
        let id: UUID
        let mouth: SIMD2<Float>
        let velocity: SIMD2<Float>
        let radius: Float
    }
    var cannons: [CannonSpot] = []
    /// While a cannon is loaded: where the shot will go (shown as a dashed line), by cannon.
    private(set) var flights: [UUID: [CGPoint]] = [:]

    /// A reindeer placed in Theme Studio: it can be picked up off its spot (and thrown into a cannon).
    struct AnimalSpot {
        let id: UUID
        let frame: CGRect
        let base: SIMD2<Float>
        let height: Float
    }
    var animals: [AnimalSpot] = []
    private func animal(at p: SIMD2<Float>) -> AnimalSpot? {
        guard !WorldEditor.shared.isEditing else { return nil }
        return animals.last { !Cannon.freed.contains($0.id) && $0.frame.insetBy(dx: -3, dy: -3).contains(CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))) }
    }

    /// The middle of the body: what has to reach a cannon's mouth.
    private func centre(of w: Walker) -> SIMD2<Float> {
        switch w.kind {
        case .man, .woman: w.pos + [0, 26 * Self.puppetScale * w.size]
        case .santa: w.pos + [0, 30 * w.size]
        case .reindeer: w.pos + [0, 50 * w.size]
        }
    }

    private func catcher(for w: Walker) -> CannonSpot? {
        guard !cannons.isEmpty, !WorldEditor.shared.isEditing else { return nil }
        let c = centre(of: w)
        return cannons.first { spot in
            !(spot.id == w.shotFrom && w.shotAge < 0.6) && simd_distance(c, spot.mouth) < spot.radius
        }
    }

    /// In it goes: hidden in the barrel, which rumbles for a second (the dashed line shows where it'll fly).
    private func load(_ w: inout Walker, _ spot: CannonSpot) {
        w.cannon = (spot.id, 0)
        w.state = .falling
        w.vel = .zero; w.support = nil; w.pin = nil; w.house = nil
        w.airborne = false; w.tilt = 0; w.spin = 0
        w.pos = spot.mouth - (centre(of: w) - w.pos)
        if grab?.id == w.id { grab = nil }
        Cannon.loadedAt[spot.id] = CACurrentMediaTime()
        Sound.play(.thunk, volume: 0.8)
        let mouths = cannons.map { (point: CGPoint(x: CGFloat($0.mouth.x), y: CGFloat($0.mouth.y)), radius: CGFloat($0.radius)) }
        let start = CGPoint(x: CGFloat(spot.mouth.x), y: CGFloat(spot.mouth.y))
        flights[spot.id] = Cannon.flight(from: start, velocity: CGVector(dx: CGFloat(spot.velocity.x), dy: CGFloat(spot.velocity.y)),
                                         bounds: CGSize(width: CGFloat(bounds.x), height: CGFloat(bounds.y)), mouths: mouths) { [bins] a, b in
            bins.support(from: SIMD2(Float(a.x), Float(a.y)), to: SIMD2(Float(b.x), Float(b.y))) != nil
        }.points
    }

    private func stepLoaded(_ w: inout Walker, dt: Float) {
        guard let c = w.cannon else { return }
        guard let spot = cannons.first(where: { $0.id == c.id }) else { // the cannon went (or its window): out they drop
            w.cannon = nil
            Cannon.loadedAt[c.id] = nil; flights[c.id] = nil
            w.fallTop = w.pos.y
            return
        }
        w.pos = spot.mouth - (centre(of: w) - w.pos)
        let t = c.t + dt
        if t < Cannon.fuse { w.cannon = (c.id, t); return }
        fire(&w, spot)
    }

    /// Boom: out along the barrel at the cannon's speed, tumbling, with a puff of smoke and snow.
    private func fire(_ w: inout Walker, _ spot: CannonSpot) {
        w.cannon = nil
        Cannon.loadedAt[spot.id] = nil
        Cannon.firedAt[spot.id] = CACurrentMediaTime()
        flights[spot.id] = nil
        w.state = .falling
        w.vel = spot.velocity
        w.shotFrom = spot.id
        w.shotAge = 0
        w.knocked = true        // lands hard (dizzy), but on anything on the way — not only the ground
        w.groundOnly = false
        w.airborne = false
        w.dir = spot.velocity.x >= 0 ? 1 : -1
        w.facing = w.dir
        w.spin = (spot.velocity.x >= 0 ? -1 : 1) * .random(in: 5...8)
        w.fallTop = w.pos.y + max(spot.velocity.y, 0) * max(spot.velocity.y, 0) / (2 * Physics.g) // the top of its arc
        Sound.play(.fireworkBoom, volume: 0.75)
        let dir = simd_normalize(spot.velocity)
        effects.append(Effect(id: newID(), sprite: "interactions_splats/burst_3", bottom: spot.mouth - [0, 10],
                              scale: 0.16, life: 0.6, grow: 1.2, velocity: dir * 40))
        for _ in 0..<24 { // powder blown out of the barrel
            let spread = SIMD2<Float>(.random(in: -1...1), .random(in: -1...1)) * 90
            bins.released.append(.debris(.snow, at: spot.mouth, velocity: dir * Float.random(in: 120...320) + spread, size: .random(in: 1.2...2.6)))
        }
    }

    /// A reindeer out of its spot: it stays where it's put (flying, if that's in the air) until it's thrown or shot;
    /// then it falls, lands in the snow with a thud and gets up again.
    private func stepAnimal(_ w: inout Walker, dt: Float) {
        switch w.state {
        case .carried:
            return
        case .falling:
            let old = w.pos
            w.vel.y -= Physics.g * dt
            w.pos += w.vel * dt
            w.pos.x = min(max(w.pos.x, 12), bounds.x - 12)
            w.tilt += w.spin * dt
            w.fallTop = max(w.fallTop, w.pos.y)
            var hit: (id: SurfaceID, y: Float)? = bins.support(from: old, to: w.pos)
            if hit == nil, w.pos.y < -30, bins.surfaces[.floor] != nil { hit = (.floor, 0) } // nothing caught it
            guard let hit, let s = bins.surfaces[hit.id] else { return }
            w.pos = [min(max(w.pos.x, s.origin.x + 10), s.origin.x + s.width - 10), hit.y]
            w.support = Support(id: hit.id, dx: w.pos.x - s.origin.x)
            w.vel = .zero; w.tilt = 0; w.spin = 0; w.shotFrom = nil
            if w.knocked || w.fallTop - hit.y > 70 {
                splash(at: w.pos, size: 1.1)
                Sound.play(.land, volume: 0.7)
                w.state = .dazed(1.8)
            } else {
                w.state = .walking
            }
            w.knocked = false
        default:
            if w.hover { return }
            if let sup = w.support, bins.onHold(sup.id) { return }
            guard let support = w.support, let s = bins.surfaces[support.id], s.present,
                  let y = bins.restingHeight(on: support.id, at: s.origin.x + support.dx) else {
                w.state = .falling; w.support = nil; w.vel = .zero; w.fallTop = w.pos.y // what it stood on went away
                return
            }
            w.pos = [s.origin.x + support.dx, y]
            if case .dazed(let t) = w.state { w.state = t > dt ? .dazed(t - dt) : .walking }
        }
    }

    /// Picked up off its spot: the placed picture hides and the reindeer is a character from now on (this run).
    private func free(_ a: AnimalSpot) -> Walker {
        var w = Walker(id: newID(), kind: .reindeer)
        w.pos = a.base
        w.size = a.height / 110 // its picture is 110 px tall
        w.animal = a.id
        w.hover = true
        w.dir = 1; w.facing = 1
        Cannon.freed.insert(a.id)
        walkers.append(w)
        return w
    }

    // MARK: Santa's visit

    private func startVisit() {
        guard let house = houses.randomElement() else { return } // no house, no Santa
        visit = Visit(house: house.id)
        untilVisit = .random(in: 200...420)
        Self.summonRequested = false
    }

    private func updateVisit(dt: Float) {
        guard var v = visit else { return }
        guard let h = houses.first(where: { $0.id == v.house }) else { visit = nil; return } // the house was removed
        var finished = false
        defer { visit = finished ? nil : v }
        let ridgeLength = max(simd_length(h.ridgeRight - h.ridgeLeft), 1)
        let pace = 24 * h.k / ridgeLength // ridge fraction per second
        switch v.phase {
        case .flyby(let t):
            if t == 0 || (t < 2.4 && t + dt >= 2.4) { Sound.play(.sleighBells, volume: 0.35) } // far off, crossing the moon
            v.phase = t > 6 ? .arriving(0) : .flyby(t + dt)
        case .arriving(let t):
            if t == 0 || (t < 2.2 && t + dt >= 2.2) { Sound.play(.sleighBells, volume: 0.7) }
            if t > 2.8, t - dt <= 2.8 { spray(at: h.ridge(Visit.sleighU), toward: 1) }
            v.phase = t > 3.6 ? .onRoof : .arriving(t + dt)
        case .onRoof:
            if v.knockedOff { v.phase = .departing(0, empty: true); return }
            let stop = h.chimneyU - 0.07
            switch v.step {
            case .toChimney:
                v.santaU += pace * dt
                if v.santaU >= stop { v.santaU = stop; v.step = .crouch(0) }
            case .crouch(let t): v.step = t > 0.5 ? .jump(0) : .crouch(t + dt)
            case .jump(let t): v.step = t > 0.55 ? .dive(0) : .jump(t + dt)
            case .dive(let t):
                if t == 0 { Sound.play(.chimney, volume: 0.6) }
                if t > 0.45 { v.step = .stuck(0); chimneyPuff(h); Sound.play(.land, volume: 0.5) } else { v.step = .dive(t + dt) }
            case .stuck(let t):
                // Stuck fast, legs kicking: he stays like that until someone pulls him out by the legs.
                let kicking = t.truncatingRemainder(dividingBy: 4) < 2.6
                if kicking, Int(t * 7) != Int((t + dt) * 7), Int((t + dt) * 7) % 4 == 0 {
                    effects.append(Effect(id: newID(), sprite: "interactions_splats/burst_1", bottom: h.chimney + [.random(in: -6...6) * h.k, 2 * h.k],
                                          scale: 0.06 * h.k, life: 0.6, grow: 0.6))
                }
                v.step = .stuck(t + dt)
            case .inside(let t):
                if t > 5 { v.step = .popOut(0); chimneyPuff(h); Sound.play(.pop, volume: 0.6) } else { v.step = .inside(t + dt) }
            case .popOut(let t): v.step = t > 0.7 ? .toSleigh : .popOut(t + dt)
            case .toSleigh:
                v.santaU -= pace * dt
                if v.santaU <= Visit.sleighU + 0.06 { v.step = .board(0) }
            case .board(let t):
                if t > 0.35 { v.phase = .departing(0, empty: false) } else { v.step = .board(t + dt) }
            }
        case .departing(let t, let empty):
            if t == 0 { Sound.play(.sleighBells, volume: 0.7) }
            if t > 4.5 { finished = true } else { v.phase = .departing(t + dt, empty: empty) }
        }
    }

    private func chimneyPuff(_ h: HouseSpot) {
        effects.append(Effect(id: newID(), sprite: "interactions_splats/burst_3", bottom: h.chimney, scale: 0.14 * h.k, life: 0.8, grow: 0.8))
        for _ in 0..<18 {
            bins.released.append(.debris(.snow, at: h.chimney + [.random(in: -4...4), 2],
                                         velocity: [.random(in: -60...60), .random(in: 120...260)], size: .random(in: 1.2...2.6)))
        }
    }

    /// Santa on the roof right now (sprite and position), when he is visible there.
    private func roofSanta(_ v: Visit, _ h: HouseSpot) -> ActorSprite? {
        guard case .onRoof = v.phase, !v.knockedOff else { return nil }
        let k = h.k, scale = 0.27 * k
        let at = h.ridge(v.santaU)
        let top = h.chimney + [0, 4 * k]
        func arc(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float, lift: Float) -> SIMD2<Float> {
            a + (b - a) * t + [0, sin(t * .pi) * lift]
        }
        switch v.step {
        case .toChimney:
            return ActorSprite(id: 7, sprite: "santa/santa_carry_\(Int(clock * 6) % 4)", bottom: at, scale: scale)
        case .crouch:
            return ActorSprite(id: 7, sprite: "santa/santa_crouch", bottom: at, scale: scale)
        case .jump(let t):
            return ActorSprite(id: 7, sprite: "santa/santa_jump", bottom: arc(at, top + [0, 10 * k], min(t / 0.55, 1), lift: 34 * k), scale: scale)
        case .dive(let t):
            let u = min(t / 0.45, 1)
            return ActorSprite(id: 7, sprite: "santa/santa_dive_1", bottom: top + [0, (14 - 34 * u) * k], scale: scale,
                               alpha: 1 - max(0, (u - 0.45) / 0.55), rotation: -0.9)
        case .stuck(let t):
            // The design's "stuck in the chimney": his bottom and kicking legs out of the top of the chimney.
            let kicking = t.truncatingRemainder(dividingBy: 4) < 2.6 || v.pullStart != nil
            let frame = kicking ? [0, 1, 2, 3, 4, 3, 2, 1][Int(t * 8) % 8] : 0
            let size = 0.0015 * h.height // his belly a little wider than the chimney
            let lift = min(v.pull, 26 * k) * 0.45 // pulled: he budges up a bit
            return ActorSprite(id: 7, sprite: "santa/stuck_legs_\(frame)", bottom: h.chimney + [0, -3 * k + lift], scale: size,
                               rotation: kicking ? sin(t * 19) * 0.05 : 0)
        case .inside:
            return nil
        case .popOut(let t):
            let u = min(t / 0.7, 1)
            return ActorSprite(id: 7, sprite: "santa/santa_jump", bottom: arc(top + [0, -12 * k], h.ridge(h.chimneyU - 0.07), u, lift: 40 * k),
                               scale: scale, alpha: min(1, u * 3))
        case .toSleigh:
            return ActorSprite(id: 7, sprite: "santa/santa_walk_\(Int(clock * 4) % 2)", bottom: at, scale: scale, flip: true)
        case .board(let t):
            return ActorSprite(id: 7, sprite: "santa/santa_walk_0", bottom: at, scale: scale, flip: true, alpha: 1 - min(t / 0.35, 1))
        }
    }

    /// Knocking Santa off the roof: he tumbles down onto whatever is below — and is unlocked when he lands.
    private func knockSantaOffRoof(_ v: inout Visit, _ h: HouseSpot, from p: SIMD2<Float>) {
        guard let sprite = roofSanta(v, h) else { return }
        var santa = Walker(id: newID(), kind: .santa)
        santa.pos = sprite.bottom
        santa.visitor = true
        santa.knocked = true
        santa.dir = p.x < sprite.bottom.x ? 1 : -1
        startFalling(&santa, push: [santa.dir * 80, 170])
        santa.fallTop = sprite.bottom.y
        walkers.append(santa)
        v.knockedOff = true
    }

    private func unlockSanta(_ w: inout Walker) {
        if !WeatherSettings.shared.santaUnlocked { Sound.play(.unlock, volume: 0.8) }
        w.visitor = false
        w.carrying = false
        w.state = .dazed(3.2)
        if let support = w.support { w.home = support.dx; saveSpot(of: support) }
        splash(at: w.pos, size: 1.8)
        if let buried = snowBlast(at: w) { w.state = .dazed(max(3.2, buried)) }
        else { for k in 0..<5 { // the big one lands on the screen glass too
            glass.append(Effect(id: newID(), sprite: "interactions_splats/splat_\(k % 6)",
                                bottom: [.random(in: bounds.x * 0.1...bounds.x * 0.9), .random(in: bounds.y * 0.2...bounds.y * 0.75)],
                                scale: .random(in: 0.7...1.1), life: .random(in: 7...10), grow: 0, velocity: [0, -.random(in: 4...9)]))
        } }
        if visit != nil { visit?.knockedOff = true }
        announceUnlock()
    }

    /// Santa is the user's now: remembered, and the celebration shows (once).
    private func announceUnlock() {
        guard !WeatherSettings.shared.santaUnlocked else { return }
        WeatherSettings.shared.santaUnlocked = true
        NotificationCenter.default.post(name: .santaUnlocked, object: nil)
    }

    // MARK: Effects

    /// Bursts snow over the whole screen from where Santa hit it; returns how long until it's all cleared away.
    var onSnowBlast: ((SIMD2<Float>) -> Float?)?

    private func snowBlast(at w: Walker) -> Float? {
        guard WeatherSettings.shared.isChristmas else { return nil }
        return onSnowBlast?(w.pos + [0, 6 * Self.puppetScale * w.size])
    }

    private func splash(at p: SIMD2<Float>, size: Float) {
        guard WeatherSettings.shared.isChristmas else { // no snow to land in: a splash of water in the rain, else just the thud
            guard WeatherSettings.shared.effectiveTheme == .rain else { return }
            Sound.play(.splash, volume: 0.5)
            for _ in 0..<Int(26 * size) {
                bins.released.append(.debris(.rain, at: p + [.random(in: -12...12), 2],
                                             velocity: [.random(in: -160...160), .random(in: 120...300)], size: .random(in: 0.9...1.4)))
            }
            return
        }
        effects.append(Effect(id: newID(), sprite: "interactions_splats/burst_\(Int.random(in: 1...4))", bottom: p - [0, 4],
                              scale: 0.3 * size, life: 0.9, grow: 0.6))
        for _ in 0..<Int(30 * size) {
            bins.released.append(.debris(.snow, at: p + [.random(in: -14...14), .random(in: 2...14)],
                                         velocity: [.random(in: -220...220), .random(in: 140...360)], size: .random(in: 1.5...3.5)))
        }
    }

    private func spray(at p: SIMD2<Float>, toward dir: Float) {
        for _ in 0..<40 {
            bins.released.append(.debris(.snow, at: p + [.random(in: -20...60), 4],
                                         velocity: [dir * .random(in: 40...220), .random(in: 80...240)], size: .random(in: 1.4...3)))
        }
    }

    private func updateEffects(dt: Float) {
        for i in effects.indices {
            effects[i].age += dt
            effects[i].bottom += effects[i].velocity * dt
        }
        effects.removeAll { $0.age > $0.life }
        for i in glass.indices {
            glass[i].age += dt
            glass[i].bottom += glass[i].velocity * dt
        }
        glass.removeAll { $0.age > $0.life }
    }

    // MARK: Drawing

    private func buildSprites() {
        var out: [ActorSprite] = [], figures: [PuppetFrame] = []
        if let v = visit, let h = houses.first(where: { $0.id == v.house }) { out += visitSprites(v, h) }
        out += plowSprites()
        for w in walkers {
            guard case .chatting(let t) = w.state, (Int(t / 1.25) % 2 == 0) == (w.kind == .man), t < Self.chatTime - 0.3 else { continue }
            let dots = 1 + Int(t * 3) % 3
            let k = Self.puppetScale * w.size
            out.append(ActorSprite(id: 800_000 + w.id, sprite: "xmas/speech_\(dots)",
                                   bottom: w.pos + [w.dir * 14 * k, 64 * k], scale: 0.24, flip: w.dir < 0,
                                   host: nil))
        }
        for i in walkers.indices {
            let w = walkers[i]
            if w.cannon != nil { continue } // inside a cannon
            if !w.kind.isPerson { out.append(sprite(for: w)); continue }
            if let d = w.dropped { out.append(d.sprite(id: 900_000 + w.id, scale: Float(RigModel.workShovelLength) * Self.puppetScale / 145)) }
            var frame = puppet(for: w)
            if w.dropped != nil, w.state != .walking { frame.pose.shovel = nil; frame.pose.holdNear = nil; frame.pose.holdFar = nil }
            if let from = w.blendFrom { // ease from what was drawn before
                let duration: Float = w.state == .falling || w.state == .carried ? 0.12 : 0.3
                let u = CGFloat(min(w.blendAge / duration, 1))
                if u < 1 { frame.pose = PuppetPose.blend(from, frame.pose, u * u * (3 - 2 * u)) }
            }
            walkers[i].lastPose = frame.pose
            figures.append(frame)
        }
        puppets = figures
        for e in effects {
            let k = e.age / e.life
            out.append(ActorSprite(id: e.id, sprite: e.sprite, bottom: e.bottom, scale: e.scale * (1 + e.grow * k), alpha: 1 - k * k))
        }
        sprites = out
        glassSprites = glass.map { e in
            ActorSprite(id: e.id, sprite: e.sprite, bottom: e.bottom, scale: e.scale, alpha: min(1, (e.life - e.age) / 2.5))
        }
    }

    /// Nose along the flight path (a quadratic curve a → c → b at `t`), gently: the art already leans a little.
    private func heading(_ a: SIMD2<Float>, _ c: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> Float {
        let d = 2 * (1 - t) * (c - a) + 2 * t * (b - c)
        return min(max(atan2(d.y, max(abs(d.x), 1)), -0.7), 0.7) * 0.85
    }

    private func visitSprites(_ v: Visit, _ h: HouseSpot) -> [ActorSprite] {
        func quad(_ a: SIMD2<Float>, _ c: SIMD2<Float>, _ b: SIMD2<Float>, _ t: Float) -> SIMD2<Float> {
            let u = 1 - t
            return u * u * a + 2 * u * t * c + t * t * b
        }
        let k = h.k
        let sleigh = h.ridge(Visit.sleighU)
        let teamOffset: Float = 52 * k // the flying sprite's sleigh sits left of its centre
        switch v.phase {
        case .flyby(let t):
            // Far off across the night sky — straight across the face of the moon in the wallpaper, a silhouette
            // galloping against it — before it comes down to the house.
            let frame = "reindeer/silhouette_\(Int(t * 9) % 6)"
            if let moon = WallpaperManager.moon(for: .christmas, on: CGSize(width: CGFloat(bounds.x), height: CGFloat(bounds.y))) {
                let c = SIMD2<Float>(Float(moon.center.x), Float(moon.center.y)), r = Float(moon.radius)
                let scale = r * 2.3 / 150 // a little wider than the moon
                let x = -120 + (bounds.x + 240) * t / 6
                let y = c.y + (x - c.x) * 0.16 - abs(x - c.x) * (x - c.x) * 0.00012 + sin(t * 2.4) * 3 // a gentle climb
                return [ActorSprite(id: 1, sprite: frame, bottom: [x, y - 28 * scale], scale: scale,
                                    alpha: min(1, min(t, 6 - t) * 1.5), sky: true)]
            }
            let x = -60 + (bounds.x + 120) * t / 6
            return [ActorSprite(id: 1, sprite: frame, bottom: [x, bounds.y * 0.8 + sin(t * 1.6) * 8],
                                scale: 0.5, alpha: min(1, min(t, 6 - t)) * 0.9, sky: true)]
        case .arriving(let t):
            // Glides down and levels out before it touches the roof; the team points the way it flies.
            let u = min(t / 3.6, 1), e = 1 - (1 - u) * (1 - u)
            let a: SIMD2<Float> = [-220, bounds.y * 0.85], c: SIMD2<Float> = [sleigh.x - 300 * k, sleigh.y + 30 * k], b = sleigh + [teamOffset, 0]
            let p = quad(a, c, b, e)
            return [ActorSprite(id: 2, sprite: t > 2.6 ? "reindeer/arrival_2" : "reindeer/arrival_1", bottom: p, scale: 0.5 * k,
                                rotation: heading(a, c, b, e))]
        case .onRoof:
            var parked = [ActorSprite(id: 3, sprite: "reindeer/sleigh_roof_0", bottom: sleigh, scale: 0.62 * k, host: h.id)]
            for (n, u) in [(0, Visit.sleighU + 0.17), (1, Visit.sleighU + 0.31)] {
                let frame = (Int(clock * 1.3) + n * 3) % 8
                parked.append(ActorSprite(id: 4 + n, sprite: "reindeer/reindeer_idle_\(frame)", bottom: h.ridge(u), scale: 0.5 * k, host: h.id))
            }
            if var santa = roofSanta(v, h) { santa.host = h.id; parked.append(santa) }
            return parked
        case .departing(let t, let empty):
            // Moves off at once (the old ease-in sat still for two seconds, as if Santa were stuck in the sleigh).
            let u = min(t / 4.5, 1), e = 0.35 * u + 0.65 * u * u
            let start = sleigh + [empty ? 90 * k : teamOffset, 0]
            let c = start + [150 * k, 150 * k], end: SIMD2<Float> = [bounds.x + 420, bounds.y * 0.95]
            let p = quad(start, c, end, e)
            return [ActorSprite(id: 2, sprite: empty ? "reindeer/takeoff" : "reindeer/arrival_1", bottom: p,
                                scale: (empty ? 0.3 : 0.5) * k, rotation: heading(start, c, end, e) * min(u * 4, 1))]
        }
    }

    private func puppet(for w: Walker) -> PuppetFrame {
        let c = CGFloat(w.clock)
        let stride = CGFloat(Self.stride)
        var pose: PuppetPose
        var frame = PuppetFrame(id: w.id, style: w.kind == .man ? .man : .woman, origin: w.pos + [0, -1],
                                facing: w.facing, pose: PuppetPose())
        func ease(_ x: Float) -> Float { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        switch w.state {
        case .walking:
            pose = w.pushing ? PuppetMotion.pushing(CGFloat(w.phase), stride: stride) : PuppetMotion.walking(CGFloat(w.phase), stride: stride)
        case .working(let t): pose = PuppetMotion.shovelling(CGFloat(t / Self.shovelTime), clock: c)
        case .resting:
            switch w.idleKind {
            case 1: pose = PuppetMotion.lookingAround(c)
            case 2: pose = PuppetMotion.warmingHands(c)
            default: pose = PuppetMotion.idle(c)
            }
        case .angry: pose = PuppetMotion.angry(c)
        case .carried: pose = PuppetMotion.dangling(c)
        case .falling: pose = PuppetMotion.flailing(c, spin: w.knocked ? -c * 7 : sin(c * 4) * 0.4)
        case .dazed: pose = PuppetMotion.lying(c)
        case .gettingUp(let t): pose = PuppetMotion.gettingUp(CGFloat(t / 0.9), clock: c)
        case .chatting(let t):
            pose = PuppetMotion.idle(c)
            if WeatherSettings.shared.effectiveTheme == .newYear, t < 0.8 { pose.lean += 0.12 * sin(CGFloat(t / 0.8) * .pi) } // leans in to clink
            let talking = (Int(t / 1.25) % 2 == 0) == (w.kind == .man)
            if talking { pose.hip.y += abs(sin(c * 11)) * 0.35; pose.lean = sin(c * 3) * 0.03 } // nods along
        case .entering(let t):
            // Waits while the door swings open, steps into the doorway (a little smaller: it's further away), and
            // is swallowed by the dark inside; the door shuts behind.
            pose = t < 0.3 ? PuppetMotion.idle(c) : PuppetMotion.walking(CGFloat(t * 1.6), stride: stride * 0.4)
            let step = ease((t - 0.3) / 0.35), gone = ease((t - 0.65) / 0.35)
            frame.scale = 1 - 0.15 * step - 0.13 * gone
            frame.origin.y += 1.6 * step + 1.2 * gone
            frame.alpha = 1 - gone
            if t > 0.65 { frame.doorway = w.house }
        case .inside:
            pose = PuppetMotion.waving(c)
            frame.inside = w.house; frame.facing = 1
        case .exiting(let t):
            // In the doorway it steps in place (short steps); outside, the feet follow the body exactly.
            pose = t < 0.65 ? PuppetMotion.walking(CGFloat(t * 1.2), stride: stride * 0.4) : PuppetMotion.walking(CGFloat(w.phase), stride: stride)
            let appear = ease((t - 0.3) / 0.35), out = ease((t - 0.65) / 0.3)
            let grow: Float = 0.13 * appear + 0.15 * out
            frame.scale = 0.72 + grow
            let rise: Float = 2.8 - 1.2 * appear - 1.6 * out
            frame.origin.y += rise
            frame.alpha = t < 0.3 ? 0 : 1
            if t < 0.65 { frame.doorway = w.house }
        default: pose = PuppetMotion.idle(c)
        }
        if case .walking = w.state, w.pushing, w.load > 0.5 { pose.load = 1 } // the plowed heap rides on the blade
        pose.loadSize = CGFloat(min(max(0.55 + w.load / 22, 0.55), 1.5))
        if w.state == .falling || w.state == .carried { // the drawing turns about its middle
            pose = w.state == .falling && w.knocked ? PuppetMotion.flailing(c, spin: CGFloat(w.tilt)) : PuppetMotion.dangling(c)
            pose.body = CGFloat(w.tilt)
            pose.spriteOffset = CGPoint(x: 0, y: 22)
        }
        if case .landing(let t) = w.state { pose = PuppetMotion.landing(CGFloat(t / 0.35), clock: c) }
        pose.scarf += CGFloat(w.scarf)
        pose.pompom += CGFloat(w.pom)
        frame.origin += w.drawOffset
        frame.surface = w.state == .falling || w.state == .carried ? nil : w.support?.id
        pose.blink = w.blink > 0 ? 1 : 0
        if case .dazed = w.state { pose.blink = 1 } // seeing stars
        frame.pose = pose
        frame.scale *= w.size
        return frame
    }

    /// How far each house's door stands open (0 shut … 1 wide), for the world to draw.
    var doors: [UUID: Float] {
        var out: [UUID: Float] = [:]
        for w in walkers {
            guard let house = w.house else { continue }
            let t: Float
            switch w.state {
            case .entering(let x), .exiting(let x): t = x
            default: continue
            }
            let open = t < 0.3 ? t / 0.3 : t < 1.0 ? 1 : max(0, 1 - (t - 1.0) / 0.3)
            out[house] = max(out[house] ?? 0, open)
        }
        return out
    }

    private func hit(_ w: Walker, _ p: SIMD2<Float>) -> Bool {
        if w.cannon != nil { return false }
        guard w.kind.isPerson else { return sprite(for: w).contains(p) }
        let d = p - w.pos
        let k = Self.puppetScale * w.size
        // Hidden behind a window in front of what it stands on: the click belongs to that window.
        if let sup = w.support, sup.id != .floor, let s = bins.surfaces[sup.id], let b = s.bin(at: w.pos.x), !s.visible[b] {
            return false
        }
        if case .dazed = w.state { return abs(d.x) < 36 * k && d.y > -4 && d.y < 26 * k }
        switch w.state { case .entering, .inside, .exiting: return false; default: break }
        return abs(d.x) < 16 * k && d.y > -4 && d.y < 62 * k
    }

    private func sprite(for w: Walker) -> ActorSprite {
        let flip = w.dir < 0
        let bob = w.state == .walking ? abs(sin(w.clock * 9)) * 2 : 0
        let wobble = w.state == .walking ? sin(w.clock * 9) * 0.04 : 0
        let name: String, scale: Float
        var rotation = wobble
        switch w.kind {
        case .man, .woman:
            let who = w.kind == .man ? "man" : "woman"
            scale = 0.27
            switch w.state {
            case .working(let t): name = "npcs_props/\(who)_shovel_\(t < 0.5 ? 1 : t < 0.9 ? 2 : t < 1.3 ? 3 : 0)"
            case .angry: name = "interactions_splats/\(who)_angry"
            case .carried: name = "interactions_splats/\(who)_stumble"
            case .falling: name = "interactions_splats/\(who)_\(w.knocked ? "fall" : "stumble")"; rotation = 0
            case .dazed: name = w.kind == .man ? "interactions_splats/man_splat" : "interactions_splats/woman_fall"
            default: name = "npcs_props/\(who)_shovel_0"
            }
        case .santa:
            scale = 0.27
            switch w.state {
            case .walking:
                name = w.carrying ? "santa/santa_carry_\(Int(w.clock * 6) % 4)" : "santa/santa_walk_\(Int(w.clock * 4) % 2)"
            case .waving: name = "santa/santa_ready"
            case .settingSack: name = "santa/santa_set_sack"
            case .carried: name = "santa/santa_jump"
            case .falling: name = "interactions_splats/santa_fall"; rotation = sin(w.clock * 12) * 0.3
            case .dazed: name = "interactions_splats/santa_snowbank"
            default: name = "santa/santa_walk_0"
            }
            if w.shotFrom != nil, w.state == .falling { rotation = w.tilt } // shot out of a cannon: tumbling
        case .reindeer: // the placed reindeer's own picture, looking about; it tumbles through the air
            scale = 1
            name = "reindeer/reindeer_idle_\(Int(w.clock * 5) % 8)"
            rotation = w.state == .falling ? w.tilt : w.state == .carried ? sin(w.clock * 7) * 0.12 : 0
            if case .dazed = w.state { rotation = 0.5 * w.dir }
            return ActorSprite(id: w.id, sprite: name, bottom: w.pos, scale: scale * w.size, flip: flip, rotation: rotation)
        }
        return ActorSprite(id: w.id, sprite: name, bottom: w.pos + [0, bob - 3], scale: scale * w.size, flip: flip, rotation: rotation)
    }

    // MARK: Mouse

    func wantsMouse(at p: SIMD2<Float>) -> Bool {
        guard WeatherSettings.shared.hasWorld else { return false }
        return grab != nil || visit?.pullStart != nil || walkers.contains { hit($0, p) } || roofSantaHit(p) || prop(at: p) != nil
            || animal(at: p) != nil
    }

    private func roofSantaHit(_ p: SIMD2<Float>) -> Bool {
        guard let v = visit, let h = houses.first(where: { $0.id == v.house }), let santa = roofSanta(v, h) else { return false }
        if case .stuck = v.step { // his legs are small: a generous grip round them (and the top of the chimney)
            let size = santa.size, c = santa.bottom + [0, size.y / 2]
            return abs(p.x - c.x) < size.x / 2 + 14 && p.y > santa.bottom.y - 12 && p.y < c.y + size.y / 2 + 16
        }
        return santa.contains(p)
    }

    /// Returns whether a character took the click. A triple click on someone takes them off the desktop.
    func mouseDown(at p: SIMD2<Float>, time: TimeInterval, clicks: Int = 1) -> Bool {
        if clicks >= 3, let w = walkers.last(where: { hit($0, p) }) {
            grab = nil
            walkers.removeAll { $0.id == w.id }
            if let person = w.person ?? w.animal { ThemeStore.shared.removeObject(person) } // placed in Theme Studio: gone from the scene too
            Sound.play(.swoosh, volume: 0.4)
            return true
        }
        if roofSantaHit(p), var v = visit, case .stuck = v.step { // grabbed him by the legs
            v.pullStart = p
            v.pull = 0
            visit = v
            Sound.play(.grunt, volume: 0.5)
            return true
        }
        if roofSantaHit(p), var v = visit, let h = houses.first(where: { $0.id == v.house }) { // knock him off the roof
            knockSantaOffRoof(&v, h, from: p)
            visit = v
            return true
        }
        if walkers.last(where: { hit($0, p) }) == nil, let a = animal(at: p) { // a reindeer: off its spot, into the hand
            if clicks >= 3 { ThemeStore.shared.removeObject(a.id); Sound.play(.swoosh, volume: 0.4); return true }
            let w = free(a)
            grab = (w.id, w.pos - p, p, false)
            lastDrag = (p, time)
            dragVelocity = .zero
            return true
        }
        guard let w = walkers.last(where: { hit($0, p) }) else {
            guard let spot = prop(at: p) else { return false }
            if clicks >= 3 { ThemeStore.shared.removeObject(spot.id); Sound.play(.swoosh, volume: 0.4) } // triple click: gone
            else if clicks == 1 { onProp?(spot, p) }
            return true
        }
        grab = (w.id, w.pos - p, p, false)
        lastDrag = (p, time)
        dragVelocity = .zero
        return true
    }

    var isGrabbing: Bool { grab != nil }

    func mouseDragged(to p: SIMD2<Float>, time: TimeInterval) {
        if var v = visit, let start = v.pullStart, let h = houses.first(where: { $0.id == v.house }) {
            v.pull = max(0, p.y - start.y)
            visit = v
            if v.pull > 30 * h.k { popOutOfChimney(h, at: p, time: time) } // out he comes, still held by the legs
            return
        }
        guard var g = grab, let i = walkers.firstIndex(where: { $0.id == g.id }) else { return }
        if let last = lastDrag, time > last.time { dragVelocity = (p - last.pos) / Float(time - last.time) }
        lastDrag = (p, time)
        if !g.moved, length(p - g.start) > 4 {
            g.moved = true
            walkers[i].state = .carried
            walkers[i].support = nil
        }
        if g.moved {
            if !walkers[i].kind.isPerson { walkers[i].pos = p + g.offset; walkers[i].hover = false } else { walkers[i].pin = p + [0, -6] } // held by the jacket
        }
        grab = g
    }

    /// Pulled free: a puff of soot and snow, and Santa is out, dangling from the pointer by his legs.
    private func popOutOfChimney(_ h: HouseSpot, at p: SIMD2<Float>, time: TimeInterval) {
        guard var v = visit else { return }
        chimneyPuff(h)
        Sound.play(.pop, volume: 0.8)
        var santa = Walker(id: newID(), kind: .santa)
        santa.visitor = true
        santa.state = .carried
        santa.pos = p + [0, -46 * h.k]
        santa.fallTop = santa.pos.y
        walkers.append(santa)
        grab = (santa.id, santa.pos - p, p, true)
        lastDrag = (p, time)
        dragVelocity = .zero
        v.pullStart = nil
        v.pull = 0
        v.knockedOff = true // the sleigh gives up on him
        visit = v
        // Pulled out of the chimney: that's the easter egg found, there and then (he's still in your hand).
        Sound.play(.unlock, volume: 0.8)
        announceUnlock()
    }

    func mouseUp(at p: SIMD2<Float>, time: TimeInterval) {
        if var v = visit, v.pullStart != nil { // let go too soon: he slides back in
            v.pullStart = nil
            v.pull = 0
            visit = v
            return
        }
        guard let g = grab, let i = walkers.firstIndex(where: { $0.id == g.id }) else { grab = nil; return }
        grab = nil
        var w = walkers[i]
        defer { walkers[i] = w }
        if g.moved { // dropped: falls onto whatever is below
            let v = (lastDrag.map { time - $0.time < 0.08 } ?? false) ? dragVelocity * 0.95 : .zero // thrown at the hand's speed
            w.state = .falling
            w.vel = v
            w.pin = nil // the body keeps the speed it was swung at
            w.fallTop = w.pos.y
            w.hover = false
            if w.visitor { w.knocked = true; w.groundOnly = true } // Santa, just pulled out: all the way down
            return
        }
        if w.kind == .reindeer { // a click: it nods and stays where it is
            if w.state == .carried { w.state = .walking }
            Sound.play(.sleighBells, volume: 0.35, minGap: 1)
            return
        }
        // A click: shovellers get cross, a quick second click knocks them off their ledge. Santa just topples.
        let double = time - w.lastClick < 0.4
        w.lastClick = time
        if w.kind == .santa && w.visitor || double {
            w.knocked = true
            w.dir = p.x < w.pos.x ? 1 : -1
            startFalling(&w, push: [w.dir * 70, 160])
        } else if w.kind == .santa {
            w.state = .waving(1.4)
        } else {
            w.state = .angry(1.6)
            Sound.play(.grunt, volume: 0.6)
            w.dir = p.x < w.pos.x ? -1 : 1 // turns to face you
        }
    }

    // MARK: Santa's spot

    private func saveSpot(of support: Support) {
        guard let s = bins.surfaces[support.id] else { return }
        let tracker = WindowTracker.shared
        let name: String
        switch support.id {
        case .dock: name = "dock"
        case .floor: name = "floor"
        case .window(let id):
            guard let w = tracker.windows.first(where: { $0.id == id }) else { return }
            name = w.isWidget ? "widget|\(w.title)" : "window|\(w.owner)"
        case .island(let id): name = "island|\(id.uuidString)"
        }
        WeatherSettings.shared.santaSpot = SantaSpot(surface: name, fraction: support.dx / max(s.width, 1), screen: screenName)
    }

    private func resolve(_ spot: SantaSpot) -> (SurfaceID, Float)? {
        let parts = spot.surface.split(separator: "|", maxSplits: 1).map(String.init)
        let id: SurfaceID?
        switch parts.first {
        case "dock": id = .dock
        case "floor": id = .floor
        case "window": id = WindowTracker.shared.windows.first { !$0.isWidget && $0.owner == parts.last }.map { .window($0.id) }
        case "widget": id = WindowTracker.shared.windows.first { $0.isWidget && $0.title == parts.last }.map { .window($0.id) }
        case "island": id = parts.last.flatMap(UUID.init(uuidString:)).map { .island($0) }
        default: id = nil
        }
        guard let id, let s = bins.surfaces[id], s.present else { return nil }
        return (id, spot.fraction * s.width)
    }

    private func fallback() -> (SurfaceID, Float)? {
        if let s = bins.surfaces[.dock], s.present { return (.dock, s.width / 2) }
        return bins.surfaces[.floor].map { (.floor, $0.width / 2) }
    }
}
