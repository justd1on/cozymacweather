import AppKit
import QuartzCore
import simd

enum SurfaceID: Hashable {
    case floor, dock, window(CGWindowID), island(UUID)
}

/// A 1D height map along one horizontal edge (window top, Dock top or screen bottom), in display-local points.
struct Surface {
    static let binWidth: Float = 4

    var origin: SIMD2<Float>          // left end of the edge
    var slope: Float = 0              // rise per point to the right (a flying island's top is tilted)
    /// A window top right under the menu bar: there is no room above it, so the snow on its frame shows hanging
    /// over the edge instead of piling up behind the menu bar.
    var hangs = false
    /// The owner's rounded corners (window, widget, Dock): the surface curves down at both ends, and snow that
    /// piles up there slides over the edge and falls.
    var corner: Float = 0
    /// How much each caught flake adds: window tops and widgets fill up faster than the long ground.
    var catchRate: Float = 1
    var sides: SIMD2<Float>           // x of the owner's vertical sides, where runoff drips down
    var snow: [Float]
    var water: [Float]
    /// How settled the snow in each bin is: 0 loose (just fallen, thrown or shoved aside) … 1 settled. Settled snow
    /// holds together and keeps steep walls — a track cut into it stays; loose snow slumps to its angle of repose
    /// and rounds off. Loose snow settles within a few seconds.
    var packed: [Float] = []
    var visible: [Bool]               // false where a window in front covers the edge
    var maxHeight: Float
    let collectsWater: Bool
    var present = true
    var hiddenSince: CFTimeInterval = 0
    var keepForGood = false // hidden by a Space switch: keeps its drift until it's back
    var lastVelocity: SIMD2<Float> = .zero
    var reversals: [CFTimeInterval] = []
    var spill: Float = 0
    var overflow: SIMD2<Float> = .zero // snow that slid off the left / right corner, waiting to fall
    var spillBank: SIMD2<Float> = .zero
    var dropBank: SIMD2<Float> = .zero // snow at the left / right edge, about to topple over in a lump
    var lastMove: CFTimeInterval = 0
    var slipSpeed: Float = 0 // the drift sliding along the top, relative to the window (pt/s)
    var accel: SIMD2<Float> = .zero, accelLeft: Float = 0, carry: SIMD2<Float> = .zero // the window's latest push
    var drips: SIMD2<Float> = .zero   // runoff waiting at the left / right corner

    init(maxHeight: Float, collectsWater: Bool) {
        (origin, sides, snow, water, visible) = (.zero, .zero, [], [], [])
        self.maxHeight = maxHeight
        self.collectsWater = collectsWater
    }

    var width: Float { Float(snow.count) * Self.binWidth }

    func x(_ i: Int) -> Float { origin.x + (Float(i) + 0.5) * Self.binWidth }

    /// Height of the bare surface (under the snow) at bin `i` / at `x`.
    func base(_ i: Int) -> Float { base(at: x(i)) }
    func base(at x: Float) -> Float {
        let u = x - origin.x
        return origin.y + slope * u - drop(min(u, width - u))
    }

    /// How far a rounded corner falls away at `u` points from the end (a quarter circle of radius `corner`).
    func drop(_ u: Float) -> Float {
        guard corner > 0, u < corner else { return 0 }
        let d = corner - max(u, 0)
        return corner - (corner * corner - d * d).squareRoot()
    }

    /// Bins on a rounded corner and how steep they are there (rise over run, 0 on the flat top).
    func steepness(_ i: Int) -> Float {
        let u = min(x(i) - origin.x, origin.x + width - x(i))
        guard corner > 0, u < corner else { return 0 }
        return (drop(u - 1) - drop(u + 1)) / 2
    }

    func bin(at x: Float) -> Int? {
        let i = Int(((x - origin.x) / Self.binWidth).rounded(.down))
        return i >= 0 && i < snow.count ? i : nil
    }

    /// The edge got wider or narrower (the Dock shrank or grew, a window was resized): the snow stays where it lies
    /// on screen, measured from the old left end `oldX`, and whatever is now past either end falls off it.
    mutating func resize(width: Float, from oldX: Float, released: inout [Particle]) {
        let n = max(Int(width / Self.binWidth), 1)
        guard n != snow.count else { return }
        let old = snow.count
        let shift = old == 0 ? 0 : Int(((origin.x - oldX) / Self.binWidth).rounded())
        var off: SIMD2<Float> = .zero // snow left past the new left / right end
        for j in 0..<old where j - shift < 0 || j - shift >= n { off[j - shift < 0 ? 0 : 1] += snow[j] }
        func fit(_ a: [Float]) -> [Float] {
            (0..<n).map { i in i + shift >= 0 && i + shift < a.count ? a[i + shift] : 0 }
        }
        snow = fit(snow)
        water = fit(water)
        packed = packed.count == old ? fit(packed) : Array(repeating: 0, count: n)
        visible = Array(repeating: true, count: n)
        for side in 0..<2 where off[side] > 0.05 { dropOff(off[side], side: side, chunk: 1.5, into: &released) }
    }

    /// Loose snow stands at about 33° (2.6 pt of rise per 4 pt bin) — a heap, never a needle; settled snow holds
    /// together and stands at ~70° (11.6 pt per bin), so walls cut into it stay. Measured on the real surface (bare edge + snow), so on a rounded
    /// corner, where the edge itself falls away, the cover thins out on its own and ends where the curve gets
    /// too steep — no thresholds where it suddenly changes.
    static let repose: Float = 2.6, firmRepose: Float = 9

    /// A random phase for this drift's gentle waves (so no two window tops look the same).
    var seed: Float = .random(in: 0...100)

    /// How deep snow settles here before it mostly just compacts: the full height, rising and falling in long
    /// low waves along the edge (wind-shaped), never a flat shelf.
    func cap(_ i: Int) -> Float {
        let u = Float(i) * Self.binWidth
        return maxHeight * (0.84 + 0.1 * sin(u * 0.029 + seed) + 0.06 * sin(u * 0.077 + seed * 1.7))
    }

    /// Above this, snow is compressed or spills off: only shoved or thrown snow ever gets near it.
    var hardCap: Float { maxHeight * 1.25 }

