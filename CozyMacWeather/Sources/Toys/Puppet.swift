import AppKit
import QuartzCore

// A 2D cut-out puppet: the man and the woman are the characters from the design sheet, cut into parts (head,
// pompom, torso, scarf tail, upper arm, forearm, mitten or fist, thigh, boot) by `scripts/make_rig.py`. The parts
// rotate around real joints like a cut-out animated film; arms reach the shovel and feet stay planted through
// two-bone inverse kinematics. Everything is drawn once and only moved per frame.
//
// Units are points at 1x: the puppet stands with its feet at the origin, facing +x, about 61 pt tall.

enum PuppetStyle: Hashable {
    case man, woman
    var name: String { self == .man ? "man" : "woman" }
}

enum PuppetPart: CaseIterable {
    // back to front
    case armFar, forearmFar, handFar, thighFar, bootFar, thighNear, bootNear, torso, scarfTail, head, pompom
    case shovelUpright, shovel, load, gripFar, armNear, forearmNear, handNear, gripNear
    case upper   // the design's standing figure without its legs (walking: the legs step under it)
    case sprite  // one of the design's whole drawings (shovelling, cross, falling, lying)
}

// MARK: - Rig

/// The cut-out parts of one character and its skeleton, from `Sprites/rig/rig.json`.
final class RigModel: @unchecked Sendable {
    /// Design pixels → points: the design draws the figure ~435 px tall.
    static let scale: CGFloat = 0.14
    /// Pixels kept per point (sharp on Retina, light in memory).
    static let density: CGFloat = 3

    struct Part {
        let image: CGImage
        let size: CGSize                 // points
        let pivot: CGPoint               // points from the image's bottom-left, y up
        let joints: [String: CGPoint]    // points from the pivot, y up
        /// Direction from the pivot to the part's first joint as drawn (radians, y up): the bone at rest.
        var rest: CGFloat { joints.values.first.map { atan2($0.y, $0.x) } ?? -.pi / 2 }
    }

    let parts: [String: Part]
    /// A theme's costume: other drawings for some parts (same size, pivot and joints), by costume then part name.
    let costumes: [String: [String: CGImage]]

    /// The design's other drawings of this character: picture, size (points) and the point that goes on the ground
    /// (or that it turns around, in the air), from the bottom-left, y up.
    struct Pose { let image: CGImage; let size: CGSize; let anchor: CGPoint; let airborne: Bool }
    let poses: [String: Pose]
    /// The same drawings in a theme's costume (rig/poses/<style>_<pose>_<costume>.png), by costume then pose.
    let costumePoses: [String: [String: Pose]]
    // Skeleton, torso frame: origin between the hips, y up.
    let neck, scarfKnot, shoulderNear, shoulderFar, hipNear, hipFar: CGPoint
    let thigh, shin, upperArm, forearm: CGFloat
    let hipHeight: CGFloat
    /// The fist: where the stick passes through it, seen from the wrist, with the stick upright.
    let gripOffset: CGPoint

    static let man = RigModel(.man)
    static let woman = RigModel(.woman)
    static func of(_ style: PuppetStyle) -> RigModel { style == .man ? man : woman }

    private init(_ style: PuppetStyle) {
        let k = Self.scale
        var parts: [String: Part] = [:]
        let json = AppResource.url("Sprites/rig/rig.json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let entries = json[style.name] as? [String: [String: Any]] ?? [:]
        let mirrored = Set(json["mirrorFar"] as? [String] ?? [])
        func pair(_ v: Any?) -> CGPoint {
            let a = (v as? [NSNumber])?.map { CGFloat($0.doubleValue) } ?? [0, 0]
            return CGPoint(x: a.first ?? 0, y: a.count > 1 ? a[1] : 0)
        }
        for (name, entry) in entries {
            guard let url = AppResource.url("Sprites/rig/\(style.name)_\(name).png"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let full = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            let px = pair(entry["size"]), pivotPx = pair(entry["pivot"])
            let size = CGSize(width: px.x * k, height: px.y * k)
            let pivot = CGPoint(x: pivotPx.x * k, y: (px.y - pivotPx.y) * k)
            var joints: [String: CGPoint] = [:]
            for (j, v) in entry["joints"] as? [String: Any] ?? [:] {
                let p = pair(v)
                joints[j] = CGPoint(x: (p.x - pivotPx.x) * k, y: (pivotPx.y - p.y) * k)
            }
            let image = Self.resample(full, to: size, mirror: false)
            parts[name] = Part(image: image, size: size, pivot: pivot, joints: joints)
            if mirrored.contains(name) { // the far arm: the same art mirrored, rounded shoulder outwards
                parts[name + "Far"] = Part(image: Self.resample(full, to: size, mirror: true), size: size,
                                           pivot: CGPoint(x: size.width - pivot.x, y: pivot.y),
                                           joints: joints.mapValues { CGPoint(x: -$0.x, y: $0.y) })
            }
        }
        // The work shovel (3/4 view, D handle) is a prop from the same sheet: its blade tip is the pivot.
        if let url = AppResource.url("Sprites/npcs_props/shovel_tilted.png"),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let full = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            let tip = CGPoint(x: 27, y: 134), grip = CGPoint(x: 95, y: 6) // design pixels, y down
            let kw = Self.workShovelLength / hypot(grip.x - tip.x, grip.y - tip.y)
            let size = CGSize(width: CGFloat(full.width) * kw, height: CGFloat(full.height) * kw)
            let pivot = CGPoint(x: tip.x * kw, y: (CGFloat(full.height) - tip.y) * kw)
            let handle = CGPoint(x: (grip.x - tip.x) * kw, y: (tip.y - grip.y) * kw)
            parts["workShovel"] = Part(image: Self.resample(full, to: size, mirror: false), size: size, pivot: pivot,
                                       joints: ["handle": handle])
            parts["workShovelMirrored"] = Part(image: Self.resample(full, to: size, mirror: true), size: size,
                                               pivot: CGPoint(x: size.width - pivot.x, y: pivot.y),
                                               joints: ["handle": CGPoint(x: -handle.x, y: handle.y)])
        }
        parts["load"] = Self.snowLoad()
        self.parts = parts
        var costumes: [String: [String: CGImage]] = [:]
        for costume in ["rain", "easter", "valentine", "halloween", "thanksgiving", "stpatrick", "summer"] {
            var images: [String: CGImage] = [:]
            for name in entries.keys {
                guard let part = parts[name], let url = AppResource.url("Sprites/rig/\(style.name)_\(name)_\(costume).png"),
                      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let full = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
                images[name] = Self.resample(full, to: part.size, mirror: false)
                if mirrored.contains(name) { images[name + "Far"] = Self.resample(full, to: part.size, mirror: true) }
            }
            costumes[costume] = images
        }
        self.costumes = costumes
        var poses: [String: Pose] = [:]
        let poseScale = k * CGFloat((json["poseScale"] as? NSNumber)?.doubleValue ?? 2)
        for (name, entry) in (json["poses"] as? [String: Any])?[style.name] as? [String: [String: Any]] ?? [:] {
            guard let path = entry["sprite"] as? String, let url = AppResource.url("Sprites/\(path).png"),
                  let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
            let px = pair(entry["size"]), a = pair(entry["anchor"])
            poses[name] = Pose(image: image, size: CGSize(width: px.x * poseScale, height: px.y * poseScale),
                               anchor: CGPoint(x: a.x * poseScale, y: (px.y - a.y) * poseScale),
                               airborne: (entry["airborne"] as? Bool) ?? false)
        }
        self.poses = poses
        let poseMeta = AppResource.url("Sprites/rig/poses/poses.json").flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: [String: Any]] } ?? [:]
        var costumePoses: [String: [String: Pose]] = [:]
        for costume in ["party", "rain", "easter", "valentine", "halloween", "thanksgiving", "stpatrick", "summer"] {
            var set: [String: Pose] = [:]
            for (name, base) in poses {
                let file = "\(style.name)_\(name)_\(costume)"
                guard let url = AppResource.url("Sprites/rig/poses/\(file).png"),
                      let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { continue }
                let entry = poseMeta[file] ?? [:]
                let px = entry["size"] != nil ? pair(entry["size"]) : CGPoint(x: image.width, y: image.height)
                let a = entry["anchor"] != nil ? pair(entry["anchor"])
                    : CGPoint(x: base.anchor.x / poseScale, y: px.y - base.anchor.y / poseScale)
                set[name] = Pose(image: image, size: CGSize(width: px.x * poseScale, height: px.y * poseScale),
                                 anchor: CGPoint(x: a.x * poseScale, y: (px.y - a.y) * poseScale), airborne: base.airborne)
            }
            costumePoses[costume] = set
        }
        self.costumePoses = costumePoses

