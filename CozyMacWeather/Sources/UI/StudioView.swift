import SwiftUI

/// Geometry of one display as Theme Studio draws it. Rects are display-local, AppKit style (origin bottom-left).
struct DisplayLayout {
    let name: String
    let size: CGSize
    let menuBarHeight: CGFloat
    let notch: ClosedRange<CGFloat>?
    let dock: CGRect?
    let widgets: [CGRect]

    @MainActor static func capture(_ screen: NSScreen) -> DisplayLayout {
        let frame = screen.frame
        let local = { (r: CGRect) in r.offsetBy(dx: -frame.minX, dy: -frame.minY) }
        let menuBar = max(frame.maxY - screen.visibleFrame.maxY, screen.safeAreaInsets.top)
        var notch: ClosedRange<CGFloat>?
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea, left.maxX < right.minX {
            notch = (left.maxX - frame.minX)...(right.minX - frame.minX)
        }
        var dock = WindowTracker.shared.dockFrame.flatMap { frame.intersects($0) ? local($0) : nil }
        if dock == nil, screen.visibleFrame.minY - frame.minY > 10 { // no exact frame yet: a centred estimate
            let height = screen.visibleFrame.minY - frame.minY
            dock = CGRect(x: frame.width * 0.2, y: 0, width: frame.width * 0.6, height: height)
        }
        let widgets = WindowTracker.fetchWindows().filter { $0.isWidget && frame.intersects($0.frame) }.map { local($0.frame) }
        return DisplayLayout(name: screen.localizedName, size: frame.size, menuBarHeight: menuBar > 0 ? menuBar : 24,
                             notch: notch, dock: dock, widgets: widgets)
    }
}

/// One editing session: a draft of the theme's setup that reaches the desktop only when saved.
@MainActor @Observable
final class StudioModel {
    let theme: Theme
    var draft: ThemeConfig
    private(set) var saved: ThemeConfig
    var selection: Decoration.ID?
    var screenName: String
    let layouts: [String: DisplayLayout]

    var isDirty: Bool { draft != saved }
    var layout: DisplayLayout? { layouts[screenName] ?? layouts.values.first }

    init(theme: Theme) {
        self.theme = theme
        let config = ThemeStore.shared.config(theme)
        saved = config
        draft = config
        screenName = (NSScreen.main ?? NSScreen.screens[0]).localizedName
        layouts = Dictionary(NSScreen.screens.map { ($0.localizedName, DisplayLayout.capture($0)) }, uniquingKeysWith: { a, _ in a })
    }

    func save() {
        ThemeStore.shared.save(draft, for: theme)
        saved = draft
    }

    func revert() {
        draft = saved
        selection = nil
    }

    /// New decorations stand on the Dock if there is one, otherwise near the bottom of the screen.
    func add(_ item: DecorationItem) {
        let floor = layout.map { l in (l.dock.map { $0.maxY } ?? 0) / l.size.height + 0.01 } ?? 0.05
        let decoration = Decoration(sprite: item.sprite, screen: screenName,
                                    x: 0.5 + Double.random(in: -0.15...0.15), y: floor, height: item.height)
        draft.decorations.append(decoration)
        selection = decoration.id
    }

    func removeSelection() {
        draft.decorations.removeAll { $0.id == selection }
        selection = nil
    }
}

