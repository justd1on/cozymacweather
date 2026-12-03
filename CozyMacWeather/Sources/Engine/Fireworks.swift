import Foundation
import simd

/// New Year's Eve fireworks over the desktop: rockets go up from below the screen (or from a box of fireworks
/// someone put out), burst into sparks that fall under gravity, slow in the air and fade. Now and then one goes up on
/// its own; nearer midnight (by the Mac's clock) more of them, and at midnight a big finale after a ten-second
/// countdown. Drawn as light in the weather layer.
final class Fireworks {
    private struct Rocket {
        var pos: SIMD2<Float>, vel: SIMD2<Float>
        var color: Float
        var shape: Shape
        var big: Bool
        var trail: Float = 0
        var scale: Float = 1      // a small star from a roman candle or a battery: a small burst
        var wobble: Float = 0     // a whistler snakes its way up
        var age: Float = 0
        var second: Bool = false  // Big Bang: bursts again a moment later
    }

    /// A spray of sparks shooting up from the ground for a while (a fountain), or the fizz of a burning fuse.
    private struct Emitter {
        var at: SIMD2<Float>
        var left: Float
        var rate: Float
        var speed: ClosedRange<Float>
        var spread: Float
        var color: Float
    }
    private var emitters: [Emitter] = []
    private var pending: [(delay: Float, run: () -> Void)] = []

    enum Shape: CaseIterable { case peony, ring, willow, crackle, heart }

    private struct Spark {
        var pos: SIMD2<Float>, vel: SIMD2<Float>
        var life: Float, total: Float
        var color: Float
        var size: Float
        var drag: Float
        var gravity: Float
        var twinkle: Bool
    }

    private var rockets: [Rocket] = []
    private var sparks: [Spark] = []
    private var untilNext: Float = 4
    private var finaleUntil: Date?
    private static let maxSparks = 9000
    /// How long the midnight show goes on (the sky never goes quiet in it), and the salvos' own timer.
    static let finaleLength: TimeInterval = 300
    private var untilSalvo: Float = 0

    /// Sounds the layer asks for (the caller plays them, so several displays don't all play them at once).
    var onSound: ((Sound.Effect, Float) -> Void)?
    /// Called once as midnight strikes (the theme then sets off every firework placed on the desktop).
    var onMidnight: (() -> Void)?
    /// Where the midnight show bursts: behind "Happy new year" in the middle of the screen (nil: anywhere).
    var focus: SIMD2<Float>?
    /// The finale's own rockets: off when the user has put fireworks out (theirs are the show).
    var autoFinale = true
    /// The display's size (kept by `update`), for placing the focus.
    private(set) var focusBounds: SIMD2<Float> = [1440, 900]

    /// A point somewhere behind the greeting (or nil when there's no focus).
    func nearFocus() -> SIMD2<Float>? {
        focus.map { $0 + [.random(in: -340...340), .random(in: -110...150)] }
    }
    /// Where the user celebrates: midnight is midnight in this time zone (set from the settings).
    nonisolated(unsafe) static var timeZone: TimeZone = .current
    /// The big countdown text ("10" … "1", then "Happy New Year!"), nil when there's nothing to show.
    private(set) var banner: String?

    var isBusy: Bool { !rockets.isEmpty || !sparks.isEmpty || !emitters.isEmpty || !pending.isEmpty }

    /// A rocket from `from` (display-local points) up into the sky. `peak`: how high it bursts (default: somewhere
    /// in the upper half); `color`: 0…1 along the party colours; `scale`: burst size; `whistle`: it screams and
    /// snakes on the way up; `double`: bursts twice; `angle`: leaning off the vertical (radians).
    func launch(from: SIMD2<Float>, bounds: SIMD2<Float>, big: Bool = false, shape: Shape? = nil, color: Float? = nil,
                peak: Float? = nil, scale: Float = 1, whistle: Bool = false, double: Bool = false, angle: Float = 0, sound: Bool = true,
                target: SIMD2<Float>? = nil) {
        let top = target?.y ?? peak ?? bounds.y * Float.random(in: big ? 0.55...0.8 : 0.45...0.78)
        let rise = max(top - from.y, 60)
        let vy = (2 * 300 * rise).squareRoot() // reaches its peak with gravity 300 pt/s²
        var drift = angle != 0 ? vy * tan(angle) : (bounds.x * 0.5 - from.x) * 0.08 + .random(in: -40...40)
        if let target { // aimed: it bursts right there (the air slows it sideways a little: allowed for)
            let flight = vy / 300
            drift = (target.x - from.x) / max(flight * (1 - 0.15 * flight), 0.2)
        }
        rockets.append(Rocket(pos: from, vel: [drift, vy], color: color ?? .random(in: 0...1),
                              shape: shape ?? [Shape.peony, .peony, .ring, .willow, .crackle].randomElement()!, big: big,
                              scale: scale, wobble: whistle ? 1 : 0, second: double))
        if sound { onSound?(whistle ? .whistle : .fireworkLaunch, big ? 0.6 : scale < 1 ? 0.25 : 0.4) }
    }

