import AppKit
import SwiftUI

// New Year's gifts: everyone who has New Year's Eve on at midnight gets 5–10 presents (a random number). They spring
// up under "Happy new year" in the middle of the screen (see `NewYearShow`), jostle there, wiggle when the pointer
// comes near, and each bursts open with a click into a coupon from a partner. (Part of the show — not things in the world.)
//
// The coupons come from Resources/Coupons/coupons.json — an array of
//   { "partner": "…", "title": "20 % off", "detail": "…", "code": "NEWYEAR20", "url": "https://…" }
// (detail, code and url are optional). While it's empty, a gift opens into a "your gift is on its way" card.
// A real New Year gives the gifts once a year; Theme Studio's "Test Midnight" gives them every time.

struct Coupon: Codable, Equatable {
    let partner: String
    let title: String
    var detail: String?
    var code: String?
    var url: String?

    static let all: [Coupon] = AppResource.url("Coupons/coupons.json")
        .flatMap { try? Data(contentsOf: $0) }
        .flatMap { try? JSONDecoder().decode([Coupon].self, from: $0) } ?? []
}

@MainActor @Observable
final class NewYearGifts {
    static let shared = NewYearGifts()

    struct Gift: Identifiable, Equatable {
        let id = UUID()
        let style: Int          // which of the five wrappings
        let coupon: Coupon?
        var opened = false
        let size: CGFloat = .random(in: 0.82...1.22) // a heap of presents of all sizes
        let phase: Double = .random(in: 0...6.28)
    }

    private(set) var gifts: [Gift] = []
    private(set) var isTest = false

    /// Everything unwrapped so far, newest first — kept in the Dashboard under "Coupons". Real ones are saved; ones from
    /// a Theme Studio test stay only until the app quits.
    struct Collected: Codable, Identifiable, Equatable {
        var id = UUID()
        let coupon: Coupon?    // nil: the gift held a promise (no coupons yet)
        let date: Date
        var test = false
    }
    private(set) var collected: [Collected] = {
        UserDefaults.standard.data(forKey: "newYearCoupons").flatMap { try? JSONDecoder().decode([Collected].self, from: $0) } ?? []
    }()
    #if DEBUG // dev aid: `--sample-coupons` shows two (unsaved) unwrapped presents in the Dashboard
    @ObservationIgnored private lazy var samples: Void = {
        guard CommandLine.arguments.contains("--sample-coupons") else { return }
        collected.insert(Collected(coupon: nil, date: Date(), test: true), at: 0)
        collected.insert(Collected(coupon: Coupon(partner: "Example Shop", title: "20 % off everything", detail: "Valid until 31 January.",
                                                  code: "NEWYEAR20", url: "https://example.com"), date: Date(), test: true), at: 0)
    }()
    func loadSamples() { _ = samples }
    #endif

    private func saveCollected() {
        let real = collected.filter { !$0.test }
        if let data = try? JSONEncoder().encode(real) { UserDefaults.standard.set(data, forKey: "newYearCoupons") }
    }
    /// Sparks and confetti on the desktop where a gift bursts open (global screen coordinates).
    @ObservationIgnored var onBurst: ((CGPoint) -> Void)?
    /// Every gift has been opened.
    @ObservationIgnored var onAllOpened: (() -> Void)?
    @ObservationIgnored private var arriving: [DispatchWorkItem] = []
    private static let yearKey = "newYearGiftsYear"

    var isShowing: Bool { !gifts.isEmpty }