    /// Deposits a particle that crossed this surface (or the drift on top of it) between `a` and `b`.
    mutating func catches(from a: SIMD2<Float>, to b: SIMD2<Float>, kind: WeatherMode, size: Float, mass: Float = 0) -> Bool {
        guard present, let i = bin(at: b.x), visible[i] else { return false }
        // The steep part of a rounded corner (over ~35°) holds nothing: the flake doesn't stop there, it falls on
        // past the side.
        if corner > 0, !hangs, steepness(i) > 0.7 { return false }
        let top = hangs ? base(i) : base(i) + snow[i]
        guard a.y >= top, b.y < top else { return false }
        if kind == .rain {
            guard collectsWater else { return false }
            water[i] = min(water[i] + 0.3, 2.5)
        } else if mass > 0 {
            // Snow that was moved (thrown, spilled, shaken off) brings exactly what it carried, and a lump
            // spreads a little where it hits (no spikes).
            let weights: [Float] = [0.1, 0.2, 0.4, 0.2, 0.1]
            var placed: Float = 0
            for (k, w) in weights.enumerated() {
                let j = i + k - 2
                guard j >= 0, j < snow.count, visible[j] else { continue }
                addLoose(j, mass * w)
                placed += mass * w
            }
            addLoose(i, mass - placed)
        } else if mass == 0 {
            // A flake of the weather adds its own little bit (more on window tops, which fill faster than the long
            // ground) — less and less the deeper the snow already is: it packs down instead of piling higher.
            // The same where it lies on a slope already as steep as snow stands (the drift's tapered ends): there
            // it settles into the slope, rather than every flake sliding on and off the end in a constant trickle.
            let here = base(i) + snow[i]
            let below = min(i > 0 ? base(i - 1) + snow[i - 1] : here, i + 1 < snow.count ? base(i + 1) + snow[i + 1] : here)
            let fill = min(max(snow[i] / max(cap(i), 0.1), (here - below) / Self.repose), 1)
            let amount = size * 0.25 * catchRate * (1 - fill * fill * fill)
            addLoose(i, amount * 0.5)
            if i > 0 { addLoose(i - 1, amount * 0.25) }
            if i + 1 < snow.count { addLoose(i + 1, amount * 0.25) }
        }
        return true
    }

    /// Nothing lying here and nothing pending: settling it would change nothing.
    var isEmpty: Bool {
        spill < 0.01 && drips == .zero && !snow.contains { $0 > 0.01 } && !water.contains { $0 > 0.01 }
    }

    /// Angle-of-repose smoothing, melting, edge spill and rain runoff.
    mutating func settle(dt: Float, melt: Float, released: inout [Particle]) {
        // One rule everywhere, at the same rate whatever the frame rate: where the snow's surface (the bare edge
        // plus the snow on it) between two neighbours is steeper than snow stands, it slides down to the lower
        // one. On the flat top that just keeps the drift's sides at a natural slope; on a rounded corner, where the
        // edge itself curves away, the same rule makes the cover thin out gradually down the curve — there's no
        // line where snow suddenly stops, vanishes or starts to creep.
        let n = snow.count, rate = min(dt * 30, 1)
        guard n > 0 else { return }
        if packed.count != n { packed = Array(repeating: 0, count: n) }
        let sinter = min(dt / 3, 1)
        for i in 0..<n where packed[i] < 1 { packed[i] += (1 - packed[i]) * sinter } // loose snow settles
        let ground = (0..<n).map { base($0) }
        for _ in 0..<4 { // (enough passes that a heap being pushed keeps its slopes)
            for i in 0..<(n - 1) {
                let d = (ground[i] + snow[i]) - (ground[i + 1] + snow[i + 1])
                let stand = Self.repose + Self.firmRepose * packed[d > 0 ? i : i + 1] // as firm as the higher side
                guard abs(d) > stand else { continue }
                let want = (abs(d) - stand) * 0.5 * rate
                if d > 0 {
                    let t = min(want, snow[i]); snow[i] -= t; addLoose(i + 1, t) // what slides down lands loose
                } else {
                    let t = min(want, snow[i + 1]); snow[i + 1] -= t; addLoose(i, t)
                }
            }
        }
        if corner > 0, !hangs {
            // Past the last bin the edge drops away down the side: the end bin keeps only what can stand against
            // that; the rest slides off over the curve (a little at a time, as it comes) and falls.
            let side = base(at: origin.x) // the bottom of the curve, where the side begins
            let ends: [Int] = n > 1 ? [0, n - 1] : [0]
            for (k, e) in ends.enumerated() {
                let stand = Self.repose // nothing sticks out over the side
                let hold = max(side + stand - ground[e], 0)
                guard snow[e] > hold else { continue }
                let t = (snow[e] - hold) * 0.5 * rate
                snow[e] -= t
                overflow[k] += t
            }
            for s in 0..<2 where overflow[s] > 0 {
                dropOff(overflow[s], side: s, chunk: 1.5, into: &released)
                overflow[s] = 0
            }
        } else {
            for e in (n > 1 ? [0, n - 1] : [0]) where snow[e] > Self.repose {
                let excess = snow[e] - Self.repose
                snow[e] = Self.repose
                dropOff(excess, side: e == 0 ? 0 : 1, chunk: 1.5, into: &released)
            }
            if spill > 0 { dropOff(spill, side: Bool.random() ? 0 : 1, chunk: 1.5, into: &released); spill = 0 }
        }
        // Loose snow's small bumps (a lump that landed, a heap just shoved aside) even out, so it lies soft and
        // rounded instead of toothed; the drift's overall shape isn't touched (a smoothing that leaves even slopes
        // and broad mounds alone). Settled snow keeps its shape — a track cut into it stays sharp. Flat part only.
        if n > 4 {
            let k = min(dt * 6, 0.12)
            var flux = [Float](repeating: 0, count: n)
            for i in 1..<(n - 2) where visible[i - 1] && visible[i] && visible[i + 1] && visible[i + 2] {
                guard corner == 0 || steepness(i + 1) == 0 && steepness(i) == 0 else { continue }
                let j = k * (1 - max(packed[i], packed[i + 1])) * (snow[i + 2] - 3 * snow[i + 1] + 3 * snow[i] - snow[i - 1])
                flux[i] = j > 0 ? min(j, snow[i] * 0.4) : max(j, -snow[i + 1] * 0.4)
            }
            for i in 0..<(n - 1) where flux[i] != 0 { snow[i] -= flux[i]; snow[i + 1] += flux[i] }
        }
        // Higher than snow can be heaped on a ledge this narrow: the excess breaks off and tumbles down in front
        // of the edge (it can't go anywhere else — the ledge is only so deep).
        for i in 0..<n where snow[i] > hardCap {
            tumble(snow[i] - hardCap, at: i, into: &released)
            snow[i] = hardCap
        }
        for i in 0..<n {
            snow[i] = max(snow[i] - melt * dt, 0) // melts from the surface: the same however deep
        }

        guard collectsWater else { return }
        // Water flows outward from the middle toward the nearest corner, then drips down the side — slowly enough that
        // the top stays wet (a thin shiny film) while it rains.
        let k = min(dt * 8, 1), mid = n / 2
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
        for i in 0..<n { water[i] *= 1 - min(dt * 0.08, 1) }
        for side in 0..<2 where drips[side] > 0.5 {
            drips[side] -= 0.5
            let x = side == 0 ? sides.x - 1.5 : sides.y + 1.5
            released.append(.debris(.rain, at: [x, origin.y - 2], velocity: [0, -40], size: 0.9))
        }
    }