        let torso = parts["torso"]?.joints ?? [:]
        let hn = torso["hipNear"] ?? .zero, hf = torso["hipFar"] ?? .zero
        let mid = CGPoint(x: (hn.x + hf.x) / 2, y: (hn.y + hf.y) / 2)
        func local(_ name: String) -> CGPoint { let p = torso[name] ?? .zero; return CGPoint(x: p.x - mid.x, y: p.y - mid.y) }
        neck = local("neck"); scarfKnot = local("scarf")
        shoulderNear = local("shoulder"); shoulderFar = local("shoulderFar")
        hipNear = local("hipNear"); hipFar = local("hipFar")
        let knee = parts["thighNear"]?.joints["knee"] ?? CGPoint(x: 0, y: -8)
        let foot = parts["bootNear"]?.joints["foot"] ?? CGPoint(x: 0, y: -6)
        let elbow = parts["upperArm"]?.joints["elbow"] ?? CGPoint(x: 0, y: -6)
        let wrist = parts["forearm"]?.joints["wrist"] ?? CGPoint(x: 0, y: -7)
        thigh = hypot(knee.x, knee.y); shin = hypot(foot.x, foot.y)
        upperArm = hypot(elbow.x, elbow.y); forearm = hypot(wrist.x, wrist.y)
        hipHeight = -(knee.y + foot.y)
        gripOffset = parts["grip"]?.joints["grip"] ?? CGPoint(x: 3.4, y: 0)
    }

    /// Length of the work shovel, blade tip to the end of the D handle.
    static let workShovelLength: CGFloat = 40

    private static func resample(_ image: CGImage, to size: CGSize, mirror: Bool) -> CGImage {
        let w = max(Int((size.width * density).rounded(.up)), 1), h = max(Int((size.height * density).rounded(.up)), 1)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.interpolationQuality = .high
        if mirror { ctx.translateBy(x: CGFloat(w), y: 0); ctx.scaleBy(x: -1, y: 1) }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage() ?? image
    }

    /// The scoop of snow riding on the blade, in the design's style: a white heap, pale blue shading, dark ink.
    private static func snowLoad() -> Part {
        let size = CGSize(width: 15, height: 9), d = density
        let ctx = CGContext(data: nil, width: Int(size.width * d), height: Int(size.height * d), bitsPerComponent: 8,
                            bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: d, y: d)
        let heap = CGMutablePath()
        for (x, y, r) in [(3.4, 2.6, 2.4), (6.0, 3.6, 3.1), (9.2, 3.4, 2.8), (11.6, 2.4, 2.1), (7.4, 5.4, 2.4), (4.8, 4.6, 2.0)] {
            heap.addEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
        heap.addRect(CGRect(x: 1.2, y: 0.8, width: 12.6, height: 2))
        let ink = CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 1)
        ctx.addPath(heap); ctx.setStrokeColor(ink); ctx.setLineWidth(1.9); ctx.setLineJoin(.round); ctx.strokePath()
        ctx.addPath(heap); ctx.setFillColor(CGColor(srgbRed: 0.97, green: 0.98, blue: 1, alpha: 1)); ctx.fillPath()
        ctx.saveGState(); ctx.addPath(heap); ctx.clip()
        ctx.setFillColor(CGColor(srgbRed: 0.76, green: 0.85, blue: 0.95, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: 15, height: 2.4))
        ctx.setFillColor(CGColor(srgbRed: 0.84, green: 0.90, blue: 0.97, alpha: 1)); ctx.fillEllipse(in: CGRect(x: 8.4, y: 3.2, width: 3.2, height: 1.6))
        ctx.restoreGState()
        return Part(image: ctx.makeImage()!, size: size, pivot: CGPoint(x: 7.5, y: 0.6), joints: [:])
    }
}

