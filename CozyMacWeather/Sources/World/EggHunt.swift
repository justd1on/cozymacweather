import AppKit
import QuartzCore
import SwiftUI

// Easter's egg hunt. Now and then the Easter Bunny hops along the bottom of the screen and, hop by hop, tosses
// painted eggs up to their hiding places: on top of windows and widgets, on the Dock, next to files and folders.
// A counter at the top of the screen keeps score; click an egg to find it — and now and then a chick hatches out
// of it and hops away. Find them all and there's a little celebration.
// (On the main display; the eggs are drawn with what they lie on, so windows in front hide them.)

/// The score, shown by the counter at the top of the screen.
@MainActor @Observable
final class EggHuntBoard {
    static let shared = EggHuntBoard()
    var total = 0
    var found = 0
    var active = false
    var done: Bool { active && total > 0 && found >= total }
}

@MainActor
final class EggHunt {
    private struct Egg {
        let id = UUID()
        let layer: CALayer
        enum Spot { case surface(key: String, at: CGFloat), icon(String) }
        var spot: Spot
        var landed = false
    }

    private weak var characters: CharacterWindow?
    private let renderer: MetalRenderer
    private let size: CGSize
    private var eggs: [Egg] = []
    private var timer: Timer?
    private var nextHunt: CFTimeInterval = 0
    private var bunny: CALayer?
    private var counter: EggHuntCounter?

    init(characters: CharacterWindow, renderer: MetalRenderer, size: CGSize) {
        self.characters = characters
        self.renderer = renderer
        self.size = size
    }

    static let eggHeight: CGFloat = 18
    static let total = 8