    /// Sparks spraying up from `at` for `seconds` (a fountain; small and short, the fizz of a fuse).
    func fountain(at: SIMD2<Float>, seconds: Float, rate: Float = 160, speed: ClosedRange<Float> = 180...320, spread: Float = 0.35, color: Float = 0.05) {
        emitters.append(Emitter(at: at, left: seconds, rate: rate, speed: speed, spread: spread, color: color))
    }

    /// A firecracker going off at `at`: a white-hot flash of sparks and a bang.
    func bang(at: SIMD2<Float>, size: Float = 1, sound: Bool = true) {
        for _ in 0..<Int(46 * size) where sparks.count < Self.maxSparks {
            let a = Float.random(in: 0...(2 * .pi)), v = Float.random(in: 90...260) * size
            sparks.append(Spark(pos: at, vel: [cos(a) * v, sin(a) * v], life: .random(in: 0.18...0.4), total: 0.4,
                                color: Float.random(in: 0...1) < 0.7 ? 0.05 : 0.15, size: .random(in: 2.4...4.2) * size, drag: 4, gravity: 60, twinkle: false))
        }
        if sound { onSound?(.firecracker, min(0.5 + 0.3 * size, 1)) }
    }

    /// Runs `run` after `delay` seconds of the show (stays in step with pausing, unlike a timer).
    func after(_ delay: Float, _ run: @escaping () -> Void) { pending.append((delay, run)) }

    /// `enabled`: the New Year theme is on. `bounds`: the display size. `primary`: this display plays the sounds.
    func update(dt: Float, enabled: Bool, bounds: SIMD2<Float>, now: Date = Date()) {
        focusBounds = bounds
        if enabled { schedule(dt: dt, bounds: bounds, now: now) } else { banner = nil }
        for i in pending.indices.reversed() {
            pending[i].delay -= dt
            if pending[i].delay <= 0 { let run = pending[i].run; pending.remove(at: i); run() }
        }
        for i in emitters.indices {
            var e = emitters[i]
            let n = Int(e.rate * dt + Float.random(in: 0...1))
            for _ in 0..<n where sparks.count < Self.maxSparks {
                let a = Float.pi / 2 + Float.random(in: -e.spread...e.spread), v = Float.random(in: e.speed)
                sparks.append(Spark(pos: e.at, vel: [cos(a) * v, sin(a) * v], life: Float.random(in: 0.6...1.1) * min(v / 250, 1.2), total: 1.1,
                                    color: Float.random(in: 0...1) < 0.75 ? e.color : 0.15, size: .random(in: 2...3.4), drag: 1.2, gravity: 320, twinkle: true))
            }
            e.left -= dt
            emitters[i] = e
        }
        emitters.removeAll { $0.left <= 0 }
        for i in rockets.indices.reversed() {
            var r = rockets[i]
            r.vel.y -= 300 * dt
            r.vel.x *= 1 - min(dt * 0.3, 1)
            r.age += dt
            r.pos += r.vel * dt
            if r.wobble > 0 { r.pos.x += sin(r.age * 22) * 90 * dt } // the whistler snakes as it screams
            r.trail -= dt
            if r.trail <= 0 { // a sputter of gold behind it
                r.trail = 0.012
                sparks.append(Spark(pos: r.pos, vel: [.random(in: -18...18), .random(in: -50 ... -10)], life: 0.5, total: 0.5,
                                    color: 0.05, size: 3, drag: 2, gravity: 60, twinkle: true))
            }
            if r.vel.y < 40 {
                burst(r)
                if r.second { // Big Bang: a second, bigger flower out of the first
                    var again = r; again.second = false; again.color = fmodf(r.color + 0.5, 1); again.big = true
                    after(0.45) { [weak self] in self?.burst(again) }
                }
                rockets.remove(at: i)
            } else { rockets[i] = r }
        }
        for i in sparks.indices {
            var s = sparks[i]
            s.vel *= 1 - min(s.drag * dt, 1)
            s.vel.y -= s.gravity * dt
            s.pos += s.vel * dt
            s.life -= dt
            sparks[i] = s
        }
        sparks.removeAll { $0.life <= 0 }
    }