    /// The pointer is an invisible ball (`ball`: centre and radius, moving at `velocity`). Snow can't be where
    /// the ball is: whatever it overlaps is pushed out of it — sideways, to the side of the ball it's on — and
    /// piles up just outside, where the angle of repose shapes it like any other snow. So moving the ball through
    /// a drift shoves a heap along in front of it, pressing it down sinks it in, and lifting it out leaves a dent.
    /// Hit hard (the ball driving into the snow faster than ~150 pt/s), part of the snow is knocked away instead —
    /// thrown forward and up by the blow, the harder the more. The whole path since the last frame is swept, so a
    /// fast ball doesn't jump over the snow. No snow is created or lost.
    mutating func push(ball from: SIMD2<Float>, to c: SIMD2<Float>, radius r: Float, velocity v: SIMD2<Float>,
                       released: inout [Particle]) {
        guard present, n > 0 else { return }
        let left = origin.x - r, right = origin.x + width + r
        guard max(from.x, c.x) > left, min(from.x, c.x) < right else { return }
        let steps = min(max(Int(length(c - from) / (r * 0.4)) + 1, 1), 16)
        for k in 1...steps {
            displace(at: from + (c - from) * (Float(k) / Float(steps)), radius: r, velocity: v, released: &released)
        }
    }

    private mutating func displace(at ball: SIMD2<Float>, radius r: Float, velocity v: SIMD2<Float>, released: inout [Particle]) {
        let lo = max(Int((ball.x - r - origin.x) / Self.binWidth), 0)
        let hi = min(Int((ball.x + r - origin.x) / Self.binWidth), n - 1)
        guard lo <= hi else { return }
        if packed.count != n { packed = Array(repeating: 0, count: n) }
        var shoved: SIMD2<Float> = .zero // to the left / right of the ball
        var thrown: Float = 0, fling: SIMD2<Float> = .zero
        let press = length(v) > 5 ? max(-v.y / length(v), 0) : 0 // how much the ball is moving down
        for i in lo...hi where snow[i] > 0.01 {
            let dx = x(i) - ball.x
            guard abs(dx) < r else { continue }
            let half = (r * r - dx * dx).squareRoot()
            let ground = base(i), top = ground + snow[i]
            // The part of this column the ball takes up.
            let overlap = min(ball.y + half, top) - max(ball.y - half, ground)
            guard overlap > 0.01 else { continue }
            let amount = min(overlap, snow[i])
            snow[i] -= amount
            packed[i] = 1 // what's left where the ball pressed is pressed firm
            // Pushed out along the ball's surface where it touches: how hard the ball drives into it there.
            let contact = SIMD2<Float>(dx, max(ball.y - half, ground) - ball.y)
            let normal = length(contact) > 0.01 ? normalize(contact) : SIMD2<Float>(0, -1)
            let blow = dot(v, normal)
            let knocked = amount * min(max((blow - 150) / 400, 0), 0.85)
            if knocked > 0 {
                thrown += knocked
                fling += SIMD2(v.x * 0.85 + normal.x * blow * 0.25, abs(v.x) * 0.3 + max(v.y, 0) * 0.7 + blow * 0.2 + 30) * knocked
            }
            // Pressed down on (the ball moving down into it), snow is mostly squeezed together — snow is mostly
            // air — and only the rest is pushed out into a rim round the dent. Pushed sideways, it's all shoved.
            let squeezed = (amount - knocked) * press * 0.75
            // A ball moving sideways pushes it ahead of itself (its front does the pushing); a still or sinking
            // one pushes it out to whichever side of it it was on.
            let ahead = abs(v.x) > 40 ? (v.x > 0 ? 1 : 0) : (dx < 0 ? 0 : 1)
            shoved[ahead] += amount - knocked - squeezed
        }
        // Shoved: it lands right outside the ball on that side, a little spread out.
        for side in 0..<2 where shoved[side] > 0 {
            let dir = side == 0 ? -1 : 1
            let edge = Int((ball.x + Float(dir) * (r + 1) - origin.x) / Self.binWidth)
            var over: Float = 0
            for (k, w) in [(0, 0.4), (1, 0.3), (2, 0.2), (3, 0.1)] as [(Int, Float)] {
                let j = edge + dir * k
                guard j >= 0, j < n else { over += shoved[side] * w; continue }
                addLoose(j, shoved[side] * w) // shoved aside, it's loose
            }
            if over > 0 { dropOff(over, side: side, chunk: 1.5, carry: [v.x * 0.5, 0], into: &released) } // off the end
        }
        // Knocked away: a burst of powder with a lump or two, from the ball's front, flying apart.
        if thrown > 0.02 {
            let speed = fling / thrown
            let pieces = min(Int(thrown / 0.5) + 1, 6)
            let side: Float = speed.x < 0 ? -1 : 1
            for k in 0..<pieces {
                let x0 = ball.x + side * (r + .random(in: 0.5...2))
                let ground = base(at: x0) + (bin(at: x0).map { snow[$0] } ?? 0)
                let at = SIMD2<Float>(x0, max(ground, ball.y - r * 0.5) + .random(in: 0.5...2))
                let jitter = SIMD2<Float>(.random(in: 0.8...1.15), .random(in: 0.7...1.3))
                let lump = k == 0 && thrown > 1.2
                released.append(.debris(.snow, at: at, velocity: speed * jitter + [.random(in: -20...20), .random(in: -10...20)],
                                        size: lump ? .random(in: 2.6...3.4) : .random(in: 1.1...1.8), mass: thrown / Float(pieces)))
            }
        }
    }

