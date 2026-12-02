import SwiftUI

/// The prompt shown at every launch on the free tier: a parade of themes marching past,
/// with the two offers side by side across it — Unlimited on the left, the Family Pack on the right.
struct UpgradeView: View {
    /// Fixed moment for snapshots; nil animates.
    var time: Double?
    var onUnlock: () -> Void = {}
    var onFamily: () -> Void = {}
    var onContinue: () -> Void = {}
    var onHaveKey: () -> Void = {}

    static let size = CGSize(width: 720, height: 576)

    private struct Card {
        var scene: ThemeArt.Scene = .cabin
        var wallpaper: Theme? // shown with the theme's cartoon wallpaper instead of a drawn scene
        let title: String
        let caption: String
    }

    /// The parade: Christmas's surprises between every other holiday.
    private static let cards: [Card] = [
        Card(scene: .chimney, title: "Santa's Chimney", caption: "Christmas"),
        Card(scene: .party, title: "Midnight Fireworks", caption: "New Year's Eve"),
        Card(scene: .eggHunt, title: "Egg Hunt", caption: "Easter"),
        Card(scene: .shoveler, title: "Snow Shovelers", caption: "Christmas"),
        Card(scene: .props, title: "Pop the Champagne", caption: "New Year's Eve"),
        Card(scene: .cupid, title: "Cupid's Arrows", caption: "Valentine's Day"),
        Card(scene: .snowman, title: "Build a Snowman", caption: "Christmas"),
        Card(scene: .haunted, title: "Witch's Night", caption: "Halloween"),
        Card(wallpaper: .newYear, title: "City at Midnight", caption: "New Year's Eve"),
        Card(scene: .sleigh, title: "Santa's Sleigh", caption: "Christmas"),
        Card(scene: .harvest, title: "Autumn Leaves", caption: "Thanksgiving"),
        Card(scene: .rainbow, title: "Pot of Gold", caption: "St. Patrick's Day"),
        Card(scene: .cabin, title: "Cozy Christmas", caption: "Christmas"),
        Card(scene: .beach, title: "Beach Days", caption: "Summer"),
    ]