/// Theme Studio: the user's own desktop with the theme on it, to set up and save.
struct StudioView: View {
    @Bindable var model: StudioModel
    var onBack: () -> Void = {}
    @State private var justSaved = false

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                DesktopCanvas(model: model)
                    .padding(28)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(white: 0.11))
                Divider()
                StudioInspector(model: model).frame(width: 300)
            }
        }
        .background {
            // Extra shortcuts: ⌃S saves like ⌘S, Delete removes the selected decoration.
            Group {
                Button("", action: save).keyboardShortcut("s", modifiers: .control)
                Button("", action: model.removeSelection).keyboardShortcut(.delete, modifiers: [])
                    .disabled(model.selection == nil)
            }
            .opacity(0)
        }
    }

    private var toolbar: some View {
        HStack(spacing: 12) {
            Button(action: onBack) {
                Label("Dashboard", systemImage: "chevron.left")
            }
            Spacer()
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .fill(LinearGradient(colors: model.theme.colors, startPoint: .top, endPoint: .bottom))
                    .frame(width: 20, height: 20)
                    .overlay(Image(systemName: model.theme.symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(.white))
                Text("\(model.theme.title) — Theme Studio").font(.headline)
                if justSaved {
                    Label("Saved", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
                } else if model.isDirty {
                    Text("Edited").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if model.layouts.count > 1 {
                Picker("Display", selection: $model.screenName) {
                    ForEach(model.layouts.keys.sorted(), id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Button("Revert", action: model.revert).disabled(!model.isDirty)
            Button("Save", action: save)
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!model.isDirty)
        }
        .controlSize(.large)
        .padding(.horizontal, 16)
        .frame(height: 54)
    }

    private func save() {
        guard model.isDirty else { return }
        model.save()
        withAnimation { justSaved = true }
        Task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation { justSaved = false }
        }
    }
}

// MARK: - Canvas

/// A scaled copy of one display: the theme's wallpaper and weather, the menu bar, Dock, widgets and decorations.
private struct DesktopCanvas: View {
    @Bindable var model: StudioModel

    var body: some View {
        if let layout = model.layout {
            GeometryReader { geo in
                let scale = min(geo.size.width / layout.size.width, geo.size.height / layout.size.height)
                let size = CGSize(width: layout.size.width * scale, height: layout.size.height * scale)
                desktop(layout, scale: scale, size: size)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.5), radius: 20, y: 10)
                    .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
        }
    }

    private func desktop(_ layout: DisplayLayout, scale: CGFloat, size: CGSize) -> some View {
        /// Display-local AppKit rect → canvas rect (origin top-left).
        func place(_ r: CGRect) -> CGRect {
            CGRect(x: r.minX * scale, y: (layout.size.height - r.maxY) * scale, width: r.width * scale, height: r.height * scale)
        }
        let christmas = model.theme == .christmas
        let snowCaps = christmas && model.draft.accumulation

        return ZStack(alignment: .topLeading) {
            ThemePreview(theme: model.theme, maxPixels: 2600)
                .frame(width: size.width, height: size.height)
                .clipped()
                .contentShape(Rectangle())
                .onTapGesture { model.selection = nil }

            ForEach(Array(layout.widgets.enumerated()), id: \.offset) { _, widget in
                let r = place(widget)
                WidgetPlaceholder(cornerRadius: 20 * scale)
                    .frame(width: r.width, height: r.height)
                    .overlay(alignment: .top) { if snowCaps { SnowCap(width: r.width, scale: scale) } }
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
            }

            if let dock = layout.dock {
                let r = place(dock.insetBy(dx: 0, dy: 4))
                RoundedRectangle(cornerRadius: 16 * scale, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: 16 * scale, style: .continuous).strokeBorder(.white.opacity(0.35)))
                    .overlay {
                        HStack(spacing: 6 * scale) {
                            ForEach(0..<max(1, Int(r.width / max(r.height, 1))), id: \.self) { _ in
                                RoundedRectangle(cornerRadius: 9 * scale, style: .continuous).fill(.white.opacity(0.3))
                                    .aspectRatio(1, contentMode: .fit)
                            }
                        }
                        .padding(5 * scale)
                    }
                    .frame(width: r.width, height: r.height)
                    .overlay(alignment: .top) { if snowCaps { SnowCap(width: r.width, scale: scale) } }
                    .offset(x: r.minX, y: r.minY)
                    .allowsHitTesting(false)
            }

            menuBar(layout, scale: scale, width: size.width)

            if christmas && model.draft.christmasFrame {
                GarlandPreview(scale: scale).allowsHitTesting(false)
            }

            ForEach($model.draft.decorations) { $decoration in
                if decoration.screen == layout.name {
                    DecorationView(decoration: $decoration, canvas: size, scale: scale,
                                   selected: model.selection == decoration.id) { model.selection = decoration.id }
                }
            }
        }
        .coordinateSpace(name: "desktop")
    }

    private func menuBar(_ layout: DisplayLayout, scale: CGFloat, width: CGFloat) -> some View {
        let height = layout.menuBarHeight * scale
        return ZStack {
            Rectangle().fill(.ultraThinMaterial)
            HStack(spacing: 10 * scale) {
                Image(systemName: "apple.logo").font(.system(size: 13 * scale))
                ForEach([28.0, 40, 34, 46], id: \.self) { w in
                    Capsule().fill(.primary.opacity(0.35)).frame(width: w * scale, height: 5 * scale)
                }
                Spacer()
                Image(systemName: model.theme.symbol).font(.system(size: 12 * scale))
                Capsule().fill(.primary.opacity(0.35)).frame(width: 60 * scale, height: 5 * scale)
            }
            .padding(.horizontal, 14 * scale)
            if let notch = layout.notch {
                UnevenRoundedRectangle(bottomLeadingRadius: 8 * scale, bottomTrailingRadius: 8 * scale)
                    .fill(.black)
                    .frame(width: (notch.upperBound - notch.lowerBound) * scale)
                    .position(x: (notch.lowerBound + notch.upperBound) / 2 * scale, y: height / 2)
            }
        }
        .frame(width: width, height: height)
        .environment(\.colorScheme, .dark)
        .allowsHitTesting(false)
    }
}

/// Where a desktop widget sits.
private struct WidgetPlaceholder: View {
    let cornerRadius: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(.ultraThinMaterial)
            .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.75), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            .overlay {
                Label("Widget", systemImage: "square.grid.2x2")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .environment(\.colorScheme, .dark)
    }
}