    func setEnabled(_ on: Bool) {
        if on, timer == nil {
            nextHunt = CACurrentMediaTime() + .random(in: 90...240)
            #if DEBUG
            if CommandLine.arguments.contains("--hunt-now") { nextHunt = CACurrentMediaTime() + 1.5 } // dev aid
            #endif
            let t = Timer(timeInterval: 1.0 / 20, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !on, let t = timer {
            t.invalidate(); timer = nil
            end()
        }
    }

    /// Starts a hunt now (Theme Studio's "Egg Hunt").
    func start() {
        guard bunny == nil else { return }
        end()
        let board = EggHuntBoard.shared
        board.total = Self.total; board.found = 0; board.active = true
        showCounter()
        hop()
    }

    private func end() {
        eggs.forEach { $0.layer.removeFromSuperlayer() }
        eggs = []
        bunny?.removeFromSuperlayer(); bunny = nil
        EggHuntBoard.shared.active = false
        counter?.orderOut(nil)
    }

    private func tick() {
        let now = CACurrentMediaTime()
        if !EggHuntBoard.shared.active, bunny == nil, !CozyTV.quiet, now >= nextHunt {
            nextHunt = now + .random(in: 600...1200)
            start()
        }
        place()
    }

    // MARK: Hiding places

    private func key(_ s: WorldSurface) -> String? {
        switch s.kind {
        case .dock: "dock"
        case .floor: "floor"
        case .window(let w), .widget(let w): "w\(w.id)"
        case .island(let id): "i\(id.uuidString)"
        }
    }

    /// Eight places, as varied as the desktop allows: window and widget tops, beside files, the Dock.
    private func hidingPlaces() -> [Egg.Spot] {
        guard let layout = characters?.worldLayout else { return [] }
        var tops: [Egg.Spot] = []
        for s in layout.surfaces where s.from.y < size.height - 60 && s.to.x - s.from.x > 40 {
            guard let k = key(s) else { continue }
            switch s.kind {
            case .floor: continue
            case .dock: tops += [.surface(key: k, at: .random(in: 0.05...0.45)), .surface(key: k, at: .random(in: 0.55...0.95))]
            default: tops.append(.surface(key: k, at: .random(in: 0.1...0.9)))
            }
        }
        let icons: [Egg.Spot] = layout.icons.shuffled().prefix(3).map { .icon($0.name) }
        var spots = (tops.shuffled().prefix(Self.total - icons.count) + icons).shuffled()
        while spots.count < Self.total { spots.append(.surface(key: layout.surfaces.contains { key($0) == "dock" } ? "dock" : "floor", at: .random(in: 0.05...0.95))) }
        return Array(spots.prefix(Self.total))
    }

    /// Where a spot is now (display points, the egg's bottom), and the layer it's drawn in.
    private func resolve(_ spot: Egg.Spot) -> (CGPoint, CALayer)? {
        guard let characters, let layout = characters.worldLayout else { return nil }
        switch spot {
        case .surface(let k, let at):
            guard let s = layout.surfaces.first(where: { key($0) == k }) else { return nil }
            let x = s.from.x + (s.to.x - s.from.x) * at
            return (CGPoint(x: x, y: s.y(at: x) - 1), characters.layer(for: s))
        case .icon(let name):
            guard let icon = layout.icons.first(where: { $0.name == name }) else { return nil }
            return (CGPoint(x: icon.picture.maxX - 2, y: icon.picture.minY + 2), characters.layer(for: WorldSurface(kind: .floor, from: .zero, to: .zero)))
        }
    }

    private func place() {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        for egg in eggs where egg.landed {
            guard let (p, host) = resolve(egg.spot) else { egg.layer.isHidden = true; continue }
            egg.layer.isHidden = false
            if egg.layer.superlayer !== host { host.addSublayer(egg.layer) }
            egg.layer.position = CGPoint(x: p.x, y: p.y + Self.eggHeight / 2)
        }
        CATransaction.commit()
    }

    /// The eggs as clickable spots (see `CharacterWindow.propSpots`).
    func spots() -> [CharacterEngine.PropSpot] {
        eggs.filter { $0.landed && !$0.layer.isHidden }.compactMap { egg in
            guard let host = egg.layer.superlayer, let root = characters?.contentView?.layer else { return nil }
            let f = host.convert(egg.layer.frame, to: root)
            return CharacterEngine.PropSpot(id: egg.id, kind: "hunt:egg", frame: f.insetBy(dx: -4, dy: -4))
        }
    }

    // MARK: The bunny

    private func sprite(_ name: String) -> CGImage? { SpriteLibrary.image(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }

    private func hop() {
        guard let characters, let sit = sprite("easter/bunny"), let jump = sprite("easter/bunny_hop") else { return }
        let layout = characters.worldLayout
        let ground = layout?.surfaces.first { if case .dock = $0.kind { return true } else { return false } }
            ?? WorldSurface(kind: .floor, from: .zero, to: CGPoint(x: size.width, y: 0))
        let host = characters.layer(for: ground)
        let b = CALayer()
        b.contentsGravity = .resizeAspect
        b.contents = sit
        let h: CGFloat = 58
        b.bounds = CGRect(x: 0, y: 0, width: h * 1.1, height: h)
        b.anchorPoint = CGPoint(x: 0.5, y: 0)
        host.addSublayer(b)
        bunny = b
        let spots = hidingPlaces()
        let from = ground.to.x + 40, to = ground.from.x - 40
        let hops = 16, hopTime = 0.62
        let start = CACurrentMediaTime()
        var tossed = 0
        let clock = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, let b = self.bunny else { t.invalidate(); return }
                let e = CACurrentMediaTime() - start
                let q = e / hopTime
                let u = min(q / Double(hops), 1)
                let phase = q - q.rounded(.down)
                let x = from + (to - from) * u
                CATransaction.begin(); CATransaction.setDisableActions(true)
                b.contents = phase < 0.62 ? jump : sit
                b.position = CGPoint(x: x, y: ground.y(at: x) - 1 + (phase < 0.62 ? sin(phase / 0.62 * .pi) * 16 : 0))
                CATransaction.commit()
                // every other hop, an egg goes up to its hiding place
                let due = Int(q / 2)
                if due > tossed, tossed < spots.count {
                    self.toss(spots[tossed], from: CGPoint(x: x, y: ground.y(at: x) + 30))
                    tossed += 1
                    Sound.play(.boing, volume: 0.45)
                }
                if u >= 1 {
                    t.invalidate()
                    b.removeFromSuperlayer(); self.bunny = nil
                }
            }
        }
        RunLoop.main.add(clock, forMode: .common)
    }

    private func toss(_ spot: Egg.Spot, from: CGPoint) {
        guard let characters, let (target, _) = resolve(spot), let root = characters.contentView?.layer else { return }
        let name = "easter/egg_\(Int.random(in: 1...6))"
        guard let image = sprite(name) else { return }
        let l = CALayer()
        l.contents = image
        l.contentsGravity = .resizeAspect
        l.bounds = CGRect(x: 0, y: 0, width: Self.eggHeight * 0.82, height: Self.eggHeight)
        l.position = from
        root.addSublayer(l) // in the air: over everything
        let path = CGMutablePath()
        path.move(to: from)
        let end = CGPoint(x: target.x, y: target.y + Self.eggHeight / 2)
        path.addQuadCurve(to: end, control: CGPoint(x: (from.x + end.x) / 2, y: max(from.y, end.y) + 160))
        let fly = CAKeyframeAnimation(keyPath: "position")
        fly.path = path; fly.duration = 0.9; fly.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let spin = CABasicAnimation(keyPath: "transform.rotation"); spin.fromValue = 0; spin.toValue = Double.pi * 4; spin.duration = 0.9
        var egg = Egg(layer: l, spot: spot)
        let id = egg.id
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let i = self.eggs.firstIndex(where: { $0.id == id }) else { return }
                self.eggs[i].landed = true
                self.place()
                let land = CAKeyframeAnimation(keyPath: "transform.scale.y"); land.values = [0.7, 1.15, 1]; land.duration = 0.3
                l.add(land, forKey: "land")
            }
        }
        l.position = end
        l.add(fly, forKey: "fly"); l.add(spin, forKey: "spin")
        CATransaction.commit()
        egg.landed = false
        eggs.append(egg)
    }

    // MARK: Finding

    /// An egg clicked: found! Sometimes a chick hatches out of it.
    func collect(_ id: UUID) {
        guard let i = eggs.firstIndex(where: { $0.id == id }), let host = eggs[i].layer.superlayer else { return }
        let l = eggs.remove(at: i).layer
        let board = EggHuntBoard.shared
        board.found += 1
        Sound.play(.eggFound, volume: 0.7)
        let c = l.position
        for _ in 0..<26 {
            let a = Float.random(in: 0...(2 * .pi))
            renderer.particles.spray(.debris(.confetti, at: [Float(c.x), Float(c.y)], velocity: SIMD2(cos(a), abs(sin(a)) + 0.3) * Float.random(in: 60...180),
                                             size: Float.random(in: 1.6...2.6)))
        }
        if Int.random(in: 0..<3) == 0 { hatch(at: CGPoint(x: c.x, y: c.y - Self.eggHeight / 2), in: host) }
        let pop = CABasicAnimation(keyPath: "transform.scale"); pop.toValue = 1.6
        let fade = CABasicAnimation(keyPath: "opacity"); fade.toValue = 0
        let group = CAAnimationGroup(); group.animations = [pop, fade]; group.duration = 0.3
        CATransaction.begin()
        CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
        l.opacity = 0
        l.add(group, forKey: "found")
        CATransaction.commit()
        if board.found >= board.total {
            Sound.play(.cheep, volume: 0.8)
            let mid: SIMD2<Float> = [Float(size.width / 2), Float(size.height * 0.6)]
            for _ in 0..<140 {
                let a = Float.random(in: 0...(2 * .pi))
                renderer.particles.spray(.debris(.confetti, at: mid, velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 120...420), size: Float.random(in: 2...3.4)))
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard EggHuntBoard.shared.done else { return }
                self?.end()
            }
        }
    }

    /// The shell cracks, a chick sits in it a moment, then hops off and away.
    func hatch(at bottom: CGPoint, in host: CALayer) {
        guard let shell = sprite("easter/hatched"), let chickImage = sprite("easter/chick") else { return }
        Sound.play(.eggCrack, volume: 0.6)
        let h: CGFloat = 26
        let l = CALayer()
        l.contents = shell; l.contentsGravity = .resizeAspect
        l.bounds = CGRect(x: 0, y: 0, width: h * 0.7, height: h)
        l.anchorPoint = CGPoint(x: 0.5, y: 0)
        l.position = bottom
        host.addSublayer(l)
        let wobble = CAKeyframeAnimation(keyPath: "transform.rotation"); wobble.values = [0, 0.2, -0.2, 0.12, 0]; wobble.duration = 0.5
        l.add(wobble, forKey: "wobble")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            Sound.play(.cheep, volume: 0.7)
            let chick = CALayer()
            chick.contents = chickImage; chick.contentsGravity = .resizeAspect
            chick.bounds = CGRect(x: 0, y: 0, width: 18, height: 20)
            chick.anchorPoint = CGPoint(x: 0.5, y: 0)
            chick.position = bottom
            host.addSublayer(chick)
            l.contents = SpriteLibrary.image("easter/egg_cracked")?.cgImage(forProposedRect: nil, context: nil, hints: nil) ?? shell
            let dir: CGFloat = Bool.random() ? 1 : -1
            if dir > 0 { chick.transform = CATransform3DMakeScale(-1, 1, 1) } // it faces left as drawn
            let path = CGMutablePath()
            path.move(to: bottom)
            var p = bottom
            for _ in 0..<5 { // little hops
                let q = CGPoint(x: p.x + dir * 16, y: bottom.y)
                path.addQuadCurve(to: q, control: CGPoint(x: (p.x + q.x) / 2, y: bottom.y + 12))
                p = q
            }
            let hop = CAKeyframeAnimation(keyPath: "position"); hop.path = path; hop.duration = 2.2; hop.calculationMode = .paced
            let fade = CAKeyframeAnimation(keyPath: "opacity"); fade.values = [1, 1, 0]; fade.keyTimes = [0, 0.75, 1]; fade.duration = 2.2
            CATransaction.begin()
            CATransaction.setCompletionBlock { chick.removeFromSuperlayer() }
            chick.position = p; chick.opacity = 0
            chick.add(hop, forKey: "hop"); chick.add(fade, forKey: "fade")
            CATransaction.commit()
            let gone = CABasicAnimation(keyPath: "opacity"); gone.fromValue = 1; gone.toValue = 0; gone.beginTime = CACurrentMediaTime() + 1.5; gone.duration = 0.6
            gone.fillMode = .forwards; gone.isRemovedOnCompletion = false
            CATransaction.begin()
            CATransaction.setCompletionBlock { l.removeFromSuperlayer() }
            l.add(gone, forKey: "gone")
            CATransaction.commit()
        }
    }

    // MARK: Counter

    private func showCounter() {
        guard let screen = NSScreen.screens.first(where: { $0.frame.size == size }) ?? NSScreen.screens.first else { return }
        let panel = counter ?? EggHuntCounter()
        counter = panel
        let f = screen.visibleFrame
        panel.setFrameOrigin(CGPoint(x: f.midX - EggHuntCounter.size.width / 2, y: f.maxY - EggHuntCounter.size.height - 10))
        panel.orderFrontRegardless()
    }
}