    private var n: Int { snow.count }

    /// Adds loose snow to bin `j` (it mixes with what's there: the bin is that much less settled).
    mutating func addLoose(_ j: Int, _ amount: Float) {
        guard amount > 0 else { return }
        if packed.count != n { packed = Array(repeating: 0, count: n) }
        let old = snow[j]
        snow[j] += amount
        packed[j] *= old / snow[j]
    }

    mutating func release(velocity: SIMD2<Float>, into released: inout [Particle]) {
        for i in snow.indices where snow[i] > 0.3 {
            let pieces = min(Int(snow[i] / 2) + 1, 3)
            for _ in 0..<pieces {
                released.append(.debris(.snow, at: [x(i) + .random(in: -2...2), base(i) + .random(in: 0...snow[i])],
                                        velocity: velocity + [.random(in: -60...60), .random(in: 0...140)],
                                        size: .random(in: 1.5...3.2), mass: snow[i] / Float(pieces)))
            }
            snow[i] = 0
        }
        for i in water.indices where water[i] > 0.4 {
            released.append(.debris(.rain, at: [x(i), base(i)], velocity: velocity * 0.5, size: 0.9))
            water[i] = 0
        }
    }

    /// The window is being moved. The drift has inertia and grips the top with friction (μ ≈ 0.3): it rides along
    /// while the window moves steadily, slips back when the window jerks into motion, and slides on forwards when
    /// it stops — and whatever goes past an end tumbles off and falls onto whatever lies below. A window yanked
    /// down faster than things fall leaves some of its snow hanging in the air.
    mutating func shed(velocity v: SIMD2<Float>, accel a: SIMD2<Float>, dt: Float, into released: inout [Particle]) {
        let n = snow.count
        guard n > 1, isEmpty == false else { slipSpeed = 0; return }
        let grip = 0.3 * Physics.g
        // The snow's speed relative to the window: pushed by the window's acceleration, held back by friction.
        if slipSpeed == 0, abs(a.x) <= grip {
            // Stuck to the top: it moves with the window.
        } else {
            let push = -a.x
            let friction = grip * (slipSpeed != 0 ? (slipSpeed > 0 ? 1 : -1) : (push > 0 ? 1 : -1))
            let next = slipSpeed + (push - friction) * dt
            // Friction stops the slide; it can't push it back the other way.
            slipSpeed = abs(push) <= grip && (next > 0) != (slipSpeed > 0) && slipSpeed != 0 ? 0 : next
        }
        let slip = slipSpeed * dt / Self.binWidth // in bins, signed (+: towards the right end)
        if abs(slip) > 0.01 {
            let dir = slip > 0 ? 1 : -1, whole = Int(abs(slip)), part = abs(slip) - Float(whole)
            var shifted = [Float](repeating: 0, count: n)
            var off: Float = 0
            for i in 0..<n where snow[i] > 0 {
                for (j, w) in [(i + dir * whole, 1 - part), (i + dir * (whole + 1), part)] where w > 0 {
                    if j < 0 || j >= n { off += snow[i] * w } else { shifted[j] += snow[i] * w }
                }
            }
            for j in 0..<n where shifted[j] > hardCap { off += shifted[j] - hardCap; shifted[j] = hardCap }
            snow = shifted
            spillOff(off, side: dir < 0 ? 0 : 1, carry: v + [slipSpeed, 0], into: &released)
        }
        if a.y < -Physics.g { // pulled down faster than it can fall: some of it is left behind in the air
            let k = min((-a.y - Physics.g) / (4 * Physics.g), 0.4)
            for i in 0..<n where snow[i] > 0.4 && Float.random(in: 0...1) < k {
                let lift = snow[i] * k
                snow[i] -= lift
                released.append(.debris(.snow, at: [x(i), base(i) + snow[i] + 1], velocity: [v.x, v.y - a.y * dt],
                                        size: .random(in: 1.6...3), mass: lift))
            }
        }
    }

    /// Snow going over the end while the window moves.
    private mutating func spillOff(_ amount: Float, side: Int, carry v: SIMD2<Float>, into released: inout [Particle]) {
        dropOff(amount, side: side, carry: v, into: &released)
    }

