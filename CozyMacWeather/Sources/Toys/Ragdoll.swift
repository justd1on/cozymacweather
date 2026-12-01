import CoreGraphics
import simd

// Physics for a jointed character in the air: when it's knocked off a ledge, thrown, or dangled by the mouse, its
// body really falls. The torso is rigid (pelvis to chest), the head rides on the neck, and each hand and foot hangs
// on a rope as long as the limb; the puppet's IK then bends the elbows and knees the right way. Points are in
// display points (Verlet integration: the velocity is the difference between this and the last position).

struct Ragdoll {
    var pelvis: SIMD2<Float>, chest: SIMD2<Float>, head: SIMD2<Float>
    var hands: [SIMD2<Float>], feet: [SIMD2<Float>]   // [near, far]
    private var last: [SIMD2<Float>]                  // previous positions, same order as `points`
    let facing: Float                                 // which way the figure looks (+1 right)
    private let s: Float                              // display points per puppet unit
    private let torso: Float, neck: Float, arm: Float, leg: Float
    private let shoulders: [SIMD2<Float>], hips: [SIMD2<Float>] // torso frame (puppet units, hip centre origin)
    var touching = false                              // any point on a surface this step
    var restTime: Float = 0                           // how long it has lain still

    private var points: [SIMD2<Float>] {
        get { [pelvis, chest, head] + hands + feet }
        set { pelvis = newValue[0]; chest = newValue[1]; head = newValue[2]
              hands = [newValue[3], newValue[4]]; feet = [newValue[5], newValue[6]] }
    }

    /// Standing at `feet` (display), moving at `velocity`; `spin` > 0 tips the top forward faster than the feet.
    init(standingAt base: SIMD2<Float>, facing: Float, scale: Float, rig: RigModel, velocity: SIMD2<Float>, spin: Float, dt: Float) {
        self.facing = facing < 0 ? -1 : 1
        s = scale
        torso = Float(hypot(rig.neck.x, rig.neck.y)) * scale
        neck = 11 * scale
        arm = Float(rig.upperArm + rig.forearm) * scale
        leg = Float(rig.thigh + rig.shin) * scale
        shoulders = [SIMD2(Float(rig.shoulderNear.x), Float(rig.shoulderNear.y)), SIMD2(Float(rig.shoulderFar.x), Float(rig.shoulderFar.y))]
        hips = [SIMD2(Float(rig.hipNear.x), Float(rig.hipNear.y)), SIMD2(Float(rig.hipFar.x), Float(rig.hipFar.y))]
        let hipY = Float(rig.hipHeight) * scale
        let f = self.facing
        pelvis = base + [0, hipY]
        chest = pelvis + [Float(rig.neck.x) * scale * f, torso]
        head = chest + [0, neck]
        let armLength = arm
        hands = shoulders.map { base + [$0.x * scale * f, hipY + $0.y * scale - armLength * 0.95] }
        feet = hips.map { base + [$0.x * scale * f, 0] }
        last = []
        // Give it its velocity (the top a little faster when it was pushed: it tips over as it goes).
        let p = points
        last = p.enumerated().map { i, q in
            let height = (q.y - base.y) / max(hipY * 3, 1)
            let v = velocity + [velocity.x * spin * height, 0]
            return q - v * dt
        }
    }

    /// The torso's axes on screen: up (pelvis to chest) and forward.
    private var axes: (up: SIMD2<Float>, forward: SIMD2<Float>) {
        let d = chest - pelvis, n = max(length(d), 0.001)
        let up = d / n
        return (up, SIMD2(up.y, -up.x) * facing)
    }

    private func anchor(_ p: SIMD2<Float>) -> SIMD2<Float> {
        let (up, fwd) = axes
        return pelvis + fwd * p.x * s + up * p.y * s
    }

    /// One step. `ground(from, to)` returns the height of a surface the point crossed, if any; `pin` holds the chest
    /// (dragged by the mouse).
    mutating func step(dt: Float, pin: SIMD2<Float>?, ground: (SIMD2<Float>, SIMD2<Float>) -> Float?) {
        var p = points
        let before = p
        let g = SIMD2<Float>(0, -Physics.g)
        for i in p.indices {
            let v = (p[i] - last[i]) * 0.992
            p[i] += v + g * dt * dt
        }
        last = before
        points = p
        touching = false
        for _ in 0..<6 {
            // Rigid torso.
            let d = chest - pelvis, n = max(length(d), 0.001), fix = (n - torso) / n * 0.5
            pelvis += d * fix; chest -= d * fix
            if let pin { chest = pin }
            // Head on the neck, held upright on the torso.
            let (up, _) = axes
            head += (chest + up * neck - head) * 0.6
            // Hands and feet on ropes from the shoulders and hips; a taut rope tugs the body a little.
            for k in 0..<2 {
                for (end, a, len) in [(\Ragdoll.hands, shoulders[k], arm), (\Ragdoll.feet, hips[k], leg)] {
                    let root = anchor(a)
                    var q = self[keyPath: end][k]
                    let r = q - root, m = length(r)
                    if m > len {
                        let over = r / m * (m - len)
                        q -= over * 0.8
                        pelvis += over * 0.1; chest += over * 0.1
                    }
                    self[keyPath: end][k] = q
                }
            }
            // Surfaces: a point that went through one stops on it and drags (snow is not ice).
            var all = points
            for i in all.indices {
                if let y = ground(before[i] + [0, 2], all[i]), all[i].y < y {
                    all[i].y = y
                    last[i].x += (all[i].x - last[i].x) * 0.35 // friction
                    last[i].y = max(last[i].y, y - 0.2)
                    touching = true
                }
            }
            points = all
            if let pin { chest = pin }
        }
        let speed = zip(points, last).map { length($0 - $1) }.max() ?? 0
        restTime = touching && speed < 0.35 ? restTime + dt : 0
    }