/// A soft white ridge of snow along a top edge.
private struct SnowCap: View {
    let width: CGFloat
    let scale: CGFloat

    var body: some View {
        Capsule()
            .fill(.white)
            .overlay(Capsule().strokeBorder(Color(red: 0.7, green: 0.8, blue: 0.93), lineWidth: 1))
            .frame(width: width + 6 * scale, height: max(4, 12 * scale))
            .offset(y: -max(2, 6 * scale))
    }
}

/// Simplified Christmas frame for the preview: a green garland with twinkling bulbs around the edge.
private struct GarlandPreview: View {
    let scale: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 10)) { timeline in
            Canvas { ctx, size in
                let inset = 6 * scale, rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
                ctx.stroke(Path(rect), with: .color(Color(red: 0.12, green: 0.38, blue: 0.2)), lineWidth: 12 * scale)
                let t = timeline.date.timeIntervalSinceReferenceDate
                let colors: [Color] = [.red, .yellow, .green, .blue, .pink]
                let step = max(10, 46 * scale)
                var points: [CGPoint] = []
                for x in stride(from: rect.minX, through: rect.maxX, by: step) { points += [CGPoint(x: x, y: rect.minY), CGPoint(x: x, y: rect.maxY)] }
                for y in stride(from: rect.minY + step, to: rect.maxY, by: step) { points += [CGPoint(x: rect.minX, y: y), CGPoint(x: rect.maxX, y: y)] }
                for (i, p) in points.enumerated() {
                    let glow = 0.6 + 0.4 * sin(t * 2.5 + Double(i) * 1.7), r = max(1.5, 4 * scale)
                    ctx.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(colors[i % colors.count].opacity(glow)))
                }
            }
        }
    }
}