    /// Snow going over an end of the surface (slid off a rounded corner, shoved by the pointer or a plow, shaken
    /// off a moving window): it topples off the edge in a few real lumps that tip outwards and fall like chunks of
    /// snow, with a little puff of powder — never a thin trickle down the side. Lumps carry exactly the snow.
    /// `chunk`: how much builds up at the edge before a piece breaks off (shoved snow: big; snow sliding off a
    /// rounded corner on its own: small, so it goes at once rather than vanishing for a while).
    mutating func dropOff(_ amount: Float, side: Int, chunk: Float = 6, carry: SIMD2<Float> = .zero, into released: inout [Particle]) {
        guard amount > 0, n > 0 else { return }
        dropBank[side] += amount
        let dir: Float = side == 0 ? -1 : 1
        let edgeX = side == 0 ? origin.x : origin.x + width
        // It leaves from the steep lower part of the curve (where nothing settles, so it isn't caught again), each
        // bit somewhere else along it, sliding outwards and down the slope: a sift of powder, or for a bigger
        // amount a cornice breaking off into a few lumps with powder round them — never a string of beads
        // dropping from one point.
        let reach = corner > 2 && !hangs ? corner * 0.35 : 0
        while dropBank[side] >= chunk {
            let m = min(dropBank[side], .random(in: chunk...(chunk * 1.8)))
            dropBank[side] -= m
            let shares: [Float] = m < 2.5 ? [0.6, 0.4] : [0.34, 0.2, 0.12, 0.1, 0.08, 0.06, 0.05, 0.05]
            for share in shares {
                let piece = m * share
                let at: SIMD2<Float>
                if reach > 0 {
                    let x0 = edgeX - dir * .random(in: 0.5...reach)
                    at = [x0, base(at: x0) + .random(in: 0.5...2.5)]
                } else {
                    at = [edgeX + dir * .random(in: 1...4), base(at: edgeX - dir) + .random(in: 0...3)]
                }
                let slide = SIMD2<Float>(dir * .random(in: 14...48), .random(in: -30...6))
                let size = piece >= 0.9 ? min(1.9 + piece * 0.3, 5) : .random(in: 1.0...1.7)
                released.append(.debris(.snow, at: at, velocity: carry * 0.8 + slide, size: size, mass: piece))
            }
        }
    }

    /// Snow breaking off the top of a heap at bin `i`: a couple of lumps falling down the front of the edge
    /// (from just below it, so they fall past it instead of landing back on the heap).
    var tumbleBank: Float = 0
    mutating func tumble(_ amount: Float, at i: Int, into released: inout [Particle]) {
        tumbleBank += amount
        while tumbleBank >= 2 {
            let m = min(tumbleBank, .random(in: 2...4))
            tumbleBank -= m
            for share in [0.6, 0.4] as [Float] {
                released.append(.debris(.snow, at: [x(i) + .random(in: -3...3), base(i) - .random(in: 1...3)],
                                        velocity: [.random(in: -25...25), .random(in: -10...20)],
                                        size: min(2.6 + m * share * 0.25, 4), mass: m * share))
            }
        }
    }

    /// Closed or minimized window: its drift falls as a few heavy clumps.
    func clumps() -> [Particle] {
        stride(from: 0, to: snow.count, by: 3).compactMap { i in
            let mass = snow[i..<min(i + 3, snow.count)].reduce(0, +)
            guard mass > 0.6 else { return nil }
            return .debris(.snow, at: [x(i + 1), base(i + 1) + mass / 6],
                           velocity: [.random(in: -15...15), .random(in: -10...30)], size: min(2.6 + mass * 0.12, 6.5), mass: mass)
        }
    }

    /// Emits one instance per bin: a quad whose top is a slope between the neighbouring heights.
    func write(_ h: [Float], kind: Float, scale: Float, into out: UnsafeMutablePointer<Instance>,
               at start: Int, capacity: Int) -> Int {
        var n = start
        let count = h.count
        // Drawn profile: where a window in front cuts the edge, the drift rounds off at the slope snow stands
        // instead of breaking off in a cliff. (Its own ends need nothing: the physics already thins it out there.)
        var shown = h
        let rise = Self.binWidth * 0.78 / max(scale, 0.0001)
        var limit: Float = 0
        for i in 0..<count {
            limit = visible[i] ? limit + rise : 0
            shown[i] = min(shown[i], limit)
        }
        limit = 0
        for i in stride(from: count - 1, through: 0, by: -1) {
            limit = visible[i] ? limit + rise : 0
            shown[i] = min(shown[i], limit)
        }
        let h = shown
        let curved = corner > 0 && !hangs
        for i in 0..<count where visible[i] {
            guard n < capacity else { break }
            // Depth at the bin's two edges (the average with each neighbour), so neighbouring pieces meet exactly.
            let left = i == 0 ? 0 : (h[i - 1] + h[i]) * 0.5 * scale
            let right = i == count - 1 ? 0 : (h[i] + h[i + 1]) * 0.5 * scale
            guard max(left, right) > 0.08 else { continue }
            if hangs { // upside down, from the edge downwards (the turn swaps the left and right profiles)
                let top = max(left, right), half = top * 0.5
                out[n] = Instance(a: [x(i), base(i) - half, half, .pi], b: [Self.binWidth * 0.5 / half, right / top, left / top, kind])
                n += 1
                continue
            }
            // Every piece is drawn the same way, flat top or rounded corner alike (no seam where the curve begins):
            // an upright strip from just under the edge to the snow's surface, whose top runs straight from the
            // left edge's height to the right's. On the curve the bin is cut into four fine strips that follow it.
            let slices = curved && steepness(i) > 0.002 ? 4 : 1
            let x0 = x(i) - Self.binWidth / 2
            for k in 0..<slices where n < capacity {
                let ua = Float(k) / Float(slices), ub = Float(k + 1) / Float(slices)
                let xa = x0 + Self.binWidth * ua, xb = x0 + Self.binWidth * ub
                let ba = base(at: xa), bb = base(at: xb)
                let ta = ba + left + (right - left) * ua, tb = bb + left + (right - left) * ub
                let bottom = min(ba, bb) - (slices > 1 ? 0.3 : 0) // tucked onto the curve
                let height = max(ta, tb) - bottom
                guard height > 0.05 else { continue }
                let half = height * 0.5
                out[n] = Instance(a: [(xa + xb) / 2, bottom + half, half, 0],
                                  b: [(xb - xa) * 0.5 / half, (ta - bottom) / height, (tb - bottom) / height, kind])
                n += 1
            }
        }
        return n
    }
}

/// All accumulation surfaces of one display, kept in sync with `WindowTracker`.
@MainActor
final class AccumulationBins {
    private(set) var surfaces: [SurfaceID: Surface] = [:]
    /// Which surfaces span each 32 pt column of the screen, so a falling flake only tests the few above/below it
    /// instead of every window top on the display.
    private var columns: [[Catcher]] = []
    /// A surface in a column, with the band of heights its top (snow included) can be in: a flake well above or
    /// below that band can't land on it, so it's passed over without even looking the surface up. Most of the
    /// thousands of flakes each frame are far from every edge; looking each candidate up in the dictionary was
    /// 80 % of a frame's work.
    private struct Catcher {
        let id: SurfaceID
        let window: Bool
        let low: Float, high: Float
    }
    private static let columnWidth: Float = 32
    /// Particles released this frame (spray, shaken-off snow, clumps, drips); drained by `ParticleSystem`.
    var released: [Particle] = []
    private var generation = -1
    #if DEBUG
    static let launch = CACurrentMediaTime()
    #endif
    /// The flying islands' snowy tops (display-local), fed every frame by the world layout.
    private var islands: [UUID: (from: CGPoint, to: CGPoint)] = [:]