    private func burst(_ r: Rocket) {
        #if DEBUG
        if CommandLine.arguments.contains("--log-bursts") {
            FileHandle.standardError.write(String(format: "burst %.0f,%.0f focus %@ bounds %.0fx%.0f\n", r.pos.x, r.pos.y,
                                                  focus.map { String(format: "%.0f,%.0f", $0.x, $0.y) } ?? "-", focusBounds.x, focusBounds.y).data(using: .utf8)!)
        }
        #endif
        let k: Float = (r.big ? 1.5 : 1) * r.scale
        let count = Int(Float.random(in: 110...160) * max(k, 0.45))
        let speed = Float.random(in: 230...330) * k
        let color = r.color, second = fmodf(r.color + 0.43, 1)
        onSound?(r.big ? .fireworkBoomBig : .fireworkBoom, r.big ? 0.9 : r.scale < 1 ? 0.35 : 0.6)
        func add(_ v: SIMD2<Float>, life: Float, color: Float, size: Float = 4.6, drag: Float = 1.5, gravity: Float = 110, twinkle: Bool = false) {
            guard sparks.count < Self.maxSparks else { return }
            sparks.append(Spark(pos: r.pos, vel: v, life: life, total: life, color: color, size: size, drag: drag, gravity: gravity, twinkle: twinkle))
        }
        switch r.shape {
        case .peony:
            for i in 0..<count {
                let a = Float(i) / Float(count) * 2 * .pi + .random(in: -0.05...0.05)
                let v = SIMD2(cos(a), sin(a)) * speed * Float.random(in: 0.75...1.05)
                add(v, life: .random(in: 1.3...2.0), color: i % 4 == 0 ? second : color)
            }
        case .ring:
            for i in 0..<count {
                let a = Float(i) / Float(count) * 2 * .pi
                add(SIMD2(cos(a), sin(a) * 0.55) * speed, life: .random(in: 1.4...1.9), color: color, size: 5)
            }
        case .willow: // long golden strands drooping down
            for _ in 0..<count {
                let a = Float.random(in: 0...(2 * .pi))
                add(SIMD2(cos(a), sin(a)) * speed * Float.random(in: 0.5...0.9), life: .random(in: 2.4...3.2), color: 0.05,
                    size: 3.8, drag: 2.2, gravity: 70, twinkle: true)
            }
        case .crackle:
            for _ in 0..<count {
                let a = Float.random(in: 0...(2 * .pi))
                add(SIMD2(cos(a), sin(a)) * speed * Float.random(in: 0.3...1.0), life: .random(in: 1.0...1.8), color: 0.2,
                    size: 3.4, twinkle: true)
            }
            onSound?(.fireworkCrackle, 0.5)
        case .heart:
            for i in 0..<count {
                let t = Float(i) / Float(count) * 2 * .pi
                let x = 16 * pow(sin(t), 3), y = 13 * cos(t) - 5 * cos(2 * t) - 2 * cos(3 * t) - cos(4 * t)
                add(SIMD2(x, y) / 16 * speed, life: .random(in: 1.5...2.0), color: 0.75, size: 5)
            }
        }
    }

    // MARK: Show