    /// The pose that draws this body: the whole puppet rolled to the torso's angle, hands and feet on their points.
    func pose(rig: RigModel) -> (origin: SIMD2<Float>, pose: PuppetPose) {
        let hipY = Float(rig.hipHeight)
        let origin = pelvis - [0, hipY * s]
        var pose = PuppetPose()
        let (up, _) = axes
        let body = CGFloat(facing * (atan2(up.y, up.x) - .pi / 2))
        pose.body = body
        pose.lean = 0
        pose.hip = CGPoint(x: 0, y: CGFloat(hipY))
        func local(_ d: SIMD2<Float>) -> CGPoint { // display point → the puppet's own frame, before the roll
            let q = CGPoint(x: CGFloat((d.x - origin.x) / (s * facing)), y: CGFloat((d.y - origin.y) / s))
            let r = PuppetSolver.rotate(PuppetSolver.sub(q, pose.hip), -body)
            return PuppetSolver.add(pose.hip, r)
        }
        pose.handNear = local(hands[0]); pose.handFar = local(hands[1])
        pose.footNear = local(feet[0]); pose.footFar = local(feet[1])
        let h = head - chest
        let tilt = CGFloat(facing * (atan2(h.y, h.x) - .pi / 2)) - body
        pose.head = -min(max(tilt, -0.5), 0.5)
        return (origin, pose)
    }

    /// Where the figure is, for hit-testing and for where it lands: under the pelvis.
    var base: SIMD2<Float> { SIMD2(pelvis.x, min(feet[0].y, feet[1].y, pelvis.y)) }
}

/// The shovel a character lost when it fell: a stick that tumbles and lands on whatever is below.
struct DroppedShovel {
    var tip: SIMD2<Float>, end: SIMD2<Float>   // blade tip and D handle, display points
    private var lastTip: SIMD2<Float>, lastEnd: SIMD2<Float>
    let length: Float
    var fade: Float = 1

    init(tip: SIMD2<Float>, end: SIMD2<Float>, velocity: SIMD2<Float>, dt: Float) {
        self.tip = tip; self.end = end
        length = simd.length(end - tip)
        lastTip = tip - velocity * dt
        lastEnd = end - (velocity + [0, 25]) * dt // the handle tips over a little
    }

    mutating func step(dt: Float, ground: (SIMD2<Float>, SIMD2<Float>) -> Float?) {
        let g = SIMD2<Float>(0, -Physics.g) * dt * dt
        let bt = tip, be = end
        tip += (tip - lastTip) + g // no air drag on a shovel: it flies like the body that dropped it
        end += (end - lastEnd) + g
        lastTip = bt; lastEnd = be
        for _ in 0..<4 {
            let d = end - tip, n = max(simd.length(d), 0.001), fix = (n - length) / n * 0.5
            tip += d * fix; end -= d * fix
            if let y = ground(bt + [0, 2], tip), tip.y < y { tip.y = y; lastTip.x += (tip.x - lastTip.x) * 0.5; lastTip.y = y }
            if let y = ground(be + [0, 2], end), end.y < y { end.y = y; lastEnd.x += (end.x - lastEnd.x) * 0.5; lastEnd.y = y }
        }
        // A stick standing on one end topples the way it leans (gravity's turning pull on a point-mass model).
        let upperIsEnd = end.y > tip.y
        let top = upperIsEnd ? end : tip, bottom = upperIsEnd ? tip : end
        if top.y - bottom.y > length * 0.15, ground(bottom + [0, 1], bottom - [0, 1]) != nil {
            // Gravity's turning pull on the lean (an acceleration, so it's applied as a·dt² in this position update).
            let lean = (top.x - bottom.x) / length
            let push = SIMD2<Float>(1.5 * Physics.g * lean * dt * dt, 0)
            if upperIsEnd { end += push } else { tip += push }
        }
    }

    /// The prop sprite (blade tip at (27, 134) and D end at (95, 6) in its 113 × 146 px picture).
    func sprite(id: Int, scale: Float) -> ActorSprite {
        let d = end - tip
        let rotation = atan2(d.y, d.x) - atan2(128, 68)
        let toTip = SIMD2<Float>(27 - 56.5, 73 - 134) * scale // from the picture's centre, y up
        let c = cos(rotation), sn = sin(rotation)
        let center = tip - SIMD2(toTip.x * c - toTip.y * sn, toTip.x * sn + toTip.y * c)
        return ActorSprite(id: id, sprite: "npcs_props/shovel_tilted", bottom: center - [0, 73 * scale], scale: scale,
                           alpha: fade, rotation: rotation)
    }
}
