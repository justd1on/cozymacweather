import SwiftUI

/// The prompt shown at every launch on the free tier: a parade of themes marching past,
/// with the offer written across it.
struct UpgradeView: View {
    /// Fixed moment for snapshots; nil animates.
    var time: Double?
    var onUnlock: () -> Void = {}
    var onContinue: () -> Void = {}
    var onHaveKey: () -> Void = {}

    static let size = CGSize(width: 720, height: 576)

    private struct Card {
        let scene: ThemeArt.Scene
        let title: String
        let caption: String
    }

    private static let cards: [Card] = [
        Card(scene: .chimney, title: "Santa's Chimney", caption: "Christmas"),
        Card(scene: .mystery(3), title: "New Theme", caption: "Coming soon"),
        Card(scene: .shoveler, title: "Snow Shovelers", caption: "Christmas"),
        Card(scene: .mystery(4), title: "New Theme", caption: "Coming soon"),
        Card(scene: .snowman, title: "Build a Snowman", caption: "Christmas"),
        Card(scene: .mystery(5), title: "New Theme", caption: "Coming soon"),
        Card(scene: .sleigh, title: "Santa's Sleigh", caption: "Christmas"),
        Card(scene: .mystery(6), title: "New Theme", caption: "Coming soon"),
        Card(scene: .cabin, title: "Cozy Christmas", caption: "Christmas"),
        Card(scene: .mystery(7), title: "+10 Themes", caption: "On the way"),
    ]

    private static let cardSize = CGSize(width: 156, height: 196)
    private static let spacing: CGFloat = 20
    private static let background = Color(red: 0.05, green: 0.07, blue: 0.16)
    private static let gold = LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.50), Color(red: 1, green: 0.62, blue: 0.26)],
                                             startPoint: .top, endPoint: .bottom)

    var body: some View {
        if let time {
            content(time)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { timeline in
                content(timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
            }
        }
    }

    private func content(_ t: Double) -> some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(red: 0.10, green: 0.13, blue: 0.30), Self.background], startPoint: .top, endPoint: .bottom)
            ThemeArt(scene: .snowfall, time: t).opacity(0.5)

            parade(t)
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

    /// Endless queue of theme cards marching left.
    private func parade(_ t: Double) -> some View {
        let step = Self.cardSize.width + Self.spacing
        let shift = CGFloat(t * 24).truncatingRemainder(dividingBy: step * CGFloat(Self.cards.count))
        return HStack(spacing: Self.spacing) {
            ForEach(0..<Self.cards.count * 2, id: \.self) { i in
                card(Self.cards[i % Self.cards.count], t)
                    .rotationEffect(.degrees(i.isMultiple(of: 2) ? -3 : 3))
                    .offset(y: (i.isMultiple(of: 2) ? -6 : 8) + sin(t * 2.4 + Double(i)) * 3) // a little bounce in the step
            }
        }
        .offset(x: -shift)
        .frame(width: Self.size.width, alignment: .leading)
    }

    private func card(_ card: Card, _ t: Double) -> some View {
        ZStack(alignment: .bottomLeading) {
            ThemeArt(scene: card.scene, time: t)
            LinearGradient(colors: [.clear, .black.opacity(0.55)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.caption.uppercased()).font(.system(size: 9, weight: .heavy)).tracking(1.2).opacity(0.75)
                Text(card.title).font(.system(size: 15, weight: .bold, design: .rounded))
            }
            .foregroundStyle(.white)
            .padding(12)
        }
        .frame(width: Self.cardSize.width, height: Self.cardSize.height)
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
    }

    private var offer: some View {
        VStack(spacing: 10) {
            Text("COZYMACWEATHER UNLIMITED")
                .font(.system(size: 11, weight: .heavy))
                .tracking(3)
                .foregroundStyle(Self.gold)
            VStack(spacing: -4) {
                Text("Get the Unlimited version")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("for only").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.9))
                    Text("$1")
                        .font(.system(size: 66, weight: .black, design: .rounded))
                        .foregroundStyle(Self.gold)
                        .shadow(color: .orange.opacity(0.55), radius: 18)
                    Text("a month").font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.9))
                }
            }
            .shadow(color: .black.opacity(0.6), radius: 10, y: 3)
            Text("Christmas, desktop toys, Santa's surprises — and every new theme as soon as it's released.")
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.72))

            Button(action: onUnlock) {
                Text("Unlock Unlimited for $1")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Color(red: 0.28, green: 0.13, blue: 0.02))
                    .padding(.horizontal, 36)
                    .frame(height: 46)
                    .background(Self.gold, in: Capsule())
                    .shadow(color: .orange.opacity(0.5), radius: 14, y: 4)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .padding(.top, 4)

            Text(LicenseManager.priceTerms)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.5))

            HStack(spacing: 22) {
                Button("Continue with Rain for free", action: onContinue).keyboardShortcut(.cancelAction)
                Button("I have a license key", action: onHaveKey)
            }
            .buttonStyle(.plain)
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white.opacity(0.6))
            .padding(.top, 2)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 40)
    }
}
