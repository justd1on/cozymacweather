import SwiftUI

/// Falling snow or rain for previews, as a Core Animation particle emitter: the window server animates it,
/// so it costs no CPU per frame (unlike redrawing a SwiftUI Canvas 30 times a second).
struct WeatherEmitter: NSViewRepresentable {
    enum Kind { case snow, rain }
    let kind: Kind

    func makeNSView(context: Context) -> EmitterView { EmitterView(kind: kind) }
    func updateNSView(_ view: EmitterView, context: Context) {}
}

final class EmitterView: NSView {
    private let kind: WeatherEmitter.Kind
    private let emitter = CAEmitterLayer()
    private var laidOutWidth: CGFloat = -1

    init(kind: WeatherEmitter.Kind) {
        self.kind = kind
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = true
        emitter.emitterShape = .line
        emitter.renderMode = .unordered
        layer?.addSublayer(emitter)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil } // purely decorative

    override func layout() {
        super.layout()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        emitter.frame = bounds
        emitter.emitterPosition = CGPoint(x: bounds.midX, y: bounds.maxY + 8) // just above the top (y is up)
        emitter.emitterSize = CGSize(width: bounds.width * 1.3, height: 1)
        CATransaction.commit()
        guard abs(bounds.width - laidOutWidth) > 1 else { return }
        laidOutWidth = bounds.width
        emitter.emitterCells = kind == .snow ? snowCells() : rainCells()
        emitter.beginTime = CACurrentMediaTime() - 12 // start with the air already full
    }

    private func snowCells() -> [CAEmitterCell] {
        let fall = max(bounds.height, 40)
        return [(0.55, 0.06, 26.0), (0.85, 0.10, 40.0)].map { alpha, scale, speed in
            let cell = CAEmitterCell()
            cell.contents = Self.flake
            cell.birthRate = Float(bounds.width / 9)
            cell.lifetime = Float(fall / speed * 1.25)
            cell.velocity = speed; cell.velocityRange = speed * 0.35
            cell.emissionLongitude = -.pi / 2; cell.emissionRange = 0.35
            cell.xAcceleration = 3
            cell.scale = scale; cell.scaleRange = scale * 0.5
            cell.alphaRange = 0.3
            cell.color = NSColor(white: 1, alpha: alpha).cgColor
            return cell
        }
    }

    private func rainCells() -> [CAEmitterCell] {
        let cell = CAEmitterCell()
        cell.contents = Self.streak
        cell.birthRate = Float(bounds.width / 2.5)
        cell.lifetime = Float(max(bounds.height, 40) / 320 * 1.3)
        cell.velocity = 320; cell.velocityRange = 70
        cell.emissionLongitude = -.pi / 2 - 0.12
        cell.scale = 0.5; cell.scaleRange = 0.15
        cell.color = NSColor(red: 0.8, green: 0.88, blue: 1, alpha: 0.55).cgColor
        return [cell]
    }

    private static let flake: CGImage? = {
        let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            let g = NSGradient(colors: [.white, NSColor.white.withAlphaComponent(0)])
            g?.draw(in: NSBezierPath(ovalIn: rect), relativeCenterPosition: .zero)
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }()

    private static let streak: CGImage? = {
        let image = NSImage(size: NSSize(width: 3, height: 26), flipped: false) { rect in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }()
}