/// The score at the top of the screen while a hunt is on.
final class EggHuntCounter: NSPanel {
    static let size = CGSize(width: 260, height: 64)

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: EggHuntCounterView())
        host.frame = CGRect(origin: .zero, size: Self.size)
        contentView = host
    }
}

private struct EggHuntCounterView: View {
    private var board = EggHuntBoard.shared
    private static let egg: NSImage? = SpriteLibrary.image("easter/egg_2")
    private static let chick: NSImage? = SpriteLibrary.image("easter/chick")

    var body: some View {
        HStack(spacing: 10) {
            if let image = board.done ? Self.chick : Self.egg { Image(nsImage: image).resizable().scaledToFit().frame(height: 30) }
            if board.done {
                Text("All eggs found!").font(.system(size: 19, weight: .heavy, design: .rounded))
            } else {
                Text("Egg Hunt").font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                Text("\(board.found) / \(board.total)").font(.system(size: 22, weight: .heavy, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
            }
        }
        .foregroundStyle(Color(red: 0.3, green: 0.2, blue: 0.35))
        .padding(.horizontal, 18).padding(.vertical, 10)
        .background(Capsule().fill(Color(red: 1, green: 0.97, blue: 0.9)).shadow(color: .black.opacity(0.25), radius: 6, y: 2))
        .overlay(Capsule().strokeBorder(Color(red: 0.96, green: 0.66, blue: 0.75), lineWidth: 2.5))
        .animation(.spring(duration: 0.4), value: board.found)
        .frame(width: EggHuntCounter.size.width, height: EggHuntCounter.size.height)
    }
}