/// A placed sprite you can drag around the desktop.
private struct DecorationView: View {
    @Binding var decoration: Decoration
    let canvas: CGSize
    let scale: CGFloat
    let selected: Bool
    let onSelect: () -> Void
    @State private var grab: CGSize?

    var body: some View {
        if let image = SpriteLibrary.image(decoration.sprite) {
            let height = decoration.height * scale
            let width = height * image.size.width / max(image.size.height, 1)
            Image(nsImage: image)
                .resizable()
                .frame(width: width, height: height)
                .overlay {
                    if selected {
                        RoundedRectangle(cornerRadius: 4)
                            .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 2, dash: [5, 3]))
                            .padding(-4)
                    }
                }
                .contentShape(Rectangle())
                .position(x: decoration.x * canvas.width, y: (1 - decoration.y) * canvas.height - height / 2)
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named("desktop"))
                    .onChanged { drag in
                        onSelect()
                        // Keep the point that was grabbed under the pointer.
                        let offset = grab ?? CGSize(width: decoration.x * canvas.width - drag.startLocation.x,
                                                    height: (1 - decoration.y) * canvas.height - drag.startLocation.y)
                        grab = offset
                        decoration.x = min(max((drag.location.x + offset.width) / canvas.width, 0), 1)
                        decoration.y = min(max(1 - (drag.location.y + offset.height) / canvas.height, 0), 1)
                    }
                    .onEnded { _ in grab = nil })
        }
    }
}

// MARK: - Inspector

private struct StudioInspector: View {
    @Bindable var model: StudioModel

    private var selectedIndex: Int? { model.draft.decorations.firstIndex { $0.id == model.selection } }

    var body: some View {
        Form {
            Section(model.theme == .christmas ? "Snowfall" : "Rain") {
                Slider(value: $model.draft.intensity, in: 0...1) { Text("Intensity") }
                Slider(value: $model.draft.wind, in: -1...1) { Text("Wind") }
                if model.theme == .christmas {
                    Toggle("Snow piles up on windows, widgets & Dock", isOn: $model.draft.accumulation)
                    Toggle("Drifts slowly melt", isOn: $model.draft.melting).disabled(!model.draft.accumulation)
                    Toggle("Christmas frame around the screen", isOn: $model.draft.christmasFrame)
                } else {
                    Toggle("Water runs down windows & widgets", isOn: $model.draft.accumulation)
                }
            }

            if !model.theme.decorationItems.isEmpty {
                Section {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(model.theme.decorationItems) { item in
                            Button { model.add(item) } label: {
                                VStack(spacing: 4) {
                                    if let image = SpriteLibrary.image(item.sprite) {
                                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).frame(height: 40)
                                    }
                                    Text(item.title).font(.caption2).lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, minHeight: 62)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                } header: {
                    Text("Decorations")
                } footer: {
                    Text("Click to add, then drag it anywhere on your desktop.").font(.caption).foregroundStyle(.secondary)
                }
            }

            if let i = selectedIndex {
                Section("Selected decoration") {
                    Slider(value: $model.draft.decorations[i].height, in: 16...320) { Text("Size") }
                    Button("Remove", role: .destructive, action: model.removeSelection)
                }
            }

            if model.theme == .christmas {
                Section {
                    HStack(spacing: 6) {
                        toy("Tree", "tree.fill") { DesktopToysEngine.request(.tree) }
                        toy("Cable Car", "cablecar.fill") { DesktopToysEngine.request(.cableCar) }
                        toy("Plow", "truck.pickup.side.fill") { DesktopToysEngine.request(.snowplow) }
                        toy("Cloud", "cloud.snow.fill") { DesktopToysEngine.beginDrawingCloud() }
                    }
                } header: {
                    Text("Live toys")
                } footer: {
                    Text("These appear on your desktop right away.").font(.caption).foregroundStyle(.secondary)
                }
            }

            Section {
                Text("Your desktop changes when you save (⌘S).").font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func toy(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: symbol)
                Text(title).font(.caption2)
            }
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
    }
}
