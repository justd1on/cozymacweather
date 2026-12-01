import AppKit
import SwiftUI

// Midnight, in the middle of the screen. In the last ten seconds the corner countdown makes way for big numbers
// popping in one after another (10 … 1) with a burst of confetti each; at midnight "Happy new year" pops in the same
// way, and a moment later the presents spring up under it — tiny at first, then bouncing up into a jostling heap —
// and wiggle there until they're opened. Once the last one is opened (or, if there are none, after a few seconds)
// the show is over and the corner countdown comes back. Lettering: Impact, yellow-to-orange with an orange outline.

@MainActor
final class NewYearShow: NSPanel {
    static let size = CGSize(width: 1100, height: 660)

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = .floating // over everything: it's midnight
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: NewYearShowView(toScreen: { [weak self] p in
            guard let self else { return p }
            return CGPoint(x: self.frame.minX + p.x, y: self.frame.maxY - p.y)
        }))
        host.frame = CGRect(origin: .zero, size: Self.size)
        contentView = host
        alphaValue = 0
    }

    override var canBecomeKey: Bool { true }

    /// A click brings the app forward first, so it reaches a present at once.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !NSApp.isActive || !isKeyWindow { NSApp.activate(); makeKey() }
        super.sendEvent(event)
    }

    func show(on screen: NSScreen?) {
        guard let screen else { return }
        let f = screen.frame
        setFrameOrigin(CGPoint(x: f.midX - Self.size.width / 2, y: f.midY - Self.size.height / 2 + 30))
        if !isVisible { orderFrontRegardless() }
        if alphaValue < 1 { NSAnimationContext.runAnimationGroup { $0.duration = 0.25; animator().alphaValue = 1 } }
    }

    func hide() {
        guard isVisible else { return }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.4; animator().alphaValue = 0 },
                                             completionHandler: { [weak self] in MainActor.assumeIsolated { if self?.alphaValue == 0 { self?.orderOut(nil) } } })
    }

    /// Whether the show is on at `now`: the last ten seconds, the first moments of the year, or presents waiting.
    static func isOn(at now: Date = Date()) -> Bool {
        let left = Fireworks.nextNewYear(after: now).timeIntervalSince(now)
        let since = now.timeIntervalSince(Fireworks.lastNewYear(before: now))
        return left <= 10.5 || since < 6 || NewYearGifts.shared.isShowing
    }
}

/// The video's lettering: Impact, filled yellow to orange, with an orange outline.
struct ShowText: View {
    let text: String
    let size: CGFloat
    private static let fill = LinearGradient(colors: [Color(red: 1, green: 0.9, blue: 0.16), Color(red: 1, green: 0.62, blue: 0.02)],
                                             startPoint: .top, endPoint: .bottom)
    private static let edge = Color(red: 0.93, green: 0.45, blue: 0.0)

    var body: some View {
        let w = max(size * 0.035, 2)
        ZStack {
            ForEach(0..<16, id: \.self) { k in
                let a = Double(k) / 16 * 2 * .pi
                Text(text).font(.custom("Impact", size: size)).foregroundStyle(Self.edge).offset(x: cos(a) * w, y: sin(a) * w)
            }
            Text(text).font(.custom("Impact", size: size)).foregroundStyle(Self.fill)
        }
        .fixedSize()
    }
}

struct NewYearShowView: View {
    var toScreen: (CGPoint) -> CGPoint

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 40)) { timeline in
            content(now: timeline.date)
        }
        .frame(width: NewYearShow.size.width, height: NewYearShow.size.height)
    }

    @ViewBuilder private func content(now: Date) -> some View {
        let left = Fireworks.nextNewYear(after: now).timeIntervalSince(now)
        let since = now.timeIntervalSince(Fireworks.lastNewYear(before: now))
        let t = now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600)
        ZStack {
            if left <= 10, left > 0 {
                // 10 … 1: each number pops in, bursts confetti and fades as the next one comes
                let n = Int(left.rounded(.up))
                let e = Double(n) - left // 0 … 1 into this number
                Confetti(seed: n, elapsed: e, spread: 300).offset(y: -40)
                ShowText(text: "\(n)", size: 230)
                    .scaleEffect(Self.pop(e))
                    .opacity(e > 0.82 ? max(1 - (e - 0.82) / 0.18, 0) : 1)
                    .offset(y: -40)
            } else if since >= 0, since < 3600 || NewYearGifts.shared.isShowing { // just after midnight
                VStack(spacing: -10) {
                    ZStack {
                        Confetti(seed: 2027, elapsed: since, spread: 420)
                        ShowText(text: "Happy new year", size: 118)
                            .scaleEffect(Self.pop(since))
                    }
                    .frame(height: 190)
                    GiftHeap(t: t, toScreen: toScreen)
                }
                .offset(y: -10)
            }
        }
        .frame(width: NewYearShow.size.width, height: NewYearShow.size.height)
    }

    /// Small to big with an overshoot, then settled (`e` seconds in).
    static func pop(_ e: Double) -> CGFloat {
        let u = min(max(e / 0.42, 0), 1)
        let c1 = 1.9, c3 = c1 + 1 // ease-out-back
        let back = 1 + c3 * pow(u - 1, 3) + c1 * pow(u - 1, 2)
        return CGFloat(0.25 + 0.75 * back)
    }
}

/// A burst of little bits flying out and fading: cyan dashes and crosses, pink rings (as in the reference).
private struct Confetti: View {
    let seed: Int
    let elapsed: Double
    let spread: CGFloat

    var body: some View {
        Canvas { ctx, size in
            guard elapsed < 1.3 else { return }
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let u = min(elapsed / 1.1, 1)
            let reach = 1 - pow(1 - u, 3)
            let fade = max(1 - pow(u, 1.6), 0)
            var rng = ConfettiRandom(seed: UInt64(abs(seed) + 7))
            for k in 0..<22 {
                let a: Double = Double(k) / 22 * 2 * .pi + rng.next() * 0.4
                let d: Double = Double(spread) * (0.45 + 0.55 * rng.next()) * reach
                let dx: Double = cos(a) * d
                let dy: Double = sin(a) * d * 0.7 + 60 * u * u
                let p = CGPoint(x: c.x + dx, y: c.y + dy)
                let kind = k % 3
                let cyan = Color(red: 0.4, green: 0.93, blue: 0.9), pink = Color(red: 1, green: 0.45, blue: 0.5)
                var g = ctx
                g.opacity = fade
                g.translateBy(x: p.x, y: p.y)
                g.rotate(by: .radians(a + u * 4))
                switch kind {
                case 0: g.stroke(Path(ellipseIn: CGRect(x: -5, y: -5, width: 10, height: 10)), with: .color(pink), lineWidth: 2.4)
                case 1: g.fill(Path(roundedRect: CGRect(x: -8, y: -2, width: 16, height: 4), cornerRadius: 2), with: .color(cyan))
                default:
                    g.fill(Path(roundedRect: CGRect(x: -6, y: -1.5, width: 12, height: 3), cornerRadius: 1.5), with: .color(cyan))
                    g.fill(Path(roundedRect: CGRect(x: -1.5, y: -6, width: 3, height: 12), cornerRadius: 1.5), with: .color(cyan))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

/// Tiny deterministic random numbers (the same burst every frame).
private struct ConfettiRandom {
    var state: UInt64
    init(seed: UInt64) { state = seed &* 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> Double {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
    }
}
