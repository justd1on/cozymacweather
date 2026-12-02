import AppKit
import SwiftUI

// The New Year countdown in the top-left corner of the desktop, from the moment the theme is on: how long until
// midnight on 31 December where the user celebrates (click the city to choose any of the world's time zones).
// Lively, not dry text: the numbers roll over, the title shimmers, the whole thing floats and the last ten seconds
// beat. In the last ten seconds it makes way for the big show in the middle (`NewYearShow`). It sits on the desktop
// (behind app windows), like a widget.

@MainActor
final class NewYearClock: NSPanel {
    static let size = CGSize(width: 660, height: 200)

    init() {
        super.init(contentRect: CGRect(origin: .zero, size: Self.size), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        let host = NSHostingView(rootView: NewYearClockView(
            pickZone: { [weak self] in self?.showPicker() },
            toScreen: { [weak self] p in
                guard let self else { return p }
                return CGPoint(x: self.frame.minX + p.x, y: self.frame.maxY - p.y)
            }))
        host.frame = CGRect(origin: .zero, size: Self.size)
        contentView = host
    }

    override var canBecomeKey: Bool { true } // the time-zone search field

    private var picker: NSPopover?

    /// A click brings the app forward first, so the click reaches the city or a present at once (a panel that
    /// isn't key would swallow it, and an inactive app's popover would close straight away).
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !NSApp.isActive || !isKeyWindow {
            NSApp.activate()
            makeKey()
        }
        super.sendEvent(event)
    }

    private func showPicker() {
        if let picker, picker.isShown { picker.close(); return }
        let popover = NSPopover()
        popover.behavior = .transient
        let settings = WeatherSettings.shared
        popover.contentViewController = NSHostingController(rootView: TimeZonePicker(
            selection: Binding(get: { settings.newYearZone }, set: { settings.newYearZone = $0 }),
            done: { [weak popover] in popover?.close() }))
        guard let view = contentView else { return }
        // under the city's name
        popover.show(relativeTo: CGRect(x: 6, y: view.bounds.height - NewYearClockView.cityBottom, width: 150, height: 26),
                     of: view, preferredEdge: .minY)
        picker = popover
    }

    /// Puts it in the top-left corner of `screen`, under the menu bar.
    func show(on screen: NSScreen?) {
        guard let screen else { return }
        let v = screen.visibleFrame
        setFrameOrigin(CGPoint(x: v.minX + 14, y: v.maxY - Self.size.height - 8))
        if !isVisible { orderFrontRegardless() }
    }
}

/// The playful lettering: Chalkboard SE (a friendly hand-drawn round face that ships with every Mac).
private func playful(_ size: CGFloat, bold: Bool = true) -> Font {
    .custom(bold ? "ChalkboardSE-Bold" : "ChalkboardSE-Regular", size: size)
}

private let goldFill = LinearGradient(colors: [Color(red: 1, green: 0.95, blue: 0.78), Color(red: 1, green: 0.78, blue: 0.34)],
                                      startPoint: .top, endPoint: .bottom)
private let darkGold = Color(red: 0.45, green: 0.27, blue: 0.04)

/// Text with a dark-gold outline round its letters (drawn as a ring of copies behind it).
private struct Outlined: View {
    let text: String
    let font: Font
    var width: CGFloat = 2
    var fill: AnyShapeStyle = AnyShapeStyle(goldFill)

    var body: some View {
        ZStack {
            ForEach(0..<12, id: \.self) { k in
                let a = Double(k) / 12 * 2 * .pi
                Text(text).font(font).foregroundStyle(darkGold).offset(x: cos(a) * width, y: sin(a) * width)
            }
            Text(text).font(font).foregroundStyle(fill)
        }
    }
}