/// Skeleton shared by the motions (the man's; the woman's differs by a hair and is solved with her own).
enum Rig {
    static var hipHeight: CGFloat { RigModel.man.hipHeight }
    static var thigh: CGFloat { RigModel.man.thigh }
    static var shin: CGFloat { RigModel.man.shin }
    static var shoulderNear: CGPoint { RigModel.man.shoulderNear }
    static var shoulderFar: CGPoint { RigModel.man.shoulderFar }
    static var stance: CGFloat { RigModel.man.hipFar.x }   // half the distance between the feet when standing
    static let ankle: CGFloat = 0                           // feet targets are the soles
}

// MARK: - Pose and solver

/// Everything the solver needs for one frame, in puppet units (feet at the origin, facing +x).
struct PuppetPose {
    var hip = CGPoint(x: 0, y: Rig.hipHeight)
    var lean: CGFloat = 0                 // torso, radians, + = forward
    var head: CGFloat = 0                 // extra head pitch, + = looking down
    var footNear = CGPoint(x: -Rig.stance - 0.5, y: 0), footFar = CGPoint(x: Rig.stance - 0.3, y: 0)
    var footPitch: (near: CGFloat, far: CGFloat) = (0, 0)
    var handNear: CGPoint?, handFar: CGPoint?          // wrist targets for free hands; nil lets the arm hang
    var armSwing: (near: CGFloat, far: CGFloat) = (0.05, -0.05)
    var shovel: (blade: CGPoint, angle: CGFloat)?      // blade tip and the direction of the handle from it
    var upright = false                   // the shovel standing on its blade (the leaning pose), not the work grip
    var holdNear: CGFloat?, holdFar: CGFloat?          // where each fist holds the handle, points from the blade
    var load: CGFloat = 0
    var loadSize: CGFloat = 1             // how big the heap of snow on the blade is
    var scarf: CGFloat = 0                // scarf tail swing, radians
    var pompom: CGFloat = 0               // pompom swing, radians
    var body: CGFloat = 0                 // whole-puppet roll around the hip (falls, lying down)
    var blink: CGFloat = 0                // 1 = eyes shut
    var shovelBehind = false              // carried over the shoulder: drawn behind the body
    /// Exactly the design: `upper` draws its standing figure with only the legs moving under it; `sprite` shows one
    /// of its whole drawings, turned by `body` around its ground point and moved by `spriteOffset`.
    var upper = false
    var sprite: String?
    var spriteOffset = CGPoint.zero

    /// In-between of two poses, so a character never snaps from one action to the next. Hands and feet travel in
    /// a straight line between their places; a hand that holds the shovel in only one of the poses lets go (or
    /// takes hold) half-way.
    static func blend(_ a: PuppetPose, _ b: PuppetPose, _ t: CGFloat) -> PuppetPose {
        if t <= 0 { return a }
        if t >= 1 { return b }
        func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { x + (y - x) * t }
        func mix(_ p: CGPoint, _ q: CGPoint) -> CGPoint { CGPoint(x: mix(p.x, q.x), y: mix(p.y, q.y)) }
        func angle(_ x: CGFloat, _ y: CGFloat) -> CGFloat { // the short way round
            var d = y - x
            while d > .pi { d -= 2 * .pi }
            while d < -.pi { d += 2 * .pi }
            return x + d * t
        }
        var out = b
        out.hip = mix(a.hip, b.hip); out.lean = mix(a.lean, b.lean); out.head = mix(a.head, b.head)
        out.footNear = mix(a.footNear, b.footNear); out.footFar = mix(a.footFar, b.footFar)
        out.footPitch = (mix(a.footPitch.near, b.footPitch.near), mix(a.footPitch.far, b.footPitch.far))
        out.armSwing = (mix(a.armSwing.near, b.armSwing.near), mix(a.armSwing.far, b.armSwing.far))
        out.scarf = mix(a.scarf, b.scarf); out.pompom = mix(a.pompom, b.pompom); out.body = angle(a.body, b.body)
        out.load = t < 0.5 ? a.load : b.load
        out.blink = max(a.blink, b.blink)
        if let sa = a.shovel, let sb = b.shovel, a.upright == b.upright {
            out.shovel = (mix(sa.blade, sb.blade), angle(sa.angle, sb.angle))
            out.holdNear = a.holdNear.flatMap { x in b.holdNear.map { mix(x, $0) } } ?? (t < 0.5 ? a.holdNear : b.holdNear)
            out.holdFar = a.holdFar.flatMap { x in b.holdFar.map { mix(x, $0) } } ?? (t < 0.5 ? a.holdFar : b.holdFar)
        } else if t < 0.5 {
            out.shovel = a.shovel; out.upright = a.upright; out.holdNear = a.holdNear; out.holdFar = a.holdFar
            out.shovelBehind = a.shovelBehind
        }
        if let ha = a.handNear ?? (a.holdNear == nil ? nil : a.grip(a.holdNear!)), let hb = b.handNear, out.holdNear == nil { out.handNear = mix(ha, hb) }
        if let ha = a.handFar ?? (a.holdFar == nil ? nil : a.grip(a.holdFar!)), let hb = b.handFar, out.holdFar == nil { out.handFar = mix(ha, hb) }
        return out
    }

    /// A point on the handle, `along` points from the blade tip.
    func grip(_ along: CGFloat) -> CGPoint? {
        shovel.map { CGPoint(x: $0.blade.x + cos($0.angle) * along, y: $0.blade.y + sin($0.angle) * along) }
    }
}

struct PartPlacement {
    var position: CGPoint
    var angle: CGFloat
    var alpha: CGFloat = 1
    var behind = false
    var blink: CGFloat = 0     // head only: eyes shut
    var scale: CGFloat = 1
    var sprite: String?        // .sprite only: which drawing
}