    private func schedule(dt: Float, bounds: SIMD2<Float>, now: Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.timeZone
        let midnight = Self.nextMidnight(after: now, calendar: calendar)
        let toMidnight = midnight.timeIntervalSince(now)
        let lastMidnight = midnight.addingTimeInterval(-86400)
        let sinceMidnight = now.timeIntervalSince(lastMidnight)
        // New Year: the night of 31 December (or any night while testing with `--finale-in`).
        let newYearsNight = Self.testMidnight != nil || calendar.component(.month, from: midnight) == 1 && calendar.component(.day, from: midnight) == 1
        let justAfter = Self.testMidnight == nil && calendar.component(.month, from: now) == 1 && calendar.component(.day, from: now) == 1

        if newYearsNight, toMidnight <= 10.5, toMidnight > 0 {
            banner = "\(Int(toMidnight.rounded(.up)))"
        } else if (justAfter || Self.testMidnight != nil), sinceMidnight < 8 {
            if banner != "Happy New Year!" { onSound?(.partyHorn, 0.7) }
            banner = "Happy New Year!"
        } else {
            banner = nil
        }
        let finale = (justAfter || Self.testMidnight != nil) && sinceMidnight < Self.finaleLength
        if finale, finaleUntil == nil {
            finaleUntil = now.addingTimeInterval(Self.finaleLength - sinceMidnight)
            if sinceMidnight < 5 { // just struck: every firework put out goes off, and the whole sky with it
                onMidnight?()
                openingBarrage(bounds: bounds)
            }
        }
        if let until = finaleUntil, now > until { finaleUntil = nil }

        if let until = finaleUntil, autoFinale {
            finaleShow(dt: dt, bounds: bounds, left: Float(until.timeIntervalSince(now)))
            return
        }
        untilNext -= dt
        guard untilNext <= 0 else { return }
        let from = SIMD2<Float>(.random(in: bounds.x * 0.1...bounds.x * 0.9), -10)
        if finaleUntil != nil {
            untilNext = 1
        } else {
            launch(from: from, bounds: bounds)
            // Calm in the evening, busier in the last hour before midnight.
            let busy: Float = newYearsNight && toMidnight < 3600 ? 0.4 : 1
            untilNext = .random(in: 5...12) * busy
        }
    }

    // MARK: Midnight show

    /// Anywhere in the sky: across the whole width, from just above the middle up to near the menu bar.
    private func skySpot(_ bounds: SIMD2<Float>, low: Float = 0.4, high: Float = 0.9) -> SIMD2<Float> {
        [.random(in: bounds.x * 0.04...bounds.x * 0.96), .random(in: bounds.y * low...bounds.y * high)]
    }
    private func ground(_ bounds: SIMD2<Float>) -> SIMD2<Float> { [.random(in: bounds.x * 0.03...bounds.x * 0.97), -10] }

    /// The first seconds after midnight: the whole sky goes up at once.
    private func openingBarrage(bounds: SIMD2<Float>) {
        for i in 0..<18 {
            after(Float(i) * 0.09) { [weak self] in
                guard let self else { return }
                self.launch(from: self.ground(bounds), bounds: bounds, big: i % 3 == 0, sound: i % 3 == 0, target: self.skySpot(bounds, low: 0.5))
            }
        }
    }