struct NewYearClockView: View {
    var pickZone: () -> Void
    var toScreen: (CGPoint) -> CGPoint
    @Bindable private var settings = WeatherSettings.shared
    @State private var appeared = false
    /// From the top of the panel down to the bottom of the city's name (where the time-zone list opens).
    static let cityBottom: CGFloat = 186

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 15)) { timeline in // (its motions are slow: 15 fps is plenty)
            face(now: timeline.date, t: timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600))
        }
        .frame(width: NewYearClock.size.width, height: NewYearClock.size.height, alignment: .topLeading)
        .environment(\.colorScheme, .dark)
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.7)) { appeared = true } }
    }

    private func face(now: Date, t: Double) -> some View {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = settings.newYearTimeZone
        let next = Fireworks.nextNewYear(after: now), last = Fireworks.lastNewYear(before: now)
        let left = max(Int(next.timeIntervalSince(now).rounded(.up)), 0)
        let celebrating = now.timeIntervalSince(last) < 3600 // the first hour of the year
        // The year on it: the coming one; once it's here, the new one — a test midnight pretends to be the coming New Year.
        let thisYear = calendar.component(.year, from: now)
        let year = celebrating ? (Fireworks.testMidnight != nil ? thisYear + 1 : thisYear) : thisYear + 1
        let second = now.timeIntervalSince1970.truncatingRemainder(dividingBy: 1)
        let beat = exp(-second * 5)                       // a little thump at every second
        let finalTen = !celebrating && left <= 10
        let float = sin(t * 0.9) * 2.5

        return VStack(alignment: .leading, spacing: 2) {
            // Title: shimmering, with twinkling sparkles either side.
            HStack(spacing: 8) {
                twinkle(t, 0)
                Outlined(text: celebrating ? "It's here!" : "Counting down to \(String(year))", font: playful(19), width: 1.4,
                         fill: AnyShapeStyle(shimmer(t)))
                twinkle(t, 1.7)
            }
            .offset(x: appeared ? 0 : -40).opacity(appeared ? 1 : 0)

            ZStack(alignment: .leading) {
                // the glow: only under the numbers
                Ellipse()
                    .fill(RadialGradient(colors: [Color(red: 1, green: 0.62, blue: 0.22).opacity(0.55 + 0.25 * beat),
                                                  Color(red: 1, green: 0.62, blue: 0.22).opacity(0.18), .clear],
                                         center: .center, startRadius: 4, endRadius: 200))
                    .frame(width: celebrating ? 420 : (left >= 86400 ? 470 : 360), height: 84)
                    .offset(x: -10, y: 36) // (soft by itself: no blur, which cost a CPU core redrawn 24 times a second)
                if celebrating {
                    Outlined(text: "Happy New Year!", font: playful(56), width: 2.6)
                        .scaleEffect(1 + 0.05 * sin(t * 4), anchor: .leading)
                        .rotationEffect(.degrees(sin(t * 2.2) * 2), anchor: .leading)
                } else {
                    HStack(alignment: .top, spacing: 6) {
                        if left >= 86400 { unit(left / 86400, "days", pad: false, beat: 0); Spacer().frame(width: 10) }
                        unit((left / 3600) % 24, "hrs", beat: 0); colon(beat)
                        unit((left / 60) % 60, "min", beat: 0); colon(beat)
                        unit(left % 60, "sec", beat: beat)
                    }
                    .scaleEffect(finalTen ? 1 + 0.12 * beat : 1, anchor: .leading)
                }
            }
            .offset(y: float)
            .scaleEffect(appeared ? 1 : 0.6, anchor: .leading).opacity(appeared ? 1 : 0)

            ZStack { // the city: a click opens the list of time zones (its shadow is a dark copy: no shadow filter per frame)
                cityLabel.foregroundStyle(.black.opacity(0.75)).offset(x: 1, y: 1.5)
                cityLabel.foregroundStyle(.white.opacity(0.9))
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
            .onTapGesture { pickZone() }
            .help("Where do you celebrate? Midnight comes in this time zone — click to change it.")
            .opacity(appeared ? 1 : 0)

        }
        .padding(.leading, 6)
        .padding(.top, 4)
    }

    /// A big rolling number with its unit underneath.
    private func unit(_ value: Int, _ label: String, pad: Bool = true, beat: Double) -> some View {
        VStack(spacing: -6) {
            ZStack { // the new number drops in from above, the old one out below (no blur, unlike .numericText)
                Outlined(text: pad ? String(format: "%02d", value) : "\(value)", font: playful(60), width: 2.6)
                    .id(value)
                    .transition(.asymmetric(insertion: .offset(y: -22).combined(with: .opacity),
                                            removal: .offset(y: 22).combined(with: .opacity)))
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.7), value: value)
            .scaleEffect(1 + 0.06 * beat, anchor: .bottom)
            Outlined(text: label, font: playful(14), width: 1.2)
        }
        .fixedSize()
    }

    private func colon(_ beat: Double) -> some View {
        Outlined(text: ":", font: playful(50), width: 2.2)
            .opacity(0.55 + 0.45 * (1 - beat))
            .padding(.top, 2)
    }

    /// The title's gold with a band of light sweeping across it every few seconds.
    private func shimmer(_ t: Double) -> LinearGradient {
        let p = (t * 0.45).truncatingRemainder(dividingBy: 2.2) - 0.6
        return LinearGradient(stops: [.init(color: Color(red: 1, green: 0.78, blue: 0.34), location: 0),
                                      .init(color: Color(red: 1, green: 0.78, blue: 0.34), location: max(p - 0.15, 0)),
                                      .init(color: .white, location: min(max(p, 0), 1)),
                                      .init(color: Color(red: 1, green: 0.78, blue: 0.34), location: min(max(p + 0.15, 0), 1)),
                                      .init(color: Color(red: 1, green: 0.78, blue: 0.34), location: 1)],
                              startPoint: .leading, endPoint: .trailing)
    }

    private func twinkle(_ t: Double, _ phase: Double) -> some View {
        ZStack { // the dark-gold edge is a copy behind it (a shadow filter would be redrawn every frame)
            Image(systemName: "sparkle").foregroundStyle(darkGold).offset(x: 1, y: 1)
            Image(systemName: "sparkle").foregroundStyle(goldFill)
        }
        .font(.system(size: 15, weight: .black))
        .scaleEffect(0.7 + 0.45 * max(sin(t * 2.4 + phase), 0))
        .rotationEffect(.degrees(t * 40 + phase * 60))
    }

    private var cityLabel: some View {
        HStack(spacing: 5) {
            Text(TimeZonePicker.city(settings.newYearZone))
            Image(systemName: "chevron.down").font(.system(size: 11, weight: .heavy))
        }
        .font(playful(16))
    }
}