enum PuppetSolver {
    /// Two-bone IK: the middle joint for a limb from `a` reaching for `t`, bending to `bend` (+1 = counter-clockwise).
    static func joint(_ a: CGPoint, _ t: CGPoint, _ l1: CGFloat, _ l2: CGFloat, bend: CGFloat) -> CGPoint {
        let dx = t.x - a.x, dy = t.y - a.y
        let d = min(max(hypot(dx, dy), abs(l1 - l2) + 0.01), l1 + l2 - 0.001)
        let cosA = (l1 * l1 + d * d - l2 * l2) / (2 * l1 * d)
        let angle = atan2(dy, dx) + bend * acos(min(max(cosA, -1), 1))
        return CGPoint(x: a.x + cos(angle) * l1, y: a.y + sin(angle) * l1)
    }

    static func rotate(_ p: CGPoint, _ a: CGFloat) -> CGPoint {
        CGPoint(x: p.x * cos(a) - p.y * sin(a), y: p.x * sin(a) + p.y * cos(a))
    }

    static func add(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func sub(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    static func direction(_ a: CGPoint, _ b: CGPoint) -> CGFloat { atan2(b.y - a.y, b.x - a.x) }

    /// A fist holds a stick either way round: turn it the short way so it never ends up upside down.
    static func fistAngle(_ stick: CGFloat) -> CGFloat {
        var a = stick - .pi / 2
        while a > .pi / 2 { a -= .pi }
        while a <= -.pi / 2 { a += .pi }
        return a
    }

    static func solve(_ pose: PuppetPose, rig: RigModel = .man) -> [PuppetPart: PartPlacement] {
        var out: [PuppetPart: PartPlacement] = [:]
        func rest(_ name: String) -> CGFloat { rig.parts[name]?.rest ?? -.pi / 2 }
        let torsoAngle = -pose.lean
        func onTorso(_ p: CGPoint) -> CGPoint { add(pose.hip, rotate(p, torsoAngle)) }
        if let sprite = pose.sprite { // one of the design's drawings, as drawn
            out[.sprite] = PartPlacement(position: pose.spriteOffset, angle: pose.body, sprite: sprite)
            return out
        }
        if pose.upper { // the design's standing figure; only the legs move
            out[.upper] = PartPlacement(position: pose.hip, angle: torsoAngle, blink: pose.blink)
            for near in [true, false] {
                let hip = onTorso(near ? rig.hipNear : rig.hipFar)
                let foot = near ? pose.footNear : pose.footFar
                let knee = joint(hip, foot, rig.thigh, rig.shin, bend: 1)
                let (thigh, boot) = near ? ("thighNear", "bootNear") : ("thighFar", "bootFar")
                out[near ? .thighNear : .thighFar] = PartPlacement(position: hip, angle: direction(hip, knee) - rest(thigh))
                out[near ? .bootNear : .bootFar] = PartPlacement(position: knee, angle: direction(knee, foot) - rest(boot)
                                                                 + (near ? pose.footPitch.near : pose.footPitch.far))
            }
            return out
        }
        let neck = onTorso(rig.neck)
        out[.torso] = PartPlacement(position: neck, angle: torsoAngle)
        let headAngle = torsoAngle - pose.head
        out[.head] = PartPlacement(position: neck, angle: headAngle, blink: pose.blink)
        if let pom = rig.parts["head"]?.joints["pompom"] {
            out[.pompom] = PartPlacement(position: add(neck, rotate(pom, headAngle)), angle: headAngle + pose.pompom)
        }
        out[.scarfTail] = PartPlacement(position: onTorso(rig.scarfKnot), angle: torsoAngle * 0.4 + pose.scarf)

        for near in [true, false] {
            // Legs: hip -> knee (bends forward) -> sole, planted on the foot target.
            let hip = onTorso(near ? rig.hipNear : rig.hipFar)
            let foot = near ? pose.footNear : pose.footFar
            let knee = joint(hip, foot, rig.thigh, rig.shin, bend: 1)
            let (thigh, boot) = near ? ("thighNear", "bootNear") : ("thighFar", "bootFar")
            out[near ? .thighNear : .thighFar] = PartPlacement(position: hip, angle: direction(hip, knee) - rest(thigh))
            out[near ? .bootNear : .bootFar] = PartPlacement(position: knee, angle: direction(knee, foot) - rest(boot)
                                                             + (near ? pose.footPitch.near : pose.footPitch.far))

            // Arms: shoulder -> elbow (bends down and back) -> wrist: holding the shovel, reaching, or hanging.
            let shoulder = onTorso(near ? rig.shoulderNear : rig.shoulderFar)
            let suffix = near ? "" : "Far"
            let hold = near ? pose.holdNear : pose.holdFar
            var wrist: CGPoint
            var fist: CGFloat?
            if let hold, let s = pose.shovel, var at = pose.grip(hold) {
                // Out of reach: the fist slides along the handle to the nearest point it can hold.
                let reach = (rig.upperArm + rig.forearm) * 0.96
                if hypot(at.x - shoulder.x, at.y - shoulder.y) > reach {
                    let d = CGPoint(x: cos(s.angle), y: sin(s.angle))
                    let length = pose.upright ? 38 : RigModel.workShovelLength
                    var best = hold, bestGap = CGFloat.infinity
                    for step in 0...40 {
                        let u = 6 + (length - 7) * CGFloat(step) / 40
                        let p = CGPoint(x: s.blade.x + d.x * u, y: s.blade.y + d.y * u)
                        let gap = max(hypot(p.x - shoulder.x, p.y - shoulder.y) - reach, 0) * 100 + abs(u - hold)
                        if gap < bestGap { bestGap = gap; best = u }
                    }
                    at = CGPoint(x: s.blade.x + d.x * best, y: s.blade.y + d.y * best)
                }
                let a = fistAngle(s.angle)
                fist = a
                wrist = sub(at, rotate(rig.gripOffset, a))
                out[near ? .gripNear : .gripFar] = PartPlacement(position: wrist, angle: a)
            } else if let target = near ? pose.handNear : pose.handFar {
                wrist = target
            } else {
                let a = -.pi / 2 + (near ? pose.armSwing.near : pose.armSwing.far) + torsoAngle * 0.3
                let reach = (rig.upperArm + rig.forearm) * 0.97
                wrist = CGPoint(x: shoulder.x + cos(a) * reach, y: shoulder.y + sin(a) * reach)
            }
            let elbow = joint(shoulder, wrist, rig.upperArm, rig.forearm, bend: near ? -1 : -1)
            let forearmDir = direction(elbow, wrist)
            wrist = add(elbow, CGPoint(x: cos(forearmDir) * rig.forearm, y: sin(forearmDir) * rig.forearm)) // out of reach: falls short
            out[near ? .armNear : .armFar] = PartPlacement(position: shoulder, angle: direction(shoulder, elbow) - rest("upperArm" + suffix))
            out[near ? .forearmNear : .forearmFar] = PartPlacement(position: elbow, angle: forearmDir - rest("forearm" + suffix))
            if fist == nil {
                out[near ? .handNear : .handFar] = PartPlacement(position: wrist, angle: forearmDir - rest("forearm" + suffix))
            } else if var g = out[near ? .gripNear : .gripFar] {
                g.position = wrist // the fist follows the arm if the stick was out of reach
                out[near ? .gripNear : .gripFar] = g
            }
        }
        if let s = pose.shovel {
            if pose.upright, let upright = rig.parts["shovel"], let blade = upright.joints["blade"] {
                let a = s.angle - .pi / 2 // drawn standing up
                out[.shovelUpright] = PartPlacement(position: sub(s.blade, rotate(blade, a)), angle: a)
            } else {
                // The 3/4 work shovel: mirrored when the handle points back, so the blade's open side faces up.
                let back = cos(s.angle) < 0
                let art = rig.parts[back ? "workShovelMirrored" : "workShovel"]
                let a = s.angle - (art?.rest ?? 0)
                out[.shovel] = PartPlacement(position: s.blade, angle: a, alpha: back ? -1 : 1) // alpha < 0 marks mirrored
                let center = add(s.blade, rotate(CGPoint(x: 4.5, y: 0), s.angle))
                out[.load] = PartPlacement(position: add(center, CGPoint(x: 0, y: 1.2)), angle: sin(s.angle) * 0.25, alpha: pose.load,
                                           scale: pose.loadSize)
            }
        }
        if pose.shovelBehind { // marks: the layer goes behind the body
            for part in [PuppetPart.shovel, .load] where out[part] != nil { out[part]!.behind = true }
        }
        if pose.body != 0 { // roll the whole puppet around the hip
            for (part, var placement) in out {
                placement.position = add(pose.hip, rotate(sub(placement.position, pose.hip), pose.body))
                placement.angle += pose.body
                out[part] = placement
            }
        }
        return out
    }
}

// MARK: - Motions

enum PuppetMotion {
    // Every pose is the design itself: its standing figure (with the legs stepping under it when it walks) or one
    // of its whole drawings. Between drawings the puppet cross-fades; the drawings are moved, tilted and nudged
    // so the action reads as motion.

    /// Shovelling loop, `t` in 0..<1: dig in (snow comes onto the blade at `scoop`), lift and carry it, heave it
    /// forward (it leaves the blade at `release`), stand.
    static let release: CGFloat = 0.70
    static let scoop: CGFloat = 0.30
    static let holdLow: CGFloat = 21, holdHigh: CGFloat = 37

    private static func ease(_ x: CGFloat) -> CGFloat { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }

    /// The design's standing figure: legs at rest, breathing.
    static func idle(_ clock: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.upper = true
        pose.hip.y += sin(clock * 2.2) * 0.18
        return pose
    }

    static func lookingAround(_ clock: CGFloat) -> PuppetPose { idle(clock) }
    static func warmingHands(_ clock: CGFloat) -> PuppetPose { idle(clock) }

    /// A step cycle (`q` in cycles): the planted foot stays put while the body passes over it, the other one lifts,
    /// swings forward and lands; the sole tips up at the toe-off.
    private static func step(_ q: CGFloat, stride: CGFloat, from x0: CGFloat, lift: CGFloat) -> (CGPoint, CGFloat) {
        let q = q - q.rounded(.down)
        if q < 0.5 { return (CGPoint(x: x0 + stride * (0.5 - q * 2) * 0.5, y: 0), 0) }
        let u = (q - 0.5) * 2
        let x = x0 + stride * (-0.5 + (1 - cos(u * .pi)) / 2) * 0.5
        return (CGPoint(x: x, y: sin(u * .pi) * lift), -sin(u * .pi) * 0.22)
    }

    /// Walking: the design's figure exactly as drawn, carried along by its legs; it dips as each foot lands.
    static func walking(_ phase: CGFloat, stride: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.upper = true
        let p = phase - phase.rounded(.down)
        let (fn, pn) = step(p, stride: stride, from: -Rig.stance - 0.5, lift: 2.2)
        let (ff, pf) = step(p + 0.5, stride: stride, from: Rig.stance - 0.3, lift: 2.2)
        pose.footNear = fn; pose.footFar = ff; pose.footPitch = (pn, pf)
        let bob = (1 - cos(p * .pi * 4)) / 2 // 0 at each landing, 1 as the body passes over the foot
        pose.hip = CGPoint(x: 0, y: Rig.hipHeight - 0.8 + bob * 0.9)
        pose.lean = 0.03 + sin(p * .pi * 4) * 0.012
        return pose
    }

    static func pushing(_ phase: CGFloat, stride: CGFloat) -> PuppetPose { walking(phase, stride: stride) }

    static func shovelling(_ t: CGFloat, clock: CGFloat) -> PuppetPose {
        let t = t - t.rounded(.down)
        var pose = PuppetPose()
        switch t {
        case ..<0.08:
            return idle(clock)
        case ..<0.42: // digs in: pushes the blade forward into the snow
            pose.sprite = "scoop"
            let u = ease((t - 0.08) / 0.34)
            pose.spriteOffset = CGPoint(x: 0.6 + u * 1.8, y: 0)
            pose.body = -0.02 * sin(u * .pi)
        case ..<0.62: // lifts the load
            pose.sprite = "carry"
            let u = ease((t - 0.42) / 0.2)
            pose.spriteOffset = CGPoint(x: 1.2, y: u * 1.2)
            pose.body = 0.03 * u
        case ..<0.76: // heaves it forward: the snow flies off the blade
            pose.sprite = "carry"
            let u = (t - 0.62) / 0.14
            pose.spriteOffset = CGPoint(x: 1.2 + sin(u * .pi) * 2.2, y: 1.2 - u * 1.2)
            pose.body = 0.03 - sin(min(u * 1.3, 1) * .pi) * 0.16
        default:
            return idle(clock)
        }
        return pose
    }

    /// The design's throw (arm out): also how it waves from a window.
    static func throwing(_ clock: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.sprite = "throw"
        return pose
    }

    static func waving(_ clock: CGFloat) -> PuppetPose {
        var pose = throwing(clock)
        pose.body = sin(clock * 6) * 0.07
        return pose
    }

    /// Cross: the design's angry drawing, shaking with rage.
    static func angry(_ clock: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.sprite = "angry"
        pose.spriteOffset = CGPoint(x: sin(clock * 34) * 0.45, y: abs(sin(clock * 17)) * 0.4)
        return pose
    }

    /// Lifted by the mouse: the design's stumbling drawing, swinging (the engine sets the swing in `body`).
    static func dangling(_ clock: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.sprite = "stumble"
        pose.body = sin(clock * 5) * 0.12
        return pose
    }

    /// In the air: the design's falling drawing, turning as it tumbles.
    static func flailing(_ clock: CGFloat, spin: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.sprite = "fall"
        pose.body = spin
        return pose
    }

    /// Lying in the snow where it fell (the design's drawing).
    static func lying(_ clock: CGFloat) -> PuppetPose {
        var pose = PuppetPose()
        pose.sprite = "lying"
        return pose
    }

    /// Getting up: still lying, then scrambling (the stumbling drawing, righting itself), then standing.
    static func gettingUp(_ u: CGFloat, clock: CGFloat) -> PuppetPose {
        if u < 0.35 { return lying(clock) }
        if u < 0.72 {
            var pose = PuppetPose()
            pose.sprite = "stumble"
            let v = ease((u - 0.35) / 0.37)
            pose.body = 0.5 * (1 - v)
            pose.spriteOffset = CGPoint(x: 0, y: 20 + 8 * v)
            return pose
        }
        return idle(clock)
    }

    /// Landing on its feet: the knees take it (the hips dip and come back up).
    static func landing(_ u: CGFloat, clock: CGFloat) -> PuppetPose {
        var pose = idle(clock)
        let dip = sin(min(u, 1) * .pi) * (1 - u * 0.3)
        pose.hip.y -= 3.2 * dip
        pose.lean = 0.12 * dip
        return pose
    }
}

// MARK: - Layers

/// The puppet as Core Animation layers: one layer per part, re-posed each frame.
/// What the characters wear for a theme.
enum PuppetCostume {
    case none, party, rain, easter, valentine, halloween, thanksgiving, stpatrick, summer
    static func of(_ theme: Theme?) -> PuppetCostume {
        switch theme {
        case .newYear: .party; case .rain: .rain; case .easter: .easter; case .valentine: .valentine; case .halloween: .halloween
        case .thanksgiving: .thanksgiving; case .stPatrick: .stpatrick; case .summer: .summer
        default: .none
        }
    }
    /// Its drawings' suffix (rig/<style>_<part>_<name>.png).
    var name: String? {
        switch self { case .party: "party"; case .rain: "rain"; case .easter: "easter"; case .valentine: "valentine"; case .halloween: "halloween"
        case .thanksgiving: "thanksgiving"; case .stpatrick: "stpatrick"; case .summer: "summer"; case .none: nil }
    }
}

final class PuppetLayer: CALayer {
    private var parts: [PuppetPart: CALayer] = [:]
    private var lids: [CALayer] = []
    private var mirroredShovel: CGImage?, plainShovel: CGImage?
    private(set) var puppetStyle: PuppetStyle?
    private(set) var rig: RigModel = .man

    private static let art: [PuppetPart: String] = [
        .armFar: "upperArmFar", .forearmFar: "forearmFar", .handFar: "mittenFar", .gripFar: "grip",
        .thighFar: "thighFar", .bootFar: "bootFar", .thighNear: "thighNear", .bootNear: "bootNear",
        .torso: "torso", .scarfTail: "scarf", .head: "head", .pompom: "pompom",
        .shovelUpright: "shovel", .shovel: "workShovel", .load: "load",
        .armNear: "upperArm", .forearmNear: "forearm", .handNear: "mitten", .gripNear: "grip",
        .upper: "upper",
    ]
    private var spriteName: String?
    private var lastMode = 0
    private var costume: PuppetCostume = .none
    private var umbrella: CALayer?

    private static func load(_ path: String) -> CGImage? {
        AppResource.url("Sprites/\(path).png").flatMap { CGImageSourceCreateWithURL($0 as CFURL, nil) }
            .flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
    }
    private static let partyHat = load("newyear/party_hat")
    private static let partyUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_newyear"), .woman: load("rig/woman_upper_newyear")]
        .compactMapValues { $0 }
    private static let rainUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_rain"), .woman: load("rig/woman_upper_rain")]
        .compactMapValues { $0 }
    private static let heldUmbrella = load("rain/umbrella_held")
    private static let easterUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_easter"), .woman: load("rig/woman_upper_easter")]
        .compactMapValues { $0 }
    private static let bunnyEars = load("easter/bunny_ears")
    private static let valentineUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_valentine"), .woman: load("rig/woman_upper_valentine")]
        .compactMapValues { $0 }
    private static let pomHeart = load("valentine/pom_heart")
    private static let halloweenUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_halloween"), .woman: load("rig/woman_upper_halloween")]
        .compactMapValues { $0 }
    private static let pomBat = load("halloween/pom_bat"), witchHat = load("halloween/pom_witch")
    private static let thanksgivingUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_thanksgiving"), .woman: load("rig/woman_upper_thanksgiving")]
        .compactMapValues { $0 }
    private static let pomLeaf = load("thanksgiving/pom_leaf")
    private static let stpatrickUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_stpatrick"), .woman: load("rig/woman_upper_stpatrick")]
        .compactMapValues { $0 }
    private static let pomClover = load("stpatrick/pom_clover")
    private static let summerUpper: [PuppetStyle: CGImage] = [.man: load("rig/man_upper_summer"), .woman: load("rig/woman_upper_summer")]
        .compactMapValues { $0 }
    private static let strawHat = load("summer/pom_straw")

    /// The theme's costume. New Year's Eve: a cone hat on the beanie where the pompom was, and a glass of champagne
    /// in the hand instead of the shovel. Rain: he holds up an umbrella, she wears a yellow raincoat and rain hat.
    /// (The standing figure is the costume drawing; the jointed parts get the costume's drawings too.)
    func dress(_ costume: PuppetCostume) {
        guard costume != self.costume, let style = puppetStyle, let pom = parts[.pompom], let art = rig.parts["pompom"] else { return }
        self.costume = costume
        spriteName = nil // a whole drawing on show: the costume's one next frame
        let drawings = costume.name.flatMap { rig.costumes[$0] } ?? [:]
        for (part, layer) in parts where part != .shovel && part != .sprite && part != .upper && part != .pompom {
            guard let name = Self.art[part], let a = rig.parts[name] else { continue }
            layer.contents = drawings[name] ?? a.image
        }
        if let upper = parts[.upper] {
            let own = rig.parts["upper"]?.image
            switch costume {
            case .party: upper.contents = Self.partyUpper[style] ?? own
            case .rain: upper.contents = Self.rainUpper[style] ?? own
            case .easter: upper.contents = Self.easterUpper[style] ?? own
            case .valentine: upper.contents = Self.valentineUpper[style] ?? own
            case .halloween: upper.contents = Self.halloweenUpper[style] ?? own
            case .thanksgiving: upper.contents = Self.thanksgivingUpper[style] ?? own
            case .stpatrick: upper.contents = Self.stpatrickUpper[style] ?? own
            case .summer: upper.contents = Self.summerUpper[style] ?? own
            case .none: upper.contents = own
            }
        }
        if costume == .party, let hat = Self.partyHat {
            pom.contents = hat
            pom.bounds = CGRect(x: 0, y: 0, width: 8.5, height: 8.5 * 110 / 90)
            pom.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        } else if costume == .summer, let hat = Self.strawHat {
            pom.contents = hat
            pom.bounds = CGRect(x: 0, y: 0, width: 19, height: 19 * 62 / 120)
            pom.anchorPoint = CGPoint(x: 0.55, y: 0.45)
        } else if costume == .halloween, let image = style == .woman ? Self.witchHat : Self.pomBat {
            pom.contents = image
            let w: CGFloat = style == .woman ? 15 : 11
            pom.bounds = CGRect(x: 0, y: 0, width: w, height: w * CGFloat(image.height) / CGFloat(image.width))
            pom.anchorPoint = CGPoint(x: style == .woman ? 0.45 : 0.5, y: style == .woman ? 0.18 : 0.3)
        } else if costume == .thanksgiving || costume == .stpatrick, let leaf = costume == .stpatrick ? Self.pomClover : Self.pomLeaf {
            pom.contents = leaf
            pom.bounds = CGRect(x: 0, y: 0, width: 6.5, height: 6.5)
            pom.anchorPoint = CGPoint(x: 0.5, y: 0.2)
        } else if costume == .valentine, let heart = Self.pomHeart {
            pom.contents = heart
            pom.bounds = CGRect(x: 0, y: 0, width: 6.5, height: 6.5 * 56 / 60)
            pom.anchorPoint = CGPoint(x: 0.5, y: 0.25)
        } else if costume == .easter, let ears = Self.bunnyEars {
            pom.contents = ears
            pom.bounds = CGRect(x: 0, y: 0, width: 11, height: 11 * 74 / 70)
            pom.anchorPoint = CGPoint(x: 0.5, y: 0.12)
        } else {
            pom.contents = drawings["pompom"] ?? art.image
            pom.bounds = CGRect(origin: .zero, size: art.size)
            pom.anchorPoint = CGPoint(x: art.pivot.x / art.size.width, y: art.pivot.y / art.size.height)
        }
        umbrella?.removeFromSuperlayer()
        umbrella = nil
        if costume == .rain, style == .man, let upper = parts[.upper], let image = Self.heldUmbrella {
            // In his fist (design pixels 266, 231 of the standing figure), tipped over his head. The picture's canopy
            // is 166 of its 178 px; he grips the shaft at 190 px from its top, the crook hanging below his fist.
            let k: CGFloat = 60 / 166
            let layer = CALayer()
            layer.contents = image
            layer.contentsGravity = .resize
            layer.minificationFilter = .trilinear
            layer.bounds = CGRect(x: 0, y: 0, width: CGFloat(image.width) * k, height: CGFloat(image.height) * k)
            layer.anchorPoint = CGPoint(x: 88.5 / CGFloat(image.width), y: 1 - 190 / CGFloat(image.height))
            let s = RigModel.scale, h = (rig.parts["upper"]?.size.height ?? 62) / s
            layer.position = CGPoint(x: 266 * s, y: (h - 231) * s)
            layer.setAffineTransform(CGAffineTransform(rotationAngle: 0.24))
            upper.addSublayer(layer)
            umbrella = layer
        }
        if costume == .halloween, style == .woman, let upper = parts[.upper] { putOnWitchHat(on: upper) }
        if costume == .summer, let upper = parts[.upper] { putOnWitchHat(on: upper, image: Self.strawHat, width: 200, sit: 0.42) }
    }

    /// Halloween: the witch's tall hat sits on her beanie (too tall for the standing figure's own drawing).
    private func putOnWitchHat(on upper: CALayer, image: CGImage? = PuppetLayer.witchHat, width: CGFloat = 186, sit: CGFloat = 0.14) {
        guard let image else { return }
        let s = RigModel.scale
        let layer = CALayer()
        layer.contents = image
        layer.contentsGravity = .resize
        layer.minificationFilter = .trilinear
        let w = width * s // design pixels: wider than the beanie
        layer.bounds = CGRect(x: 0, y: 0, width: w, height: w * CGFloat(image.height) / CGFloat(image.width))
        layer.anchorPoint = CGPoint(x: 0.5, y: sit) // the middle of its brim
        let h = (rig.parts["upper"]?.size.height ?? 62) / s
        layer.position = CGPoint(x: 110 * s, y: (h - 50) * s)
        layer.setAffineTransform(CGAffineTransform(rotationAngle: 0.08))
        upper.addSublayer(layer)
        umbrella = layer // (taken off with the costume, like the umbrella)
    }

    /// Indoors (waving from a window) the umbrella is put away.
    var umbrellaOut = true { didSet { if umbrellaOut != oldValue { umbrella?.isHidden = !umbrellaOut } } }

    func configure(_ style: PuppetStyle, scale: CGFloat) {
        guard puppetStyle != style else { return }
        puppetStyle = style
        costume = .none
        umbrella = nil
        rig = .of(style)
        sublayers?.forEach { $0.removeFromSuperlayer() }
        parts = [:]
        lids = []
        for part in PuppetPart.allCases {
            guard let name = Self.art[part], let a = rig.parts[name] else { continue }
            let layer = CALayer()
            layer.contents = a.image
            layer.contentsGravity = .resize
            layer.minificationFilter = .trilinear
            layer.bounds = CGRect(origin: .zero, size: a.size)
            layer.anchorPoint = CGPoint(x: a.pivot.x / a.size.width, y: a.pivot.y / a.size.height)
            if part == .handFar || part == .armFar || part == .forearmFar { // the far side is in shadow
                let shade = CALayer()
                shade.frame = layer.bounds
                shade.backgroundColor = CGColor(srgbRed: 0.05, green: 0.04, blue: 0.16, alpha: 0.22)
                let mask = CALayer(); mask.frame = layer.bounds; mask.contents = a.image; mask.contentsGravity = .resize
                shade.mask = mask
                layer.addSublayer(shade)
            }
            addSublayer(layer)
            parts[part] = layer
        }
        plainShovel = rig.parts["workShovel"]?.image
        mirroredShovel = rig.parts["workShovelMirrored"]?.image
        let sprite = CALayer() // the design's whole drawings
        sprite.contentsGravity = .resize
        sprite.minificationFilter = .trilinear
        addSublayer(sprite)
        parts[.sprite] = sprite
        // Eyelids for blinking, riding on the head (and on the standing figure).
        for (holder, artName) in [(PuppetPart.head, "head"), (.upper, "upper")] {
            guard let head = parts[holder], let art = rig.parts[artName] else { continue }
            let lid = Self.eyelid(style)
            for eye in ["eyeNear", "eyeFar"] {
                guard let e = art.joints[eye] else { continue }
                let layer = CALayer()
                layer.contents = lid
                layer.contentsGravity = .resize
                layer.bounds = CGRect(x: 0, y: 0, width: 2.9, height: 3.1)
                layer.position = CGPoint(x: art.pivot.x + e.x, y: art.pivot.y + e.y + 0.1)
                layer.isHidden = true
                head.addSublayer(layer)
                lids.append(layer)
            }
        }
    }

    func apply(_ placements: [PuppetPart: PartPlacement]) {
        // Switching between the design's drawings (or to and from the walking figure): a quick cross-fade.
        let mode = placements[.sprite] != nil ? 2 : placements[.upper] != nil ? 1 : 0
        let name = placements[.sprite]?.sprite
        if mode != lastMode || (mode == 2 && name != spriteName), lastMode != 0 || mode != 0 {
            let fade = CATransition()
            fade.type = .fade
            fade.duration = 0.12
            add(fade, forKey: "pose")
        }
        lastMode = mode
        if let name, name != spriteName, let art = costume.name.flatMap({ rig.costumePoses[$0]?[name] }) ?? rig.poses[name],
           let layer = parts[.sprite] {
            spriteName = name
            layer.contents = art.image
            layer.bounds = CGRect(origin: .zero, size: art.size)
            layer.anchorPoint = CGPoint(x: art.anchor.x / art.size.width, y: art.anchor.y / art.size.height)
        }
        for (part, layer) in parts {
            guard var p = placements[part] else { layer.setHidden(true); continue }
            if part == .shovel { // the work shovel flips to face the way its handle points
                let mirrored = p.alpha < 0
                p.alpha = 1
                if let art = rig.parts[mirrored ? "workShovelMirrored" : "workShovel"] {
                    layer.contents = mirrored ? mirroredShovel : plainShovel
                    layer.anchorPoint = CGPoint(x: art.pivot.x / art.size.width, y: art.pivot.y / art.size.height)
                }
            }
            layer.setHidden(p.alpha <= 0.01) // (only what changed: a still figure sends nothing)
            layer.setOpacity(Float(p.alpha))
            layer.setPosition(p.position)
            layer.setZ(p.behind ? -1 : 0)
            layer.setAffine(CGAffineTransform(rotationAngle: p.angle).scaledBy(x: p.scale, y: p.scale))
            if part == .head || part == .upper {
                for lid in lids where lid.superlayer === layer { lid.setHidden(p.blink < 0.5) }
            }
        }
    }

    /// A shut eye: skin over the eye and the lash line curving down, like the design's ink.
    private static func eyelid(_ style: PuppetStyle) -> CGImage {
        let d: CGFloat = 8, w: CGFloat = 2.9, h: CGFloat = 3.1
        let ctx = CGContext(data: nil, width: Int(w * d), height: Int(h * d), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.scaleBy(x: d, y: d)
        let skin = style == .man ? CGColor(srgbRed: 253 / 255, green: 186 / 255, blue: 150 / 255, alpha: 1)
                                 : CGColor(srgbRed: 254 / 255, green: 188 / 255, blue: 154 / 255, alpha: 1)
        ctx.setFillColor(skin); ctx.fillEllipse(in: CGRect(x: 0.1, y: 0.1, width: w - 0.2, height: h - 0.2))
        ctx.setStrokeColor(CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 1))
        ctx.setLineWidth(0.55); ctx.setLineCap(.round)
        ctx.move(to: CGPoint(x: 0.4, y: h * 0.52)); ctx.addQuadCurve(to: CGPoint(x: w - 0.4, y: h * 0.52), control: CGPoint(x: w / 2, y: h * 0.18))
        ctx.strokePath()
        return ctx.makeImage()!
    }
}