    /// The finale, like the biggest New Year show over a city: rockets going up all the time all over the sky, and
    /// every second or two a salvo — a fan, a wall across the screen, big double bangs, a carpet of crackles.
    /// It only thins out in its last 40 seconds.
    private func finaleShow(dt: Float, bounds: SIMD2<Float>, left: Float) {
        let pace = max(min(left / 40, 1), 0.25) // 1 for most of it, easing off at the very end
        untilNext -= dt
        while untilNext <= 0 {
            let shape: Shape? = Float.random(in: 0...1) < 0.06 ? .heart : nil
            launch(from: ground(bounds), bounds: bounds, big: .random(in: 0...1) < 0.35, shape: shape,
                   whistle: .random(in: 0...1) < 0.08, double: .random(in: 0...1) < 0.1, sound: .random(in: 0...1) < 0.4,
                   target: Float.random(in: 0...1) < 0.2 ? nearFocus() ?? skySpot(bounds) : skySpot(bounds))
            untilNext += .random(in: 0.08...0.22) / pace
        }
        untilSalvo -= dt
        guard untilSalvo <= 0 else { return }
        untilSalvo = .random(in: 1.1...2.4) / pace
        let color = Float.random(in: 0...1)
        switch Int.random(in: 0..<4) {
        case 0: // a fan: one spot, rockets leaning out like fingers
            let from = ground(bounds), n = Int.random(in: 5...7)
            for k in 0..<n {
                let angle = (Float(k) / Float(n - 1) - 0.5) * 0.9
                after(Float(k) * 0.05) { [weak self] in
                    self?.launch(from: from, bounds: bounds, color: color, peak: bounds.y * .random(in: 0.55...0.75), scale: 0.8,
                                 angle: angle, sound: k == 0)
                }
            }
        case 1: // a wall: the same burst all along the screen, left to right
            let n = Int.random(in: 6...9), shape = Shape.allCases.filter { $0 != .heart }.randomElement()!
            let height = Float.random(in: 0.55...0.8)
            for k in 0..<n {
                let x = bounds.x * (0.06 + 0.88 * Float(k) / Float(n - 1))
                after(Float(k) * 0.07) { [weak self] in
                    self?.launch(from: [x, -10], bounds: bounds, shape: shape, color: color, sound: k % 3 == 0,
                                 target: [x, bounds.y * height])
                }
            }
        case 2: // big double bangs high up
            for k in 0..<Int.random(in: 2...3) {
                after(Float(k) * 0.25) { [weak self] in
                    guard let self else { return }
                    self.launch(from: self.ground(bounds), bounds: bounds, big: true, double: true, target: self.skySpot(bounds, low: 0.6))
                }
            }
        default: // a carpet of small crackling stars, low over the screen
            for k in 0..<Int.random(in: 8...12) {
                after(Float(k) * 0.06) { [weak self] in
                    guard let self else { return }
                    self.launch(from: self.ground(bounds), bounds: bounds, shape: .crackle, scale: 0.6, sound: k % 4 == 0,
                                target: self.skySpot(bounds, low: 0.3, high: 0.6))
                }
            }
        }
    }

    /// A pretend midnight (Theme Studio's "Test Midnight", or the dev aid `--finale-in <seconds>`): the countdown,
    /// the finale and the gifts all happen at this moment instead. nil: the real New Year.
    nonisolated(unsafe) static var testMidnight: Date? = {
        #if !DEBUG
        return nil
        #else
        guard let i = CommandLine.arguments.firstIndex(of: "--finale-in"), i + 1 < CommandLine.arguments.count,
              let s = Double(CommandLine.arguments[i + 1]) else { return nil }
        return Date().addingTimeInterval(s)
        #endif
    }()

    /// The coming New Year where the user celebrates (or the pretend one).
    static func nextNewYear(after now: Date) -> Date {
        if let test = testMidnight, test > now { return test }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let year = calendar.component(.year, from: now)
        return calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? now
    }

    /// The New Year that has just been (or the pretend one, once it's passed).
    static func lastNewYear(before now: Date) -> Date {
        if let test = testMidnight, test <= now { return test }
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        return calendar.date(from: DateComponents(year: calendar.component(.year, from: now), month: 1, day: 1)) ?? now
    }

    /// Stops the show right away (the test is over): no more finale, no banner; what's in the air burns out.
    func endShow() {
        finaleUntil = nil
        autoFinale = true
        banner = nil
        pending.removeAll()
        untilNext = 6
    }

    private static func nextMidnight(after now: Date, calendar: Calendar) -> Date {
        if let test = testMidnight { return test > now ? test : test.addingTimeInterval(86400) }
        return calendar.nextDate(after: now, matching: DateComponents(hour: 0, minute: 0, second: 0), matchingPolicy: .nextTime) ?? now
    }

    // MARK: Drawing

    func write(into out: UnsafeMutablePointer<Instance>, at start: Int, capacity: Int) -> Int {
        var n = start
        for r in rockets where n < capacity {
            out[n] = Instance(a: [r.pos.x, r.pos.y, 5 * max(r.scale, 0.6), 0], b: [1, 1, r.scale < 1 ? r.color : 0.08, Instance.spark]); n += 1
        }
        for s in sparks where n < capacity {
            let u = s.life / s.total
            var alpha = min(u * 1.6, 1)
            if s.twinkle { alpha *= 0.55 + 0.45 * sin(s.life * 40 + s.pos.x) }
            out[n] = Instance(a: [s.pos.x, s.pos.y, s.size * (0.6 + 0.4 * u), 0], b: [1, alpha, s.color, Instance.spark]); n += 1
        }
        return n
    }
}