/// Every time zone in the world, searchable by city, region or offset; the Mac's own one on top.
struct TimeZonePicker: View {
    @Binding var selection: String
    var done: () -> Void
    @State private var query = ""

    private static let all: [(id: String, city: String, region: String, seconds: Int)] = {
        TimeZone.knownTimeZoneIdentifiers.compactMap { id -> (String, String, String, Int)? in
            guard let zone = TimeZone(identifier: id) else { return nil }
            let region = id.split(separator: "/").first.map(String.init) ?? ""
            return (id, city(id), region, zone.secondsFromGMT())
        }
        .sorted { ($0.3, $0.1) < ($1.3, $1.1) }
    }()

    static func city(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).replacingOccurrences(of: "_", with: " ")
    }

    static func offset(_ zone: TimeZone, at date: Date = Date()) -> String {
        let s = zone.secondsFromGMT(for: date), sign = s < 0 ? "−" : "+", a = abs(s)
        return a % 3600 == 0 ? "UTC\(sign)\(a / 3600)" : String(format: "UTC%@%d:%02d", sign, a / 3600, (a % 3600) / 60)
    }

    private var shown: [(id: String, city: String, region: String, seconds: Int)] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Self.all }
        return Self.all.filter { z in
            z.city.lowercased().contains(q) || z.region.lowercased().contains(q) || z.id.lowercased().contains(q)
                || Self.offset(TimeZone(identifier: z.id) ?? .current).lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Where do you celebrate?").font(.headline)
            TextField("Search a city or region", text: $query).textFieldStyle(.roundedBorder)
            Button {
                selection = TimeZone.current.identifier; done()
            } label: {
                Label("My Mac's time zone (\(Self.city(TimeZone.current.identifier)))", systemImage: "location.fill")
            }
            .buttonStyle(.link)
            List(shown, id: \.id) { z in
                Button {
                    selection = z.id; done()
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(z.city).fontWeight(z.id == selection ? .bold : .regular)
                            Text(z.region).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(Self.offset(TimeZone(identifier: z.id) ?? .current)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        if z.id == selection { Image(systemName: "checkmark").foregroundStyle(Color.accentColor) }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
        .padding(14)
        .frame(minWidth: 300, idealWidth: 330, minHeight: 240, idealHeight: 420)
    }
}
