import SwiftUI

/// Celebration shown once, when the user knocks the visiting Santa into the snow: he's theirs now.
struct SantaUnlockedView: View {
    var onOpenStudio: () -> Void = {}
    var onClose: () -> Void = {}
    @State private var popped = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.08, green: 0.1, blue: 0.26), Color(red: 0.2, green: 0.08, blue: 0.16)],
                           startPoint: .top, endPoint: .bottom)
            Rays().opacity(0.55)
            Confetti()
            VStack(spacing: 12) {
                Text("EASTER EGG FOUND")
                    .font(.system(size: 12, weight: .heavy)).tracking(3)
                    .foregroundStyle(LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.5), .orange], startPoint: .top, endPoint: .bottom))
                if let santa = SpriteLibrary.image("santa/santa_ready") {
                    Image(nsImage: santa)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 150)
                        .scaleEffect(popped ? 1 : 0.2)
                        .rotationEffect(.degrees(popped ? 0 : -25))
                        .shadow(color: .orange.opacity(0.6), radius: 24)
                }
                Text("Santa is yours!")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text("He won't fly in any more — he stays. Drag him onto the Dock, any window or a widget\nand he'll keep standing right there.")
                    .font(.system(size: 13))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white.opacity(0.75))
                HStack(spacing: 12) {
                    Button("Great!", action: onClose).keyboardShortcut(.cancelAction)
                    Button("Open Theme Studio", action: onOpenStudio).keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
                .controlSize(.large)
                .padding(.top, 6)
            }
            .padding(30)
        }
        .frame(width: 460, height: 430)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.spring(response: 0.55, dampingFraction: 0.55).delay(0.15)) { popped = true } }
    }
}

/// Slowly turning light rays behind Santa (a Core Animation rotation: no CPU per frame).
private struct Rays: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let size: CGFloat = 900
        let rays = CAShapeLayer()
        let path = CGMutablePath()
        for i in 0..<16 {
            let a = CGFloat(i) / 16 * .pi * 2, w: CGFloat = .pi / 32
            path.move(to: .zero)
            path.addLine(to: CGPoint(x: cos(a - w) * size, y: sin(a - w) * size))
            path.addLine(to: CGPoint(x: cos(a + w) * size, y: sin(a + w) * size))
            path.closeSubpath()
        }
        rays.path = path
        rays.fillColor = NSColor(red: 1, green: 0.85, blue: 0.5, alpha: 0.18).cgColor
        rays.position = CGPoint(x: 230, y: 270)
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.byValue = CGFloat.pi * 2
        spin.duration = 40
        spin.repeatCount = .infinity
        rays.add(spin, forKey: "spin")
        view.layer?.addSublayer(rays)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}

/// A short burst of confetti from the top (CAEmitterLayer, rendered by the window server).
private struct Confetti: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let emitter = CAEmitterLayer()
        emitter.emitterPosition = CGPoint(x: 230, y: 440)
        emitter.emitterShape = .line
        emitter.emitterSize = CGSize(width: 460, height: 1)
        let colors: [NSColor] = [.systemRed, .systemYellow, .systemGreen, .systemBlue, .systemPink, .white]
        emitter.emitterCells = colors.map { color in
            let cell = CAEmitterCell()
            cell.contents = Self.chip
            cell.color = color.cgColor
            cell.birthRate = 7
            cell.lifetime = 6
            cell.velocity = 110
            cell.velocityRange = 60
            cell.yAcceleration = -60
            cell.emissionLongitude = -.pi / 2
            cell.emissionRange = .pi / 5
            cell.spin = 3
            cell.spinRange = 4
            cell.scale = 0.6
            cell.scaleRange = 0.3
            return cell
        }
        view.layer?.addSublayer(emitter)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { emitter.birthRate = 0 } // a burst, not a blizzard
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private static let chip: CGImage? = {
        let image = NSImage(size: NSSize(width: 10, height: 6), flipped: false) { rect in
            NSColor.white.setFill()
            NSBezierPath(roundedRect: rect, xRadius: 1.5, yRadius: 1.5).fill()
            return true
        }
        return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
    }()
}