    private static let cardSize = CGSize(width: 156, height: 196)
    private static let spacing: CGFloat = 20
    private static let background = Color(red: 0.05, green: 0.07, blue: 0.16)
    private static let gold = LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.50), Color(red: 1, green: 0.62, blue: 0.26)],
                                             startPoint: .top, endPoint: .bottom)

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.30), Self.background], startPoint: .top, endPoint: .bottom)
            ThemeArt(scene: .snowfall, animated: false).opacity(0.5)

            // Core Animation moves the parade inside the window server: no SwiftUI updates, no CPU per frame.
            Parade(images: Self.cardImages, step: Self.cardSize.width + Self.spacing, shadowPad: Self.shadowPad, phase: time)
                .frame(width: Self.size.width, height: 250)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .padding(.top, 30)

            // The offer, written across the bottom of the parade.
            LinearGradient(stops: [.init(color: Self.background.opacity(0), location: 0),
                                   .init(color: Self.background.opacity(0.9), location: 0.3),
                                   .init(color: Self.background, location: 0.55)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 400)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .allowsHitTesting(false)
            offer.frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 22)
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .environment(\.colorScheme, .dark)
    }

    private static let shadowPad: CGFloat = 26

    /// Every card rendered once — art, caption, lock and shadow — so the parade only moves finished bitmaps.
    /// Redrawing the clipped, shadowed Canvas cards each frame cost a quarter of a CPU core.
    /// Rendered on first use and kept on disk, so later launches open the prompt instantly.
    @MainActor private static let cardImages: [NSImage] = {
        let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather/UpgradeCards-v9", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return cards.enumerated().map { i, card in
            let file = folder.appendingPathComponent("card-\(i).png")
            if let cached = NSImage(contentsOf: file) { return cached }
            let renderer = ImageRenderer(content: CardFace(card: card).padding(shadowPad))
            renderer.scale = 2
            guard let image = renderer.nsImage else { return NSImage() }
            if let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                try? png.write(to: file)
            }
            return image
        }
    }()

    private struct CardFace: View {
        let card: Card

        var body: some View {
            ZStack(alignment: .bottomLeading) {
                if let theme = card.wallpaper, let picture = WallpaperManager.thumbnail(for: theme, maxPixels: 700, style: .animated) {
                    Color.clear.overlay { Image(nsImage: picture).resizable().aspectRatio(contentMode: .fill) }.clipped()
                } else {
                    ThemeArt(scene: card.scene, time: 4.2)
                }
                LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.caption.uppercased()).font(.system(size: 9, weight: .heavy)).tracking(1.2).opacity(0.75)
                    Text(card.title).font(.system(size: 15, weight: .bold, design: .rounded))
                }
                .foregroundStyle(.white)
                .padding(12)
            }
            .frame(width: UpgradeView.cardSize.width, height: UpgradeView.cardSize.height)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18)))
            .overlay(alignment: .topTrailing) {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(6)
                    .background(.black.opacity(0.35), in: Circle())
                    .padding(8)
            }
            .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
            .environment(\.colorScheme, .dark)
        }
    }

    private var offer: some View {
        VStack(spacing: 12) {
            VStack(spacing: 3) {
                Text("Unlock every holiday")
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text("Christmas, New Year's Eve and every holiday after it — desktop toys, Santa's surprises, painted backgrounds.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.72))
            }
            .shadow(color: .black.opacity(0.6), radius: 10, y: 3)

            HStack(alignment: .top, spacing: 14) {
                PlanCard(name: "UNLIMITED", price: "$5", then: "then $10/month · cancel anytime",
                         detail: "Every theme on your own Macs.",
                         button: "Unlock Unlimited for $5", primary: true, action: onUnlock)
                    .keyboardShortcut(.defaultAction)
                PlanCard(name: "FAMILY PACK", price: "$10", then: "then $20/month · cancel anytime",
                         detail: "One key for up to 5 Macs — share it with family and friends.",
                         button: "Get the Family Pack for $10", primary: false, action: onFamily)
            }

            HStack(spacing: 22) {
                Button("Continue for free", action: onContinue).keyboardShortcut(.cancelAction)
                Button("I have a license key", action: onHaveKey)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 36)
    }

    /// One plan: its name, the first-month price, what comes after, and its button.
    private struct PlanCard: View {
        let name: String
        let price: String
        let then: String
        let detail: String
        let button: String
        let primary: Bool
        let action: () -> Void

        var body: some View {
            VStack(spacing: 6) {
                Text(name)
                    .font(.system(size: 11, weight: .heavy))
                    .tracking(2.5)
                    .foregroundStyle(UpgradeView.gold)
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Text(price)
                        .font(.system(size: 46, weight: .black, design: .rounded))
                        .foregroundStyle(UpgradeView.gold)
                        .shadow(color: .orange.opacity(primary ? 0.55 : 0.3), radius: 14)
                    Text("the first month").font(.system(size: 17, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.9))
                }
                .padding(.top, -6)
                Text(then).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).padding(.top, -8)
                Text(detail)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(height: 32, alignment: .top)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: action) {
                    Text(button)
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundStyle(primary ? Color(red: 0.28, green: 0.13, blue: 0.02) : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background {
                            if primary {
                                Capsule().fill(UpgradeView.gold).shadow(color: .orange.opacity(0.5), radius: 12, y: 4)
                            } else {
                                Capsule().strokeBorder(UpgradeView.gold, lineWidth: 1.5).background(Capsule().fill(.white.opacity(0.06)))
                            }
                        }
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(primary ? 0.22 : 0.14)))
        }
    }
}

/// Endless queue of card images marching left, animated by Core Animation (render server), not by SwiftUI.
private struct Parade: NSViewRepresentable {
    let images: [NSImage]
    let step: CGFloat
    let shadowPad: CGFloat
    /// Fixed moment for snapshots; nil animates.
    var phase: Double?

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        let strip = CALayer()
        let loop = step * CGFloat(images.count)
        for i in 0..<images.count * 2 {
            let image = images[i % images.count]
            let card = CALayer()
            card.contents = image
            card.contentsGravity = .resizeAspect
            card.bounds = CGRect(origin: .zero, size: image.size)
            card.position = CGPoint(x: CGFloat(i) * step + (step - 20) / 2, y: 125 + (i.isMultiple(of: 2) ? 6 : -8))
            card.transform = CATransform3DMakeRotation((i.isMultiple(of: 2) ? 3 : -3) * .pi / 180, 0, 0, 1)
            if phase == nil { // a little bounce in each step
                let bob = CABasicAnimation(keyPath: "position.y")
                bob.byValue = 6
                bob.duration = 0.65
                bob.autoreverses = true
                bob.repeatCount = .infinity
                bob.timeOffset = Double(i) * 0.31
                bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                card.add(bob, forKey: "bob")
            }
            strip.addSublayer(card)
        }
        strip.frame = CGRect(x: 0, y: 0, width: loop * 2, height: 250)
        if let phase {
            strip.position.x -= CGFloat(phase * 24).truncatingRemainder(dividingBy: loop)
        } else {
            let march = CABasicAnimation(keyPath: "position.x")
            march.byValue = -loop
            march.duration = Double(loop / 24) // 24 points per second
            march.repeatCount = .infinity
            strip.add(march, forKey: "march")
        }
        view.layer?.addSublayer(strip)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