    /// Islands bob up and down: move their drifts along; a new, removed or moved island rebuilds the surfaces.
    func syncIslands(_ edges: [UUID: (from: CGPoint, to: CGPoint)]) {
        let changed = Set(edges.keys) != Set(islands.keys) || edges.contains { id, e in
            guard let old = islands[id] else { return true }
            return abs(old.from.x - e.from.x) > 0.5 || abs(old.to.x - e.to.x) > 0.5 || abs(old.from.y - e.from.y) > 12
        }
        islands = edges
        if changed { generation = -1; return }
        for (id, e) in edges { // bob: the drift rides along
            guard var s = surfaces[.island(id)] else { continue }
            s.origin.y = Float(e.from.y) + s.slope * (s.origin.x - Float(e.from.x))
            surfaces[.island(id)] = s
        }
    }

    /// A surface on hold (missing from the last look, maybe back in a moment): things on it wait instead of falling.
    func onHold(_ id: SurfaceID) -> Bool { surfaces[id].map { !$0.present } ?? false }

    /// Set while surfaces follow predicted window positions (one more real sync is due when that ends).
    private var predicted = false

    /// `time`: when the frame being made will be on screen (dragged windows are placed where they'll be then).
    func sync(screen: CGRect, at time: CFTimeInterval? = nil) {
        let tracker = WindowTracker.shared
        let predict = time != nil && tracker.predicting
        if tracker.generation == generation, !predict, !predicted {
            // No new look: still let on-hold surfaces time out.
            let now = CACurrentMediaTime()
            for (id, s) in surfaces where !s.present && !s.keepForGood && now - s.hiddenSince > 1.1 {
                released += s.clumps()
                surfaces[id] = nil
            }
            return
        }
        generation = tracker.generation
        predicted = predict
        let now = CACurrentMediaTime()
        let base = SIMD2(Float(screen.minX), Float(screen.minY))
        let tracked = predict ? tracker.windows(at: time ?? now) : tracker.windows
        var seen: Set<SurfaceID> = [.floor]

        let dock = tracker.dockFrame.flatMap { $0.intersects(screen) && $0.maxY - screen.minY > 8 ? $0 : nil }
        // The Dock hides the screen bottom below it all the way down (it may float a few points above the edge).
        let dockColumn = dock.map { CGRect(x: $0.minX, y: screen.minY - 1, width: $0.width, height: $0.maxY - screen.minY + 1) }
        update(.floor, edge: CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: 0),
               sides: [0, Float(screen.width)], maxHeight: 46, water: false, base: base,
               occluders: dockColumn.map { [$0] } ?? [], now: now)
        if let dock {
            seen.insert(.dock)
            update(.dock, edge: CGRect(x: dock.minX, y: dock.maxY, width: dock.width, height: 0),
                   sides: [Float(dock.minX), Float(dock.maxX)] - base.x, maxHeight: 26, water: true, base: base,
                   occluders: [], now: now)
            surfaces[.dock]?.corner = 15
        }

        // Our own windows (Dashboard, settings, the upgrade offer) cover the snow too; they're in front of the rest.
        let own = NSApp.windows.filter { $0.isVisible && !$0.isMiniaturized && $0.level == .normal && !($0 is NSPanel) }.map(\.frame)
        var occluders = (dockColumn.map { [$0] } ?? []) + own
        let menuBar = (NSScreen.screens.first { $0.frame == screen }?.visibleFrame.maxY).map { min($0, screen.maxY) } ?? screen.maxY
        #if DEBUG // dev aid: `--only-widgets` pretends no app windows are open, to see the widgets' snow
        let windows = CommandLine.arguments.contains("--only-widgets") ? tracked.filter(\.isWidget) : tracked
        #else
        let windows = tracked
        #endif
        for w in windows {
            defer { occluders.append(w.frame) }
            let f = w.frame
            guard f.maxY > screen.minY, f.maxY < screen.maxY, f.maxX > screen.minX, f.minX < screen.maxX else { continue }
            // A window whose top is tucked under the menu bar has no top to hold snow: it just falls past.
            guard f.maxY < menuBar - 3 else { continue }
            seen.insert(.window(w.id))
            let hangs = false
            // The whole top edge, corners too: they curve down (macOS 26: ~22 pt on windows, ~29 pt on widgets).
            let inset: CGFloat = hangs ? 8 : 0
            update(.window(w.id), edge: CGRect(x: f.minX + inset, y: f.maxY, width: f.width - inset * 2, height: 0),
                   sides: [Float(f.minX), Float(f.maxX)] - base.x, maxHeight: hangs ? 9 : 22, water: true, base: base,
                   occluders: occluders, velocity: w.velocity, now: now, hangs: hangs)
            surfaces[.window(w.id)]?.corner = hangs ? 0 : Float(min(w.isWidget ? 29 : 22, f.width / 3))
        }

        #if DEBUG
        let islandOccluders = CommandLine.arguments.contains("--no-occlusion") ? [] : occluders
        #else
        let islandOccluders = occluders
        #endif
        for (id, e) in islands { // behind every window and the Dock
            seen.insert(.island(id))
            let inset: CGFloat = 4
            let slope = (e.to.y - e.from.y) / max(e.to.x - e.from.x, 1)
            update(.island(id), edge: CGRect(x: e.from.x + screen.minX + inset, y: e.from.y + slope * inset + screen.minY,
                                             width: max(e.to.x - e.from.x - inset * 2, 8), height: 0),
                   sides: [Float(e.from.x), Float(e.to.x)], maxHeight: 16, water: true, base: base,
                   occluders: islandOccluders, now: now)
            surfaces[.island(id)]?.slope = Float(slope) // the top is tilted: drifts and feet follow it
        }

