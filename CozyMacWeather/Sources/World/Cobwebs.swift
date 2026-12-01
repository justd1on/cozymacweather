import AppKit
import QuartzCore

// Halloween: cobwebs slowly spin themselves into the top corners of windows and widgets — a few threads at first,
// then the whole web. A click on one tears it down (the click still reaches the window); a while later a new one
// starts. Drawn with the window it's in, so windows in front hide it.

@MainActor
final class Cobwebs {
    private struct Web {
        let layer: CAShapeLayer
        let corner: Int        // 0 top-left, 1 top-right
        var progress: CGFloat
        var startAt: CFTimeInterval
        let size: CGFloat
    }

    private let screen: CGRect
    private let host: (WorldSurface) -> CALayer
    private var webs: [String: Web] = [:]
    private var last: CFTimeInterval = 0
    private var clickMonitor: Any?

    init(screen: CGRect, host: @escaping (WorldSurface) -> CALayer) {
        self.screen = screen
        self.host = host
    }

    deinit {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
    }

    private static var spinTime: CGFloat {
        #if DEBUG
        if CommandLine.arguments.contains("--webs-now") { return 6 } // dev aid
        #endif
        return 90
    }

    func update(surfaces: [WorldSurface], time: CFTimeInterval, enabled: Bool) {
        let dt = CGFloat(last == 0 ? 0 : min(time - last, 0.5))
        last = time
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard enabled else {
            webs.values.forEach { $0.layer.removeFromSuperlayer() }
            webs = [:]
            return
        }
        var seen = Set<String>()
        for s in surfaces {
            let w: TrackedWindow
            switch s.kind {
            case .window(let x), .widget(let x): w = x
            default: continue
            }
            let f = w.frame.offsetBy(dx: -screen.minX, dy: -screen.minY)
            guard f.width > 140, f.height > 100 else { continue }
            // windows: the top-right corner (the buttons are top-left); widgets: either
            let corner = w.isWidget ? Int(w.id % 2) : 1
            let key = "\(w.id)"
            seen.insert(key)
            var web = webs[key] ?? {
                let size = min(max(min(f.width, f.height) * 0.28, 50), 90)
                let l = CAShapeLayer()
                l.fillColor = nil
                l.strokeColor = CGColor(srgbRed: 0.95, green: 0.95, blue: 1, alpha: 0.85)
                l.lineWidth = 1
                l.shadowColor = CGColor(gray: 0, alpha: 1); l.shadowOpacity = 0.35; l.shadowRadius = 1; l.shadowOffset = CGSize(width: 0, height: -0.5)
                #if DEBUG
                let wait: CFTimeInterval = CommandLine.arguments.contains("--webs-now") ? 0 : .random(in: 20...80)
                #else
                let wait: CFTimeInterval = .random(in: 20...80)
                #endif
                return Web(layer: l, corner: corner, progress: 0, startAt: time + wait, size: size)
            }()
            let parent = host(s)
            if web.layer.superlayer !== parent { parent.addSublayer(web.layer) }
            if time >= web.startAt { web.progress = min(web.progress + dt / Self.spinTime, 1) }
            let inset: CGFloat = w.isWidget ? 10 : 2 // (widgets have rounded corners)
            let origin = CGPoint(x: web.corner == 0 ? f.minX + inset : f.maxX - inset, y: f.maxY - inset)
            web.layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
            web.layer.position = origin
            web.layer.path = Self.path(size: web.size, progress: web.progress, mirror: web.corner == 1)
            webs[key] = web
        }
        for (k, w) in webs where !seen.contains(k) { w.layer.removeFromSuperlayer(); webs[k] = nil }
        if clickMonitor == nil, !webs.isEmpty {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                let p = NSEvent.mouseLocation
                MainActor.assumeIsolated { self?.tear(at: p) }
            }
        }
    }

    /// A web in the corner at the origin, spreading down and in (radials first, then the spiral, as a spider spins).
    private static func path(size r: CGFloat, progress u: CGFloat, mirror: Bool) -> CGPath {
        let p = CGMutablePath()
        guard u > 0 else { return p }
        let spokes = 6
        let sx: CGFloat = mirror ? -1 : 1
        func at(_ a: CGFloat, _ d: CGFloat) -> CGPoint { CGPoint(x: sx * cos(a) * d, y: -sin(a) * d) }
        let radial = min(u / 0.4, 1)
        for k in 0..<spokes {
            let a = CGFloat(k) / CGFloat(spokes - 1) * (.pi / 2)
            p.move(to: .zero); p.addLine(to: at(a, r * radial * (k % 2 == 0 ? 1 : 0.9)))
        }
        let rings = 5
        for ring in 0..<rings {
            let due = 0.4 + 0.6 * CGFloat(ring) / CGFloat(rings)
            guard u > due else { break }
            let d = r * (0.25 + 0.75 * CGFloat(ring + 1) / CGFloat(rings)) * 0.92
            p.move(to: at(0, d))
            for k in 1..<spokes { // threads sag between the spokes
                let a0 = CGFloat(k - 1) / CGFloat(spokes - 1) * (.pi / 2), a1 = CGFloat(k) / CGFloat(spokes - 1) * (.pi / 2)
                let mid = at((a0 + a1) / 2, d * 0.86)
                p.addQuadCurve(to: at(a1, d), control: mid)
            }
        }
        return p
    }

    private func tear(at global: CGPoint) {
        let p = CGPoint(x: global.x - screen.minX, y: global.y - screen.minY)
        for (k, var w) in webs where w.progress > 0.15 {
            let o = w.layer.position
            let box = w.corner == 0 ? CGRect(x: o.x, y: o.y - w.size, width: w.size, height: w.size)
                                    : CGRect(x: o.x - w.size, y: o.y - w.size, width: w.size, height: w.size)
            guard box.contains(p) else { continue }
            Sound.play(.swoosh, volume: 0.35)
            let fall = CABasicAnimation(keyPath: "opacity"); fall.fromValue = 1; fall.toValue = 0; fall.duration = 0.4
            w.layer.add(fall, forKey: "tear")
            w.progress = 0
            w.startAt = CACurrentMediaTime() + .random(in: 60...150)
            webs[k] = w
        }
    }
}