    /// The gifts pop in under the countdown, one after another. A real New Year only once a year (`year`: the new one).
    func drop(test: Bool, year: Int) {
        guard gifts.isEmpty, arriving.isEmpty else { return }
        if !test {
            guard UserDefaults.standard.integer(forKey: Self.yearKey) != year else { return }
            UserDefaults.standard.set(year, forKey: Self.yearKey)
        }
        isTest = test
        var coupons = Coupon.all.shuffled()
        let count = Int.random(in: 5...10)
        Sound.play(.sleighBells, volume: 0.5) // presents arriving
        for k in 0..<count {
            let coupon = coupons.isEmpty ? nil : coupons.removeFirst()
            let gift = Gift(style: k % 5 + 1, coupon: coupon)
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { self.gifts.append(gift) }
                Sound.play(.sparkle, volume: 0.35, minGap: 0.05)
                if !self.arriving.isEmpty { self.arriving.removeFirst() }
            }
            arriving.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1 + Double(k) * 0.07, execute: work) // almost all at once
        }
        #if DEBUG
        FileHandle.standardError.write("gifts: \(count) dropped\(test ? " (test)" : ""), \(Coupon.all.count) coupons\n".data(using: .utf8)!)
        #endif
    }

    func open(_ id: UUID, at point: CGPoint) {
        guard let i = gifts.firstIndex(where: { $0.id == id }), !gifts[i].opened else { return }
        withAnimation(.spring(response: 0.35, dampingFraction: 0.5)) { gifts[i].opened = true }
        collected.insert(Collected(coupon: gifts[i].coupon, date: Date(), test: isTest), at: 0)
        saveCollected()
        onBurst?(point)
        Sound.play(.pop, volume: 0.7)
    }

    /// Its coupon was looked at: the gift goes (and when it's the last one, the show is over).
    func remove(_ id: UUID) {
        withAnimation(.easeIn(duration: 0.35)) { gifts.removeAll { $0.id == id } }
        if gifts.isEmpty, arriving.isEmpty { onAllOpened?() }
    }

    /// Takes all the gifts away at once (the test was stopped, the theme changed).
    func clear() {
        arriving.forEach { $0.cancel() }
        arriving.removeAll()
        gifts.removeAll()
    }
}

/// The heap of presents under "Happy new year": each springs up tiny and spread out, then bounces up full size into a
/// jostling, overlapping heap. `t`: the animation clock; `toScreen`: a point in the window (top-left origin) on the screen.
struct GiftHeap: View {
    let t: Double
    var toScreen: (CGPoint) -> CGPoint
    private let model = NewYearGifts.shared
    /// Big presents (bigger than the lettering), as many as fit across the show.
    static var size: CGFloat { min(200, 980 / (CGFloat(max(NewYearGifts.shared.gifts.count, 5)) * 0.72 + 0.3)) }

    var body: some View {
        let count = model.gifts.count
        HStack(alignment: .bottom, spacing: -Self.size * 0.28) {
            ForEach(Array(model.gifts.enumerated()), id: \.element.id) { index, gift in
                GiftView(gift: gift, index: index, t: t, test: model.isTest) { local in
                    model.open(gift.id, at: toScreen(local))
                } done: {
                    model.remove(gift.id)
                }
                .zIndex(Double(index % 2 == 0 ? index : count + index)) // every other one a little in front
                .transition(.asymmetric(
                    insertion: .scale(scale: 0.12, anchor: .bottom).combined(with: .opacity)
                        .combined(with: .offset(x: (CGFloat(index) - CGFloat(count) / 2) * 34, y: 40)), // tiny, spread out
                    removal: .scale(scale: 1.6).combined(with: .opacity)))
            }
        }
        .frame(height: Self.size * 1.3, alignment: .bottom)
    }
}

private struct GiftView: View {
    let gift: NewYearGifts.Gift
    let index: Int
    let t: Double
    let test: Bool
    var open: (CGPoint) -> Void
    var done: () -> Void
    @State private var hovering = false
    @State private var showing = false