        // A surface missing from one look is not gone yet: the Dock or a window can drop out of a single reading
        // (the pointer over the Dock, a busy window server). It's put on hold — its snow and whatever stands on it
        // wait — and only when it stays away for over a second does its drift fall (after a Space switch it waits for good).
        for (id, surface) in surfaces where surface.present && !seen.contains(id) {
            surfaces[id]?.present = false
            surfaces[id]?.hiddenSince = now
            surfaces[id]?.keepForGood = now - tracker.lastSpaceChange < 1
            _ = surface
        }
        for (id, surface) in surfaces where !surface.present && !surface.keepForGood && now - surface.hiddenSince > 1.1 {
            released += surface.clumps()
            surfaces[id] = nil
        }
        surfaces = surfaces.filter { $0.value.present || now - $0.value.hiddenSince < 600 }
        var grid = Array(repeating: [Catcher](), count: Int(Float(screen.width) / Self.columnWidth) + 2)
        for (id, s) in surfaces where s.present {
            let first = max(Int(s.origin.x / Self.columnWidth), 0)
            let last = min(Int((s.origin.x + s.width) / Self.columnWidth), grid.count - 1)
            let ends = (s.origin.y, s.origin.y + s.slope * s.width)
            // Margins: rounded corners dip below the edge.
            let margin: Float = 16
            var window = false
            switch id {
            case .island: continue // flying islands catch nothing: snow on them looked bad, so it falls past (people still walk on them)
            case .window: window = true
            default: break
            }
            let catcher = Catcher(id: id, window: window, low: min(ends.0, ends.1) - s.corner - margin,
                                  high: max(ends.0, ends.1) + s.hardCap + margin)
            if first <= last { for c in first...last { grid[c].append(catcher) } }
        }
        columns = grid
    }

    private func update(_ id: SurfaceID, edge: CGRect, sides: SIMD2<Float>, maxHeight: Float, water: Bool,
                        base: SIMD2<Float>, occluders: [CGRect], velocity: CGVector = .zero, now: CFTimeInterval,
                        hangs: Bool = false) {
        var s = surfaces.removeValue(forKey: id) ?? Surface(maxHeight: maxHeight, collectsWater: water)
        s.hangs = hangs
        s.maxHeight = maxHeight
        if case .window = id { s.catchRate = hangs ? 1.6 : 2.6 }
        let oldX = s.origin.x
        s.origin = SIMD2(Float(edge.minX), Float(edge.minY)) - base
        s.sides = sides
        s.present = true
        s.resize(width: Float(edge.width), from: oldX, released: &released)
        // Hidden wherever a window in front covers the edge or the drift standing on it (the drift is drawn over
        // the windows, so a window lying across the snow just above the edge must hide it too).
        let rise = CGFloat(maxHeight)
        for i in s.visible.indices {
            let x = edge.minX + CGFloat((Float(i) + 0.5) * Surface.binWidth)
            let probes = s.hangs ? [CGFloat(-1)] : [1, rise * 0.35, rise * 0.7, rise]
            s.visible[i] = !probes.contains { dy in occluders.contains { $0.contains(CGPoint(x: x, y: edge.minY + dy)) } }
        }

        // Fast fling or a back-and-forth shake throws the drift off; slow moves just carry it along.
        var v = SIMD2(Float(velocity.dx), Float(velocity.dy))
        #if DEBUG // dev aid: `--slide-test <seconds>` pretends every window moves right at 350 pt/s for 1.5 s from then
        if case .window = id, let i = CommandLine.arguments.firstIndex(of: "--slide-test"), i + 1 < CommandLine.arguments.count,
           let at = Double(CommandLine.arguments[i + 1]) {
            let t = now - Self.launch
            if t > at, t < at + 1.5 { v = [350, 0] }
        }
        #endif
        if length(v) > 350, length(s.lastVelocity) > 350, dot(v, s.lastVelocity) < 0 { s.reversals.append(now) }
        s.reversals.removeAll { now - $0 > 1.2 }
        if length(v) > 2400 || s.reversals.count >= 2 {
            s.release(velocity: v * 0.5, into: &released)
            s.reversals.removeAll()
        } else if length(v) > 1 || length(s.lastVelocity) > 1 {
            // The window's speed changed between two looks at it: that acceleration is played out frame by frame
            // over the same span (see `update`), so the drift slides smoothly instead of jumping.
            let span = Float(min(max(now - s.lastMove, 0.016), 0.5))
            // A drag starting from rest really jerked within a split second: play it out over at most 0.1 s.
            let play = min(span, 0.1)
            s.accel = (v - s.lastVelocity) / play
            s.accelLeft = play
            s.carry = v
        }
        #if DEBUG
        if CommandLine.arguments.contains("--corner-report"), case .window = id, s.snow.count > 20 { // dev aid: the ends of the drift
            let l = s.snow.prefix(9).map { String(format: "%.1f", $0) }.joined(separator: " ")
            let r = s.snow.suffix(9).map { String(format: "%.1f", $0) }.joined(separator: " ")
            let hidden = s.snow.indices.filter { s.corner > 0 && s.steepness($0) > 1.0 }.map { s.snow[$0] }.reduce(0, +)
            FileHandle.standardError.write(String(format: "corner %@ hidden %.2f bank %.2f/%.2f L[%@] R[%@]\n", "\(id)", hidden,
                                                  s.dropBank.x, s.dropBank.y, l, r).data(using: .utf8)!)
        }
        if CommandLine.arguments.contains("--slide-test"), case .window = id { // dev aid: the drift, sampled at each look
            let firstHalf = s.snow.prefix(s.snow.count / 2).reduce(0, +), all = s.snow.reduce(0, +)
            FileHandle.standardError.write(String(format: "shed %@ snow %.0f (left half %.0f%%)\n", "\(id)", all,
                                                  all > 0 ? firstHalf / all * 100 : 0).data(using: .utf8)!)
        }
        #endif
        s.lastMove = now
        s.lastVelocity = v
        surfaces[id] = s
    }

    /// Windows are planes at some depth behind the falling weather: their tops catch only the flakes falling in
    /// that plane (the farther half); nearer flakes fall on past them to the Dock, the ground and the islands.
    /// Thrown or shaken-off snow (`depth` 0) lands wherever it comes down.
    static let windowPlane: Float = 0.7

    func land(from a: SIMD2<Float>, to b: SIMD2<Float>, kind: WeatherMode, size: Float, depth: Float = 0, mass: Float = 0) -> Bool {
        guard b.y < a.y else { return false }
        let c = Int(b.x / Self.columnWidth)
        guard c >= 0, c < columns.count else { return false }
        for catcher in columns[c] {
            if catcher.window, depth > Self.windowPlane { continue }
            if b.y > catcher.high || a.y < catcher.low { continue }
            if surfaces[catcher.id]?.catches(from: a, to: b, kind: kind, size: size, mass: mass) == true { return true }
        }
        return false
    }

    /// The pointer's invisible ball: small, centred on the arrow's tip (the mouse location). Only the ball
    /// touches the snow, not the arrow.
    static let ballRadius: Float = 6
    static func ball(at mouse: SIMD2<Float>) -> SIMD2<Float> { mouse } // centred on the arrow's tip

    /// `ball`: the pointer's ball centre (nil while it mustn't touch the snow, e.g. dragging a toy).
    func update(dt: Float, melt: Float, ball: SIMD2<Float>?, ballVelocity: SIMD2<Float>) {
        for i in surfaces.values.indices where surfaces.values[i].present && !surfaces.values[i].isEmpty {
            if surfaces.values[i].accelLeft > 0 || surfaces.values[i].slipSpeed != 0 { // a moving window, every frame
                let step = min(dt, max(surfaces.values[i].accelLeft, 0))
                let a = step > 0 ? surfaces.values[i].accel * (step / dt) : .zero
                surfaces.values[i].accelLeft -= dt
                surfaces.values[i].shed(velocity: surfaces.values[i].carry, accel: a, dt: dt, into: &released)
            }
            if let ball { // first the ball shoves, then the snow settles (so nothing shows steeper than it stands)
                surfaces.values[i].push(ball: ball - ballVelocity * dt, to: ball, radius: Self.ballRadius, velocity: ballVelocity,
                                        released: &released)
            }
            surfaces.values[i].settle(dt: dt, melt: melt, released: &released)
        }
    }

    /// Height a toy rests at on `id` at local x (sunk a little into the drift), or nil when x is off the surface.
    func restingHeight(on id: SurfaceID, at x: Float) -> Float? {
        guard let s = surfaces[id], s.present, let i = s.bin(at: x) else { return nil }
        return s.base(i) + s.snow[i] * 0.6
    }

    /// The highest visible surface a falling body crossed between `a` and `b`.
    /// `groundOnly`: knocked off its ledge, it falls in front of the windows, so only the Dock or the screen bottom
    /// stops it.
    func support(from a: SIMD2<Float>, to b: SIMD2<Float>, groundOnly: Bool = false) -> (id: SurfaceID, y: Float)? {
        guard b.y <= a.y else { return nil }
        var best: (id: SurfaceID, y: Float)?
        for (id, s) in surfaces where s.present && !s.hangs && (!groundOnly || id == .dock || id == .floor) {
            guard let i = s.bin(at: b.x), s.visible[i] else { continue }
            let top = s.base(i) + s.snow[i] * 0.6
            if a.y >= top, b.y <= top, top > best?.y ?? -.infinity { best = (id, top) }
        }
        return best
    }

    /// Another theme came on: every drift, puddle and lump still waiting to fall goes at once (Rain must not
    /// open on Christmas's snow).
    func clear() {
        for id in surfaces.keys {
            guard var s = surfaces[id] else { continue }
            let n = s.snow.count
            s.snow = Array(repeating: 0, count: n); s.water = Array(repeating: 0, count: n)
            if !s.packed.isEmpty { s.packed = Array(repeating: 0, count: s.packed.count) }
            s.overflow = .zero; s.spillBank = .zero; s.dropBank = .zero; s.drips = .zero; s.spill = 0; s.tumbleBank = 0
            surfaces[id] = s
        }
        released.removeAll()
    }

    /// Removes a fraction of the snow in the bin under x and returns how much was taken.
    #if DEBUG
    /// Dev aid (`--deep-snow`): every visible surface half full, to watch the shovellers at work.
    func fill(_ fraction: Float) {
        for (id, s) in surfaces where s.present {
            for i in s.snow.indices where s.visible[i] { surfaces[id]?.snow[i] = s.maxHeight * fraction }
        }
    }
    #endif

    /// Piles snow onto the bin under x; what doesn't fit (the drift is at its highest) is returned.
    func add(to id: SurfaceID, at x: Float, amount: Float) -> Float {
        guard amount > 0, let i = surfaces[id]?.bin(at: x), let s = surfaces[id], s.visible[i] else { return amount }
        let room = max(s.maxHeight - s.snow[i], 0), put = min(room, amount)
        surfaces[id]?.addLoose(i, put)
        return amount - put
    }

    /// Snow shoved over the left (0) or right (1) end of a surface: it topples off in lumps.
    func dropOff(on id: SurfaceID, _ amount: Float, side: Int, carry: SIMD2<Float> = .zero) {
        surfaces[id]?.dropOff(amount, side: side, carry: carry, into: &released)
    }

    func take(from id: SurfaceID, at x: Float, fraction: Float) -> Float {
        guard let i = surfaces[id]?.bin(at: x), let h = surfaces[id]?.snow[i] else { return 0 }
        surfaces[id]?.snow[i] = h * (1 - fraction)
        return h * fraction
    }

    func write(into out: UnsafeMutablePointer<Instance>, at start: Int = 0, capacity: Int) -> Int {
        var n = start
        let kind = Instance.snowDrift
        for s in surfaces.values where s.present {
            n = s.write(s.snow, kind: kind, scale: 1, into: out, at: n, capacity: capacity)
            if s.collectsWater {
                n = s.write(s.water, kind: Instance.waterFilm, scale: 1.2, into: out, at: n, capacity: capacity)
            }
        }
        return n
    }
}