    var body: some View {
        let side = GiftHeap.size * gift.size
        // jostling in the heap: a slow rock and a little hop, each in its own time; a shake under the pointer
        let rock = hovering ? sin(t * 24) * 8 : sin(t * 2.4 + gift.phase) * 3
        let hop = max(sin(t * 3.1 + gift.phase), 0) * 5
        GeometryReader { g in
            Group {
                if let picture = SpriteLibrary.image("newyear/gift_\(gift.style)") {
                    Image(nsImage: picture).resizable().aspectRatio(contentMode: .fit)
                        .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .rotationEffect(.degrees(rock), anchor: .bottom)
            .scaleEffect(gift.opened ? 1.3 : hovering ? 1.1 : 1, anchor: .bottom)
            .opacity(gift.opened ? 0.25 : 1)
            .offset(y: -hop)
            .contentShape(Rectangle())
            .onHover { inside in withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { hovering = inside } }
            .onTapGesture {
                guard !gift.opened else { return }
                let f = g.frame(in: .global)
                open(CGPoint(x: f.midX, y: f.midY))
                showing = true
            }
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                CouponCard(coupon: gift.coupon, test: test) { showing = false }
            }
            .onChange(of: showing) { _, now in if !now, gift.opened { done() } }
        }
        .frame(width: side, height: side)
        .help("Open me!")
    }
}

/// The Dashboard's "Coupons": every present unwrapped, as cards.
struct CouponsView: View {
    var close: () -> Void
    private let model = NewYearGifts.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label("Your coupons", systemImage: "gift.fill").font(.title2.bold())
                Spacer()
                Button("Done", action: close).keyboardShortcut(.defaultAction)
            }
            .padding(18)
            Divider()
            if model.collected.isEmpty {
                Text("Open the presents at midnight on New Year's Eve — the coupons inside land here.")
                    .foregroundStyle(.secondary).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
                        ForEach(model.collected) { item in
                            VStack(alignment: .leading, spacing: 6) {
                                CouponDetails(coupon: item.coupon, test: item.test)
                                Text(item.date.formatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.tertiary)
                            }
                            .padding(16)
                            .background(RoundedRectangle(cornerRadius: 14).fill(.background.secondary))
                            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(CouponDetails.gold.opacity(0.7), lineWidth: 1.5))
                        }
                    }
                    .padding(18)
                }
            }
        }
        .frame(width: 700, height: 520)
    }
}

/// A coupon's contents (or, while there are none, the promise of one): partner, title, the code to copy, its link.
struct CouponDetails: View {
    let coupon: Coupon?
    let test: Bool
    @State private var copied = false
    static let gold = LinearGradient(colors: [Color(red: 1, green: 0.88, blue: 0.5), Color(red: 1, green: 0.66, blue: 0.28)],
                                     startPoint: .top, endPoint: .bottom)

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("🎁 HAPPY NEW YEAR").font(.system(size: 11, weight: .heavy)).tracking(1.4).foregroundStyle(Self.gold)
                Spacer()
                if test {
                    Text("TEST").font(.system(size: 9, weight: .heavy)).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(.orange.opacity(0.3), in: Capsule())
                }
            }
            if let coupon {
                Text(coupon.partner.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(coupon.title).font(.system(size: 20, weight: .bold, design: .rounded))
                if let detail = coupon.detail { Text(detail).font(.callout).foregroundStyle(.secondary) }
                if let code = coupon.code {
                    HStack {
                        Text(code).font(.system(size: 17, weight: .heavy, design: .monospaced)).textSelection(.enabled)
                        Spacer()
                        Button(copied ? "Copied" : "Copy") {
                            NSPasteboard.general.clearContents(); NSPasteboard.general.setString(code, forType: .string); copied = true
                        }
                    }
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 8).strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 3])).foregroundStyle(Self.gold))
                }
                if let link = coupon.url.flatMap(URL.init(string:)) { Button("Open") { NSWorkspace.shared.open(link) }.buttonStyle(.borderedProminent) }
            } else {
                Text("Your gift is on its way").font(.system(size: 20, weight: .bold, design: .rounded))
                Text("Special New Year coupons from our partners will be waiting in these presents. Thank you for celebrating with CozyMacWeather!")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// What's inside a gift: a coupon from a partner — or, while there are none yet, a promise of one.
private struct CouponCard: View {
    let coupon: Coupon?
    let test: Bool
    var close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CouponDetails(coupon: coupon, test: test)
            HStack {
                Text("Saved in the Dashboard under Coupons").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Close", action: close)
            }
        }
        .padding(16)
        .frame(width: 300)
    }
}
