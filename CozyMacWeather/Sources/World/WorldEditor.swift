import AppKit
import SwiftUI
import ImageIO

/// Theme Studio is the desktop itself: a palette sits above the Dock, and things are placed straight onto the
/// real windows, Dock, widgets, screen bottom and flying islands. Edits are live; Save keeps them.
@MainActor @Observable
final class WorldEditor {
    static let shared = WorldEditor()

    private(set) var isEditing = false
    private(set) var theme: Theme?
    var draft = ThemeConfig() { didSet { if isEditing { ThemeStore.shared.preview(draft) } } }
    private(set) var saved = ThemeConfig()
    var held: WorldItem? {
        didSet {
            if !Lights.isString(held?.kind ?? "") { lightsStart = nil }
            overlays.forEach { $0.refresh() }
        }
    }
    /// Something being dragged out of the palette: where the pointer is (global screen points). The overlays draw it
    /// there; nothing goes through the system's drag and drop (which made text clippings on the desktop).
    var paletteDrag: CGPoint? { didSet { overlays.forEach { $0.refresh() } } }
    @ObservationIgnored var paletteFrame: CGRect { palette?.frame ?? .zero }

    func dragFromPalette(_ item: WorldItem) {
        if held?.kind != item.kind { held = item }
        paletteDrag = NSEvent.mouseLocation
    }

    /// Let go: it lands where the pointer is (back on the palette: nothing happens).
    func dropFromPalette() {
        defer { paletteDrag = nil }
        guard let item = held, paletteDrag != nil else { return }
        let p = NSEvent.mouseLocation
        if paletteFrame.insetBy(dx: -4, dy: -4).contains(p) { if lightsStart == nil { held = nil }; return }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(p) }) else { return }
        let local = CGPoint(x: p.x - screen.frame.minX, y: p.y - screen.frame.minY)
        if Lights.isString(item.kind) {
            tieLights(at: local, on: screen, keepGoing: false) // the first end; a click ties the other
        } else {
            place(item, at: local, on: screen)
            held = nil
        }
        overlays.first { $0.target == screen }?.makeKey()
    }

    /// Stringing lights: the first end, tied already; the next click ties the other.
    var lightsStart: (anchor: WorldAnchor, point: CGPoint, screen: String)? { didSet { overlays.forEach { $0.refresh() } } }
    var selection: UUID? { didSet { overlays.forEach { $0.refresh() } } }
    var isDirty: Bool { draft != saved }
    /// Latest world layout of each display, kept fresh by the character windows while editing.
    var layouts: [String: WorldLayout] = [:]

    var onExit: (_ toDashboard: Bool) -> Void = { _ in }
    /// New Year's Eve: try midnight out now (the scene is saved, the editor closes, the countdown jumps to 5 s).
    var onTestMidnight: () -> Void = {}
    var onSummonStorm: () -> Void = {}
    var onEggHunt: () -> Void = {}
    var onCupid: () -> Void = {}
    var onSpooks: () -> Void = {}
    var onRainbow: () -> Void = {}
    var onGulls: () -> Void = {}
    /// Developer version: Santa flies in now (Christmas; needs a house, and Santa not caught yet).
    var onSanta: () -> Void = {}

    @ObservationIgnored private var overlays: [EditorOverlay] = []
    @ObservationIgnored private var palette: NSPanel?

    var objects: [WorldObject] { draft.world }

    func begin(_ theme: Theme) {
        guard !isEditing else { return }
        self.theme = theme
        saved = ThemeStore.shared.config(theme)
        draft = saved
        isEditing = true
        held = nil; selection = nil
        DesktopIcons.shared.start() // lamps hang from folders
        overlays = NSScreen.screens.map { EditorOverlay(screen: $0) }
        overlays.forEach { $0.orderFrontRegardless() }
        showPalette()
        NSApp.activate()
        overlays.first?.makeKey()
    }

    func save() {
        guard let theme else { return }
        refreshAnchors()
        ThemeStore.shared.save(draft, for: theme)
        saved = draft
        // Opened from a preset: the preset keeps up too (its scene, picture and backgrounds).
        if let preset, PresetStore.shared.preset(preset)?.theme == theme.rawValue {
            PresetStore.shared.update(preset, config: draft, layout: layouts[(NSScreen.main ?? NSScreen.screens[0]).localizedName])
        }
    }

    /// Spots from older scenes are kept the current way, as they are seen now, so they stay put from now on: the
    /// Dock from its nearer end (not a fraction of its width, which changes with the apps open), widgets by size
    /// and place (not their name), windows also by where they were.
    private func refreshAnchors() {
        var world = draft.world
        for i in world.indices {
            guard let layout = layouts[world[i].anchor.screen] else { continue }
            world[i].anchor = layout.refreshed(world[i].anchor)
            if let b = world[i].anchor2 { world[i].anchor2 = layout.refreshed(b) }
        }
        if world != draft.world { draft.world = world }
    }

    /// The preset being edited (opened from the Dashboard or the studio's Presets menu, or just saved as one): saving
    /// goes into it. Nil: a plain theme. Kept while its theme plays, so the studio opened again still saves into it.
    var preset: UUID?
    /// Opens a saved scene (the Presets menu): set by the app.
    @ObservationIgnored var onOpenPreset: (Preset) -> Void = { _ in }

    /// The Presets menu: what's here is saved first, then the chosen preset opens (its theme, scene and backgrounds).
    func openPreset(_ p: Preset) {
        finish(save: true)
        onOpenPreset(p)
    }

    /// Leaves editing. Unsaved changes are kept only when `save` is true.
    func finish(save: Bool, toDashboard: Bool = false) {
        guard isEditing else { return }
        if save { self.save() } else { ThemeStore.shared.preview(saved) }
        isEditing = false
        held = nil; selection = nil
        DesktopIcons.shared.stop()
        overlays.forEach { $0.close() }; overlays = []
        palette?.close(); palette = nil
        FolderThemer.sync() // cancelled: the folders go back to what was saved
        onExit(toDashboard)
    }

    func layout(for screen: String) -> WorldLayout? { layouts[screen] }

    /// Folder Themes: every folder on the Desktop wears this one now (clicking the one already on: normal folders).
    func pickFolderTheme(_ kind: String) {
        draft.folderTheme = draft.folderTheme == kind ? nil : kind
        Sound.play(.pop, volume: 0.6)
        FolderThemer.sync()
    }

    /// Start Over: the scene is emptied and saved that way at once — gone for good. Presets are never touched: one
    /// that was open is let go of (it stays in Presets as it was), so saving from here on doesn't change it.
    func startOver() {
        guard isEditing else { return }
        preset = nil
        held = nil; selection = nil
        draft.world = []
        draft.folderTheme = nil
        FolderThemer.sync()
        save()
        Sound.play(.swoosh, volume: 0.5)
    }

    /// Keeps the scene on the desktop as a named preset (with a picture of it).
    /// Saves the scene as a new preset, which is then the one being edited. False: the name is empty or taken.
    @discardableResult
    func saveAsPreset(named name: String) -> Bool {
        guard let theme else { return false }
        refreshAnchors()
        let screen = (NSScreen.main ?? NSScreen.screens[0]).localizedName
        guard let id = PresetStore.shared.save(name: name, theme: theme, config: draft, layout: layouts[screen]) else { return false }
        preset = id
        Sound.play(.sparkle, volume: 0.6)
        return true
    }

    // MARK: Editing

    func place(_ item: WorldItem, at p: CGPoint, on screen: NSScreen) {
        Sound.play(.pop, volume: 0.6)
        guard let layout = layouts[screen.localizedName] else { return }
        guard let spot = anchor(for: item.kind, at: p, in: layout, screen: screen) else { return } // a lamp needs a folder
        var object = WorldObject(kind: item.kind, anchor: spot, height: item.height)
        if object.anchor.kind == .island, let island = draft.world.first(where: { $0.id.uuidString == object.anchor.key }),
           let h = WorldArt.heightOnIsland(item.kind, islandHeight: island.height) {
            object.height = h // a house on an island is built at the island's scale
        }
        draft.world.append(object)
        selection = object.id
    }

    func move(_ id: UUID, to p: CGPoint, on screen: NSScreen) {
        guard let layout = layouts[screen.localizedName], let i = draft.world.firstIndex(where: { $0.id == id }) else { return }
        if let spot = anchor(for: draft.world[i].kind, at: p, in: layout, screen: screen, ignoring: id) { draft.world[i].anchor = spot }
    }

    /// A Christmas Cannon's white dot dragged to `p`: it points that way, and fires harder the farther the dot is.
    func aimCannon(_ id: UUID, at p: CGPoint, on screen: NSScreen) {
        guard let layout = layouts[screen.localizedName], let placed = layout.placed.first(where: { $0.object.id == id }),
              let i = draft.world.firstIndex(where: { $0.id == id }) else { return }
        let pivot = Cannon.geometry(placed).pivot
        var a = atan2(Double(p.y - pivot.y), Double(p.x - pivot.x))
        if a < -.pi / 2 { a += 2 * .pi } // down to the left: past π, not below −π/2
        draft.world[i].aim = min(max(a, -0.6), .pi + 0.6)
        let reach = Double(hypot(p.x - pivot.x, p.y - pivot.y))
        draft.world[i].power = min(max(reach * Self.powerPerPoint, Cannon.powerRange.lowerBound), Cannon.powerRange.upperBound)
    }
    /// The aiming dot's distance from the trunnion, in points, per point of firing speed.
    static let powerPerPoint = 11.0
    static func aimHandle(_ g: Cannon.Geometry) -> CGPoint {
        let d = g.power / CGFloat(powerPerPoint)
        return CGPoint(x: g.pivot.x + g.dir.dx * d, y: g.pivot.y + g.dir.dy * d)
    }

    func resize(_ id: UUID, by factor: Double) {
        guard let i = draft.world.firstIndex(where: { $0.id == id }) else { return }
        draft.world[i].height = min(max(draft.world[i].height * factor, 16), 600)
    }

    func remove(_ id: UUID) {
        Sound.play(.swoosh, volume: 0.4)
        // An island takes what stands on it; a firework takes its fuses.
        draft.world.removeAll { $0.id == id || $0.anchor.key == id.uuidString || WorldLayout.isFuse($0, to: id) }
        if selection == id { selection = nil }
    }

    /// The folder a lamp near `p` would hang from (within reach of the pointer).
    static func folder(near p: CGPoint, in layout: WorldLayout) -> (name: String, picture: CGRect)? {
        layout.folders.map { f in (f, hypot(max(f.picture.minX - p.x, 0, p.x - f.picture.maxX), max(f.picture.minY - p.y, 0, p.y - f.picture.maxY))) }
            .filter { $0.1 < 60 }.min { $0.1 < $1.1 }?.0
    }

    /// The widget or window whose bottom edge is just above `p` (a lamp clicked there hangs from it).
    static func underside(above p: CGPoint, in layout: WorldLayout) -> WorldSurface? {
        layout.surfaces.compactMap { s -> (WorldSurface, CGFloat)? in
            guard let bottom = layout.underside(of: s), p.x >= min(s.from.x, s.to.x), p.x <= max(s.from.x, s.to.x),
                  bottom - p.y >= -10, bottom - p.y < 140 else { return nil }
            return (s, bottom - p.y)
        }.min { $0.1 < $1.1 }?.0
    }

    /// Where a hanging lamp put at `p` would be tied, and what to call that place.
    func hangSpot(at p: CGPoint, in layout: WorldLayout, screen: NSScreen) -> (hook: CGPoint, label: String)? {
        guard let a = anchor(for: WorldArt.lamp, at: p, in: layout, screen: screen), let hook = layout.hook(for: a) else { return nil }
        switch a.kind {
        case .icon: return (hook, "Hang it on \(a.key)")
        case .widget: return (hook, "Hang it under this widget")
        case .window: return (hook, "Hang it under this window")
        default: return (hook, "Hang it from the top of the screen")
        }
    }

    /// Islands float where they are put; lamps hang from the nearest folder; everything else drops onto the surface
    /// below the pointer.
    func anchor(for kind: String, at p: CGPoint, in layout: WorldLayout, screen: NSScreen, ignoring: UUID? = nil) -> WorldAnchor? {
        let size = screen.frame.size
        if WorldArt.isHanging(kind) { // a folder near the pointer; else the widget or window above it; else the screen's top
            if let f = Self.folder(near: p, in: layout) { return WorldAnchor(kind: .icon, key: f.name, screen: screen.localizedName, x: 0) }
            if let s = Self.underside(above: p, in: layout) {
                return s.anchor(at: p.x, screen: screen.localizedName, y: -1)
            }
            return WorldAnchor(kind: .free, screen: screen.localizedName, x: Double(p.x / size.width), y: -1)
        }
        if WorldArt.isIsland(kind) {
            return WorldAnchor(kind: .free, screen: screen.localizedName, x: Double(p.x / size.width), y: Double(p.y / size.height))
        }
        // Put right on a surface (or just above it): it stands there. Anywhere else: it stays exactly where it
        // was put (a person there falls to whatever is below once the editing is done).
        let candidates = layout.surfaces.filter { if case .island(let id) = $0.kind { return id != ignoring } else { return true } }
        let near = candidates.filter { s in
            p.x >= min(s.from.x, s.to.x) && p.x <= max(s.from.x, s.to.x) && p.y - s.y(at: p.x) > -16 && p.y - s.y(at: p.x) < 28
        }.min { abs(p.y - $0.y(at: p.x)) < abs(p.y - $1.y(at: p.x)) }
        guard let surface = near else {
            return WorldAnchor(kind: .free, screen: screen.localizedName, x: Double(p.x / size.width), y: Double(p.y / size.height))
        }
        return surface.anchor(at: p.x, screen: screen.localizedName)
    }

    // MARK: Layers

    /// A row of the Layers strip: something placed, an app window, the Dock (always in front) or the background.
    struct LayerRow: Identifiable, Equatable {
        enum Kind: Equatable { case object(UUID), window(CGWindowID), dock, background }
        let kind: Kind
        var sprite = ""     // an object: what it is (its picture)
        var title = ""
        var detail = ""
        var locked = false  // stays where it is (the Dock and its things, the background)
        var id: String {
            switch kind {
            case .object(let id): "o\(id.uuidString)"
            case .window(let id): "w\(id)"
            case .dock: "dock"
            case .background: "background"
            }
        }
    }

    /// The display the palette is on: Layers lists what's there.
    var paletteScreen: NSScreen { palette?.screen ?? NSScreen.main ?? NSScreen.screens[0] }

    /// Things that walk or drive about once the studio closes: wherever they are decides what hides them.
    private static func roams(_ kind: String) -> Bool {
        WorldArt.personStyle(kind) != nil || kind == WorldArt.snowplow || kind == WorldArt.santa
    }

    /// Front to back: the Dock's things, then each window (not one filling the screen) under the things just in
    /// front of it, then the things behind every window, and last the background.
    func layerRows() -> [LayerRow] {
        let screen = paletteScreen
        guard isEditing, let layout = layouts[screen.localizedName] else { return [] }
        let titles = Dictionary(WorldItem.items(for: theme).map { ($0.kind, $0.title) }, uniquingKeysWith: { a, _ in a })
        let order = Dictionary(draft.world.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let entries = (layout.placed.map { ($0.object, $0.layer) } + layout.lights.map { ($0.object, $0.layer) })
            .filter { !Self.roams($0.0.kind) && order[$0.0.id] != nil }
            .sorted { order[$0.0.id]! > order[$1.0.id]! } // the front one first
        var listed = Set<UUID>()
        func rows(in layer: WorldLayout.Layer, locked: Bool = false) -> [LayerRow] {
            entries.filter { $0.1 == layer && !listed.contains($0.0.id) }.map { o, _ in
                listed.insert(o.id)
                let name = titles[o.kind] ?? (Lights.isString(o.kind) ? "Lights" : o.kind.split(separator: "/").last.map(String.init) ?? o.kind)
                return LayerRow(kind: .object(o.id), sprite: o.kind, title: name, locked: locked)
            }
        }
        var list: [LayerRow] = []
        let dock = rows(in: .dock, locked: true)
        if !dock.isEmpty { list.append(LayerRow(kind: .dock, title: "Dock", detail: "Always in front", locked: true)); list += dock }
        let visible = screen.visibleFrame
        for w in WindowTracker.shared.stack where w.frame.intersects(screen.frame) {
            list += rows(in: .window(w.id))
            let filling = w.frame.width >= visible.width - 4 && w.frame.height >= visible.height - 4
            if !filling { list.append(LayerRow(kind: .window(w.id), title: w.owner, detail: w.title)) }
        }
        for e in entries where !listed.contains(e.0.id) && e.1 != .back { list += rows(in: e.1) } // a window elsewhere
        list += rows(in: .back)
        list.append(LayerRow(kind: .background, title: "Background", detail: "Always at the back", locked: true))
        return list
    }

    /// The strip reordered (front first): each thing goes just in front of the window below it in the list (or
    /// behind every window), and stacks in the list's order.
    func applyLayers(_ rows: [LayerRow]) {
        let screen = paletteScreen
        guard let layout = layouts[screen.localizedName] else { return }
        var natural: [UUID: WorldLayout.Layer] = [:]
        for p in layout.placed { natural[p.object.id] = p.natural }
        for l in layout.lights { natural[l.object.id] = l.natural }
        var current = WorldLayout.Layer.back
        var chosen: [UUID: WorldLayout.Layer] = [:]
        var backToFront: [UUID] = []
        for row in rows.reversed() {
            switch row.kind {
            case .background: current = .back
            case .window(let id): current = .window(id)
            case .dock: break
            case .object(let id) where !row.locked:
                chosen[id] = current
                backToFront.append(id)
            case .object: break
            }
        }
        var world = draft.world
        for i in world.indices {
            guard let layer = chosen[world[i].id] else { continue }
            if world[i].anchor.kind == .island { world[i].layer = nil; continue } // it goes with its island
            world[i].layer = layer == natural[world[i].id] ? nil : WorldLayout.layerKey(layer)
        }
        // The listed things take each other's places in the scene, in their new order.
        let slots = world.indices.filter { chosen[world[$0].id] != nil }
        let byID = Dictionary(world.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (slot, id) in zip(slots, backToFront) { world[slot] = byID[id]! }
        if world != draft.world { draft.world = world }
    }

    // MARK: Christmas lights

    /// Where a click at `p` ties an end of a string of lights: a file or folder, the top edge of a widget, window,
    /// the Dock or an island, the side of the screen — or right there.
    static func snapEnd(_ p: CGPoint, in layout: WorldLayout, screen: NSScreen) -> (anchor: WorldAnchor, point: CGPoint, label: String?) {
        let name = screen.localizedName, size = screen.frame.size
        func gap(_ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY)) }
        if let icon = layout.icons.map({ ($0, gap($0.picture)) }).filter({ $0.1 < 16 }).min(by: { $0.1 < $1.1 })?.0 {
            return (WorldAnchor(kind: .icon, key: icon.name, screen: name, x: 0),
                    CGPoint(x: icon.picture.midX, y: icon.picture.maxY - 5), "“\(icon.name)”")
        }
        let edge = layout.surfaces.filter { s in
            p.x >= min(s.from.x, s.to.x) - 4 && p.x <= max(s.from.x, s.to.x) + 4 && abs(s.y(at: p.x) - p.y) < 12
        }.min { abs($0.y(at: p.x) - p.y) < abs($1.y(at: p.x) - p.y) }
        if let s = edge {
            let f = s.fraction(of: p.x)
            let label: String
            switch s.kind {
            case .widget: label = "Widget"
            case .window(let w): label = w.owner
            case .dock: label = "Dock"
            case .island: label = "Flying island"
            case .floor: label = "Screen bottom"
            }
            return (s.anchor(at: p.x, screen: name), s.point(at: f), label)
        }
        var q = p, label: String?
        if p.x < 22 { q.x = 0; label = "Screen edge" } else if p.x > size.width - 22 { q.x = size.width; label = "Screen edge" }
        return (WorldAnchor(kind: .free, screen: name, x: Double(q.x / size.width), y: Double(q.y / size.height)), q, label)
    }

    /// First click: ties the first end. Second click: hangs the string (⇧ goes on from its end to string another).
    func tieLights(at p: CGPoint, on screen: NSScreen, keepGoing: Bool) {
        guard let layout = layouts[screen.localizedName] else { return }
        let end: (anchor: WorldAnchor, point: CGPoint)
        if Lights.isFuse(held?.kind ?? "") { // a fuse is tied from one firework to another
            guard let tied = WorldLayout.fuseEnd(at: p, in: layout, screen: screen) else { return }
            end = tied
        } else {
            let snap = Self.snapEnd(p, in: layout, screen: screen)
            end = (snap.anchor, snap.point)
        }
        guard let start = lightsStart, start.screen == screen.localizedName else {
            lightsStart = (end.anchor, end.point, screen.localizedName)
            return
        }
        guard hypot(start.point.x - end.point.x, start.point.y - end.point.y) > 12 else { return } // same spot twice
        var object = WorldObject(kind: held?.kind ?? Lights.kind, anchor: start.anchor, height: 40)
        object.anchor2 = end.anchor
        object.cord = Double(Lights.cordLength(span: hypot(end.point.x - start.point.x, end.point.y - start.point.y)))
        draft.world.append(object)
        selection = object.id
        Sound.play(.sparkle, volume: 0.5)
        if keepGoing { lightsStart = (end.anchor, end.point, screen.localizedName) } else { lightsStart = nil; held = nil }
    }

    /// Re-ties one end of a string of lights.
    func moveEnd(_ id: UUID, second: Bool, to p: CGPoint, on screen: NSScreen) {
        guard let layout = layouts[screen.localizedName], let i = draft.world.firstIndex(where: { $0.id == id }) else { return }
        let end = Self.snapEnd(p, in: layout, screen: screen).anchor
        if second { draft.world[i].anchor2 = end } else { draft.world[i].anchor = end }
        // Re-hung by hand: a cord of the right length for its new span.
        if let a = layout.end(draft.world[i].anchor)?.point, let b = draft.world[i].anchor2.flatMap({ layout.end($0)?.point }) {
            draft.world[i].cord = Double(Lights.cordLength(span: hypot(b.x - a.x, b.y - a.y)))
        }
    }

    // MARK: Palette

    static let paletteSize = CGSize(width: 1080, height: 244)
    #if DEBUG
    /// Dev aid for `--snapshot`: the palette for `debugTheme` without opening the studio.
    var debugTheme: Theme? { get { theme } set { theme = newValue } }
    static var paletteForSnapshot: some View { PaletteView() }
    static var layersForSnapshot: some View {
        LayersPanel(sample: [
            LayerRow(kind: .dock, title: "Dock", detail: "Always in front", locked: true),
            LayerRow(kind: .object(UUID()), sprite: "xmas/gift_red", title: "Present", locked: true),
            LayerRow(kind: .object(UUID()), sprite: "npcs_props/tree_0", title: "Tree"),
            LayerRow(kind: .window(1), title: "Code", detail: "World.swift — cozymacweather.com"),
            LayerRow(kind: .object(UUID()), sprite: "island", title: "Flying island"),
            LayerRow(kind: .window(2), title: "Finder", detail: "Downloads"),
            LayerRow(kind: .object(UUID()), sprite: "house", title: "House"),
            LayerRow(kind: .background, title: "Background", detail: "Always at the back", locked: true),
        ])
    }
    #endif

    private func showPalette() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let size = Self.paletteSize
        let dockTop = WindowTracker.shared.dockFrame.map { $0.maxY - screen.frame.minY } ?? (screen.visibleFrame.minY - screen.frame.minY)
        let origin = CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.minY + max(dockTop, 0) + 12)
        let panel = PalettePanel(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingController(rootView: PaletteView())
        host.sizingOptions = [] // keep the panel's own size
        panel.contentViewController = host
        panel.setFrame(CGRect(origin: origin, size: size), display: false)
        panel.orderFrontRegardless()
        palette = panel
    }
}

private final class PalettePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

extension WorldLayout {
    static func below(_ p: CGPoint, in surfaces: [WorldSurface]) -> WorldSurface? {
        surfaces.filter { s in
            p.x >= min(s.from.x, s.to.x) && p.x <= max(s.from.x, s.to.x) && s.y(at: p.x) <= p.y + 14
        }.max { $0.y(at: p.x) < $1.y(at: p.x) }
    }
}

// MARK: - The editing layer over one display

/// Transparent, above app windows but below the Dock (so the Dock stays usable): shows where things can stand,
/// the item being placed and the selection, and handles the mouse and keys.
final class EditorOverlay: NSPanel {
    let target: NSScreen
    private let canvas: EditorCanvas

    init(screen: NSScreen) {
        target = screen
        canvas = EditorCanvas(frame: CGRect(origin: .zero, size: screen.frame.size), screen: screen)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isReleasedWhenClosed = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        contentView = canvas
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    func refresh() { canvas.needsDisplay = true }
}

private final class EditorCanvas: NSView {
    private let screen: NSScreen
    private var pointer: CGPoint?
    private var dragging: UUID?
    private var draggingEnd: (id: UUID, second: Bool)?
    private var aiming: UUID?
    private var grabOffset: CGVector = .zero
    private var refreshTimer: Timer?

    init(frame: CGRect, screen: NSScreen) {
        self.screen = screen
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        // Windows move under the editor (the user may un-minimise one from the Dock): keep the outlines current.
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func removeFromSuperview() { refreshTimer?.invalidate(); super.removeFromSuperview() }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var editor: WorldEditor { WorldEditor.shared }
    private var layout: WorldLayout? { editor.layout(for: screen.localizedName) }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        // An invisible film over the whole desktop: macOS sends clicks on fully transparent pixels straight through
        // to whatever is below (the desktop, which then hides all windows). This keeps every click, drag and
        // scroll in Theme Studio.
        ctx.setFillColor(CGColor(gray: 0, alpha: 0.012))
        ctx.fill(bounds)
        guard let layout else { return }
        // While something is dragged out of the palette, the pointer is wherever that drag is.
        let pointer: CGPoint? = editor.paletteDrag.map { CGPoint(x: $0.x - screen.frame.minX, y: $0.y - screen.frame.minY) }
            .flatMap { bounds.contains($0) ? $0 : nil } ?? (editor.paletteDrag == nil ? self.pointer : nil)
        let accent = NSColor.controlAccentColor
        let draggedKind = dragging.flatMap { id in editor.objects.first { $0.id == id }?.kind }
        let lamp = WorldArt.isHanging(editor.held?.kind ?? "") || WorldArt.isHanging(draggedKind ?? "")
        let stringing = Lights.isString(editor.held?.kind ?? "")
        if lamp, let p = pointer { // the folder it would hang from (highlighted), and where it's tied
            if let f = WorldEditor.folder(near: p, in: layout) {
                let r = f.picture.insetBy(dx: -5, dy: -5)
                ctx.addPath(CGPath(roundedRect: r, cornerWidth: 10, cornerHeight: 10, transform: nil))
                ctx.setStrokeColor(accent.withAlphaComponent(0.9).cgColor); ctx.setLineWidth(2.5)
                ctx.setShadow(offset: .zero, blur: 8, color: accent.withAlphaComponent(0.8).cgColor)
                ctx.strokePath()
                ctx.setShadow(offset: .zero, blur: 0, color: nil)
            }
            if let spot = editor.hangSpot(at: p, in: layout, screen: screen) {
                knot(ctx, at: spot.hook, accent)
                label(spot.label, at: CGPoint(x: spot.hook.x + 12, y: spot.hook.y - 30))
            }
        }
        // Christmas Cannons: where each one fires (dashed), and the selected one's aiming dot
        let cannons = layout.placed.filter { $0.object.kind == Cannon.kind }
        if !cannons.isEmpty {
            let geometries = cannons.map { (id: $0.object.id, g: Cannon.geometry($0)) }
            let mouths = geometries.map { (point: $0.g.mouth, radius: $0.g.catchRadius) }
            for (id, g) in geometries {
                let flight = Cannon.flight(from: g.mouth, velocity: g.velocity, bounds: bounds.size, mouths: mouths) { a, b in
                    layout.surfaces.contains { s in
                        b.x >= min(s.from.x, s.to.x) && b.x <= max(s.from.x, s.to.x) && a.y >= s.y(at: b.x) && b.y <= s.y(at: b.x)
                    }
                }
                Cannon.drawFlight(ctx, flight.points, into: flight.into.map { mouths[$0].point }, alpha: id == editor.selection ? 1 : 0.6)
                if id == editor.selection {
                    let handle = WorldEditor.aimHandle(g)
                    ctx.setStrokeColor(accent.withAlphaComponent(0.8).cgColor); ctx.setLineWidth(2)
                    ctx.move(to: g.pivot); ctx.addLine(to: handle); ctx.strokePath()
                    knot(ctx, at: handle, accent)
                    if aiming == id { label("Speed \(Int(g.power))", at: CGPoint(x: handle.x + 12, y: handle.y + 8)) }
                }
            }
        }
        // the selection
        if let id = editor.selection, let string = layout.lights.first(where: { $0.object.id == id }) {
            ctx.addPath(Lights.path(string.a, string.b, cord: string.object.cord.map { CGFloat($0) })); ctx.setStrokeColor(accent.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(9); ctx.setLineCap(.round); ctx.strokePath()
            for end in [string.a, string.b] { knot(ctx, at: end, accent) }
            let mid = Lights.point(string.a, string.b, 0.5).p
            label("Drag an end to move it · triple-click or Delete to remove", at: CGPoint(x: mid.x - 150, y: mid.y - 34))
        } else if let id = editor.selection, let p = layout.placed.first(where: { $0.object.id == id }) {
            let r = p.frame.insetBy(dx: -6, dy: -6)
            let path = CGPath(roundedRect: r, cornerWidth: 8, cornerHeight: 8, transform: nil)
            ctx.addPath(path); ctx.setStrokeColor(accent.cgColor); ctx.setLineWidth(2); ctx.setLineDash(phase: 0, lengths: [6, 4]); ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
            label(p.object.kind == Cannon.kind ? "Drag to move · drag the white dot to aim (farther fires harder) · scroll to resize · triple-click to remove"
                                               : "Drag to move · scroll to resize · triple-click or Delete to remove",
                  at: CGPoint(x: r.minX, y: p.object.kind == Cannon.kind ? r.minY - 26 : r.maxY + 6))
        }
        // Christmas lights: where the pointer would tie an end, and the string as it will hang
        if stringing, let p = pointer {
            let snap = WorldEditor.snapEnd(p, in: layout, screen: screen)
            if let start = editor.lightsStart, start.screen == screen.localizedName {
                Lights.draw(ctx, from: start.point, to: snap.point, alpha: 0.9, kind: editor.held?.kind ?? Lights.kind)
                knot(ctx, at: start.point, accent)
            }
            knot(ctx, at: snap.point, accent)
            label(snap.label ?? (editor.lightsStart == nil ? "Click where the lights start" : "Click where they end"),
                  at: CGPoint(x: snap.point.x + 12, y: snap.point.y + 10))
        }
        // the item being placed, at the spot it would land
        if let item = editor.held, !stringing, let p = pointer, let art = WorldArt.art(item.kind) {
            let size = CGSize(width: item.height * art.aspect, height: item.height)
            var base = p
            if lamp, let hook = editor.hangSpot(at: p, in: layout, screen: screen)?.hook {
                base = CGPoint(x: hook.x, y: hook.y - WorldArt.lampString)
                ctx.setStrokeColor(CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 0.7)); ctx.setLineWidth(1.1)
                ctx.move(to: hook); ctx.addLine(to: base); ctx.strokePath()
            }
            if !WorldArt.isIsland(item.kind), !lamp,
               let a = editor.anchor(for: item.kind, at: p, in: layout, screen: screen), a.kind != .free,
               let s = layout.surface(for: a) { base = s.point(for: a) } // snaps onto the surface it's near
            let r = CGRect(x: base.x - size.width * art.base.x, y: base.y - size.height * art.base.y, width: size.width, height: size.height)
            ctx.setAlpha(0.7); ctx.draw(art.image, in: r); ctx.setAlpha(1)
        }
    }

    /// A tie point of a string of lights.
    private func knot(_ ctx: CGContext, at p: CGPoint, _ accent: NSColor) {
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.fillEllipse(in: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
        ctx.setStrokeColor(accent.cgColor); ctx.setLineWidth(2.5)
        ctx.strokeEllipse(in: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10))
    }

    private func label(_ text: String, at p: CGPoint) {
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: NSColor.white]
        let s = NSAttributedString(string: text, attributes: attributes)
        let r = CGRect(origin: p, size: s.size()).insetBy(dx: -6, dy: -3)
        NSColor.black.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill()
        s.draw(at: p)
    }

    // MARK: Mouse and keys

    override func mouseMoved(with event: NSEvent) {
        pointer = convert(event.locationInWindow, from: nil)
        if editor.held != nil { needsDisplay = true }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        let p = convert(event.locationInWindow, from: nil)
        if Lights.isString(editor.held?.kind ?? "") {
            editor.tieLights(at: p, on: screen, keepGoing: event.modifierFlags.contains(.shift))
            return
        }
        if let item = editor.held {
            editor.place(item, at: p, on: screen)
            if !event.modifierFlags.contains(.shift) { editor.held = nil } // ⇧ keeps placing more of the same
            return
        }
        // The selected cannon's aiming dot.
        if let id = editor.selection, let placed = layout?.placed.first(where: { $0.object.id == id && $0.object.kind == Cannon.kind }) {
            let handle = WorldEditor.aimHandle(Cannon.geometry(placed))
            if hypot(handle.x - p.x, handle.y - p.y) < 12 { aiming = id; needsDisplay = true; return }
        }
        // Strings of lights: grab an end of the selected one, or pick one by its wire.
        if let id = editor.selection, let string = layout?.lights.first(where: { $0.object.id == id }) {
            if hypot(string.a.x - p.x, string.a.y - p.y) < 10 { draggingEnd = (id, false); return }
            if hypot(string.b.x - p.x, string.b.y - p.y) < 10 { draggingEnd = (id, true); return }
        }
        if let string = layout?.lights.last(where: { s in
            (0...40).contains { i in let q = Lights.point(s.a, s.b, CGFloat(i) / 40).p; return hypot(q.x - p.x, q.y - p.y) < 8 }
        }) {
            if event.clickCount >= 3 { editor.remove(string.object.id); needsDisplay = true; return } // triple click: gone
            editor.selection = string.object.id
            needsDisplay = true
            return
        }
        if let hit = layout?.placed.last(where: { $0.frame.insetBy(dx: -4, dy: -4).contains(p) }) {
            if event.clickCount >= 3 { // triple click: gone
                editor.remove(hit.object.id)
                dragging = nil
                needsDisplay = true
                return
            }
            editor.selection = hit.object.id
            dragging = hit.object.id
            grabOffset = CGVector(dx: hit.base.x - p.x, dy: hit.base.y - p.y)
        } else {
            editor.selection = nil
        }
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        pointer = p
        if let id = aiming {
            editor.aimCannon(id, at: p, on: screen)
            needsDisplay = true
            return
        }
        if let end = draggingEnd {
            editor.moveEnd(end.id, second: end.second, to: p, on: screen)
            needsDisplay = true
            return
        }
        guard let id = dragging else { return }
        editor.move(id, to: CGPoint(x: p.x + grabOffset.dx, y: p.y + grabOffset.dy + 10), on: screen)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) { dragging = nil; draggingEnd = nil; aiming = nil; needsDisplay = true }

    override func scrollWheel(with event: NSEvent) {
        guard let id = editor.selection else { return }
        let delta = event.hasPreciseScrollingDeltas ? event.scrollingDeltaY * 0.004 : event.scrollingDeltaY * 0.04
        editor.resize(id, by: 1 + delta)
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        let key = event.charactersIgnoringModifiers?.lowercased()
        if key == "s", !event.modifierFlags.intersection([.command, .control]).isEmpty { editor.save(); return }
        switch event.keyCode {
        case 53: // Esc
            if editor.lightsStart != nil { editor.lightsStart = nil }
            else if editor.held != nil { editor.held = nil } else { editor.selection = nil }
        case 51, 117: // Delete, Forward Delete
            if let id = editor.selection { editor.remove(id) }
        default:
            super.keyDown(with: event)
        }
        needsDisplay = true
    }
}

// MARK: - Palette

private struct PaletteView: View {
    @Bindable private var editor = WorldEditor.shared
    @State private var category: WorldCategory = {
        #if DEBUG // dev aid: `--palette People` opens the palette on that category
        if let i = CommandLine.arguments.firstIndex(of: "--palette"), i + 1 < CommandLine.arguments.count,
           let c = WorldCategory(rawValue: CommandLine.arguments[i + 1]) { return c }
        #endif
        return .buildings
    }()
    @State private var showSettings = false
    @State private var showLayers = false
    @State private var naming = false
    @State private var nameTaken = false
    @State private var confirmStartOver = false
    @State private var presetName = ""
    private var presets: PresetStore { PresetStore.shared }
    private var openPreset: Preset? { presets.preset(editor.preset).flatMap { $0.theme == editor.theme?.rawValue ? $0 : nil } }

    private var hint: String {
        if category == .folders {
            return "Click a style: every folder on your Desktop wears it while this theme plays · click it again for normal folders"
        }
        guard let held = editor.held else { return "Drag things onto the desktop — or click one, then click where it goes." }
        if Lights.isFuse(held.kind) {
            return editor.lightsStart == nil ? "Click a firework to tie the fuse to"
                                             : "Now click the next firework · ⇧-click to keep going · Esc to stop"
        }
        if Lights.isString(held.kind) {
            return editor.lightsStart == nil ? "Click where the string starts: a widget, folder, window or the screen's edge."
                                             : "Now click where they end · ⇧-click to string more · Esc to stop"
        }
        return "Click to place it · ⇧-click to place more · Esc to stop"
    }

    /// The palette's categories for this theme (only those it has things in) and the things in the chosen one.
    private var themeItems: [WorldItem] {
        WorldItem.items(for: editor.theme).filter { $0.kind != WorldArt.santa || WeatherSettings.shared.santaUnlocked }
    }
    private var shownCategories: [WorldCategory] {
        WorldCategory.allCases.filter { c in themeItems.contains { $0.category == c } }
    }
    private var shownItems: [WorldItem] { themeItems.filter { $0.category == category } }
    private func chosen(_ item: WorldItem) -> Bool {
        item.category == .folders ? editor.draft.folderTheme == item.kind : editor.held?.kind == item.kind
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                HStack(spacing: 10) { // the grip: grab here (or any empty part of the palette) to move it
                    Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
                    Image(systemName: editor.theme?.symbol ?? "snowflake").foregroundStyle(.tint)
                    Text("\(editor.theme?.title ?? "") — \(openPreset?.name ?? "Theme Studio")").font(.headline)
                        .lineLimit(1).truncationMode(.tail) // a very long preset name is cut, never the buttons
                        .frame(maxWidth: 300, alignment: .leading).fixedSize(horizontal: openPreset == nil, vertical: false)
                }
                .overlay(PaletteMover()) // on top, so these always move the palette
                .help("Drag to move the palette anywhere")
                Spacer(minLength: 8)
                Button { confirmStartOver = true } label: { Label("Start Over", systemImage: "trash") }
                    .fixedSize()
                    .help("Delete everything in this scene and start again with an empty desktop (your presets stay)")
                    .alert("Start over with an empty scene?", isPresented: $confirmStartOver) {
                        Button("Delete Scene", role: .destructive) { editor.startOver() }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text(editor.preset != nil
                             ? "Everything placed here is removed for good. Your preset “\(openPreset?.name ?? "")” stays as it is in Presets."
                             : "Everything placed here is removed for good and can't be brought back. Scenes saved as presets stay in Presets.")
                    }
                Button { showLayers.toggle() } label: { Label("Layers", systemImage: "square.3.layers.3d") }
                    .fixedSize()
                    .help("What's in front of what: your things, the open windows and the background — drag to reorder")
                    .popover(isPresented: $showLayers) { LayersPanel() }
                Button { showSettings.toggle() } label: { Image(systemName: "slider.horizontal.3") }
                    .popover(isPresented: $showSettings) { SettingsPopover().padding(14).frame(width: 300) }
                Menu { // open another saved scene here (what's on now is saved first)
                    if presets.presets.isEmpty { Text("No presets yet — save one with New Preset…") }
                    ForEach(presets.presets) { p in
                        Button {
                            editor.openPreset(p)
                        } label: {
                            Label("\(p.name) — \(Theme(rawValue: p.theme)?.title ?? p.theme)", systemImage: p.id == editor.preset ? "checkmark" : (Theme(rawValue: p.theme)?.symbol ?? "square"))
                        }
                    }
                } label: { Label("Presets", systemImage: "square.stack") }
                    .menuStyle(.borderlessButton).fixedSize()
                    .help("Open one of your saved scenes (this one is saved first)")
                Button { presetName = ""; naming = true } label: { Label("New Preset…", systemImage: "square.and.arrow.down.on.square") }
                    .fixedSize()
                    .help("Save this scene as a new preset: it will be in the Dashboard and in the Presets menu")
                    .alert("New Preset", isPresented: $naming) {
                        TextField("Name", text: $presetName)
                        Button("Save") {
                            let name = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
                            if presets.isTaken(name) { nameTaken = true } else if !name.isEmpty { editor.saveAsPreset(named: name) }
                        }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("Give this scene a name. You'll find it in the Dashboard under Presets.")
                    }
                    .background(EmptyView().alert("That name is taken", isPresented: $nameTaken) {
                        Button("Choose Another") { DispatchQueue.main.async { naming = true } }
                        Button("Cancel", role: .cancel) {}
                    } message: {
                        Text("You already have a preset called “\(presetName.trimmingCharacters(in: .whitespacesAndNewlines))”. Each preset needs its own name.")
                    })
                #if DEBUG // easter-egg triggers: developer version only (scripts/build-app.sh --dev); customers find them on their own
                EasterEggButton(theme: editor.theme).fixedSize()
                #endif
                Button("Dashboard") { editor.finish(save: true, toDashboard: true) }.fixedSize()
                Button("Cancel") { editor.finish(save: false) }.fixedSize()
                Button("Save") { editor.finish(save: true) }
                    .keyboardShortcut("s", modifiers: .command)
                    .buttonStyle(.borderedProminent)
            }
            Text(hint)
                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: 8) {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(shownCategories) { c in
                            Button { category = c } label: {
                                HStack(spacing: 6) { // a fixed icon column, so every name starts in the same place
                                    Image(systemName: c.symbol).frame(width: 18)
                                    Text(c.rawValue).lineLimit(1)
                                }
                                .frame(width: 118, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 3).padding(.horizontal, 6)
                            .background(category == c ? Color.accentColor.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 6))
                        }
                    }
                }
                .frame(width: 142)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(shownItems) { item in
                            VStack(spacing: 3) {
                                if let art = WorldArt.art(item.kind) {
                                    Image(decorative: art.image, scale: 1).resizable().aspectRatio(contentMode: .fit).frame(height: 54)
                                }
                                Text(item.title).font(.caption2)
                            }
                            .frame(width: 84, height: 82)
                            .background(chosen(item) ? Color.accentColor.opacity(0.3) : Color.primary.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(RoundedRectangle(cornerRadius: 10))
                            .onTapGesture {
                                if item.category == .folders { editor.pickFolderTheme(item.kind); return } // not placed: worn by the folders
                                editor.held = editor.held?.kind == item.kind ? nil : item
                            }
                            .gesture(DragGesture(minimumDistance: 4) // drag it out onto the desktop
                                .onChanged { _ in editor.dragFromPalette(item) }
                                .onEnded { _ in editor.dropFromPalette() },
                                     including: item.category == .folders ? .none : .all)
                        }
                    }
                }
                if let id = editor.selection {
                    Button(role: .destructive) { editor.remove(id) } label: { Label("Remove", systemImage: "trash") }
                }
            }
        }
        .controlSize(.small)
        .padding(12)
        .frame(width: WorldEditor.paletteSize.width, height: WorldEditor.paletteSize.height)
        .background(PaletteMover()) // its empty parts (title, hint, background) move it; buttons and things stay clickable
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.15)))
    }
}

/// Theme Studio's Layers: a strip of cards, front at the top, like a design app's layers. Things and windows are
/// dragged up and down; the Dock (always in front) and the background (always at the back) stay put. A window
/// opened since shows up at the top, in front of everything.
private struct LayersPanel: View {
    private var editor: WorldEditor { WorldEditor.shared }
    @State private var rows: [WorldEditor.LayerRow] = []
    @State private var picked: String?
    @State private var wallpaper: NSImage?
    var sample: [WorldEditor.LayerRow] = [] // dev snapshots: shown when the studio isn't open
    private let tick = Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Layers").font(.headline)
            Text("The top one is in front · drag to reorder").font(.caption).foregroundStyle(.secondary)
            List(selection: $picked) {
                ForEach(rows) { row in
                    LayerCard(row: row, selected: picked == row.id, wallpaper: wallpaper)
                        .tag(row.id)
                        .moveDisabled(row.locked)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
                }
                .onMove(perform: move)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
        }
        .padding(12)
        .frame(width: 300, height: 480)
        .onAppear {
            refresh()
            wallpaper = NSWorkspace.shared.desktopImageURL(for: editor.paletteScreen).flatMap { Self.thumbnail($0) }
        }
        .onReceive(tick) { _ in refresh() } // windows opened, closed or raised; things added or removed
        .onChange(of: picked) { _, id in
            if let id, case .object(let object)? = rows.first(where: { $0.id == id })?.kind, editor.selection != object { editor.selection = object }
        }
    }

    private func refresh() {
        let fresh = editor.isEditing ? editor.layerRows() : sample
        if fresh != rows { rows = fresh }
        let selected = editor.selection.map { "o\($0.uuidString)" }
        if let selected, picked != selected, rows.contains(where: { $0.id == selected }) { picked = selected }
    }

    private func move(from source: IndexSet, to destination: Int) {
        var moved = rows
        moved.move(fromOffsets: source, toOffset: destination)
        // The Dock and its things stay on top, the background at the bottom, whatever was dropped where.
        let top = moved.filter { $0.locked && $0.kind != .background }, bottom = moved.filter { $0.kind == .background }
        moved = top + moved.filter { !$0.locked } + bottom
        rows = moved
        editor.applyLayers(moved)
        Sound.play(.pop, volume: 0.4)
    }

    /// A small copy of the wallpaper (the full picture is 4K).
    private static func thumbnail(_ url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                         kCGImageSourceThumbnailMaxPixelSize: 240] as CFDictionary)
        else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

/// One card of the Layers strip: a grip of six dots, then the thing's picture (a window: its app; the background:
/// the wallpaper).
private struct LayerCard: View {
    let row: WorldEditor.LayerRow
    let selected: Bool
    let wallpaper: NSImage?

    var body: some View {
        HStack(spacing: 10) {
            if row.locked {
                Image(systemName: "lock.fill").font(.caption).foregroundStyle(.tertiary).frame(width: 14)
            } else {
                Grid(horizontalSpacing: 4, verticalSpacing: 4) { // six dots, like a design app's grip
                    ForEach(0..<3, id: \.self) { _ in
                        GridRow { Circle().frame(width: 4, height: 4); Circle().frame(width: 4, height: 4) }
                    }
                }
                .foregroundStyle(.secondary).frame(width: 14)
            }
            picture.frame(width: 64, height: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(row.title).font(.callout.weight(.medium)).lineLimit(1)
                if !row.detail.isEmpty { Text(row.detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if case .window = row.kind {
                Image(systemName: "macwindow").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 50)
        .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(row.locked ? 0.05 : 0.1)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? Color.accentColor : .clear, lineWidth: 2))
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }

    @ViewBuilder private var picture: some View {
        switch row.kind {
        case .object:
            if let art = WorldArt.art(row.sprite) {
                Image(decorative: art.image, scale: 1).resizable().aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: Lights.isString(row.sprite) ? "light.ribbon" : "sparkles").font(.title3).foregroundStyle(.yellow)
            }
        case .window:
            if let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == row.title }), let icon = app.icon {
                Image(nsImage: icon).resizable().aspectRatio(contentMode: .fit).frame(width: 30, height: 30)
            } else {
                Image(systemName: "macwindow").font(.title3)
            }
        case .dock:
            Image(systemName: "dock.rectangle").font(.title3).foregroundStyle(.secondary)
        case .background:
            if let wallpaper {
                Image(nsImage: wallpaper).resizable().aspectRatio(contentMode: .fill).frame(width: 64, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
            } else {
                Image(systemName: "photo").font(.title3).foregroundStyle(.secondary)
            }
        }
    }
}

/// Grabbing the palette anywhere that isn't a control drags the whole panel (it's borderless, so it has no title bar).
private struct PaletteMover: NSViewRepresentable {
    final class Handle: NSView {
        override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
        override var mouseDownCanMoveWindow: Bool { true }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ nsView: Handle, context: Context) {}
}

/// The theme's settings, live while editing.
private struct SettingsPopover: View {
    @Bindable private var editor = WorldEditor.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if editor.theme == .halloween {
                Text("Spooky").font(.headline)
                Toggle("Bats (they scatter from the pointer)", isOn: $editor.draft.bats)
                Toggle("The witch and ghosts drop by", isOn: $editor.draft.spooks)
                Toggle("Cobwebs in window & widget corners", isOn: $editor.draft.cobwebs)
                Text("Click a ghost to make it vanish, a web to tear it down, a pumpkin to snuff or light its candle.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .valentine {
                Text("Love").font(.headline)
                Toggle("Cupid flies by and shoots his arrows", isOn: $editor.draft.cupid)
                Text("Whoever he hits falls in love and goes looking for someone; when they meet, they walk on hand in hand.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .easter {
                Text("Spring").font(.headline)
                Toggle("Grass & flowers grow on windows, widgets & Dock", isOn: $editor.draft.grass)
                Toggle("The Easter Bunny hides eggs to find", isOn: $editor.draft.eggHunt)
                Text("Now and then the bunny hops past and hides eggs for you to find.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .rain {
                Text("Weather").font(.headline)
                HStack { Text("Intensity").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.intensity, in: 0...1) }
                HStack { Text("Wind").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.wind, in: -1...1) }
                Toggle("Windows, widgets & Dock get wet", isOn: $editor.draft.accumulation)
                Toggle("Thunderstorms", isOn: $editor.draft.storms)
                Toggle("Widgets rust in the rain", isOn: $editor.draft.rust)
                Text("Now and then Zeus and Poseidon drop by.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .summer {
                Text("Summer").font(.headline)
                Toggle("Seagulls glide over now and then", isOn: $editor.draft.gulls)
                Text("Click the beach ball to kick it, the crab to make it scuttle.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .stPatrick {
                Text("Shamrocks").font(.headline)
                HStack { Text("Amount").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.intensity, in: 0...1) }
                HStack { Text("Wind").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.wind, in: -1...1) }
                Toggle("Rainbows and the leprechaun", isOn: $editor.draft.leprechaun)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .thanksgiving {
                Text("Falling Leaves").font(.headline)
                HStack { Text("Amount").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.intensity, in: 0...1) }
                HStack { Text("Wind").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.wind, in: -1...1) }
                Text("Click a leaf pile to kick the leaves up.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            if editor.theme?.weather == .snow { // only Christmas has weather that falls and piles up
                Text("Weather").font(.headline)
                Picker("Snow falls", selection: $editor.draft.snowInFront) {
                    Text(OverlayLayer.front.title).tag(true)
                    Text(OverlayLayer.behind.title).tag(false)
                }
                HStack { Text("Intensity").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.intensity, in: 0...1) }
                HStack { Text("Wind").frame(width: 70, alignment: .leading); Slider(value: $editor.draft.wind, in: -1...1) }
                Toggle("Snow piles up on windows, widgets & Dock", isOn: $editor.draft.accumulation)
                Toggle("Drifts slowly melt", isOn: $editor.draft.melting)
            }
            if editor.theme == .christmas {
                Toggle("Christmas frame around the screen", isOn: $editor.draft.christmasFrame)
                Toggle("Files & folders sometimes freeze", isOn: $editor.draft.frost)
                #if DEBUG
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme == .newYear {
                Text("Midnight").font(.headline)
                DisclosureGroup {
                    TimeZonePicker(selection: Bindable(WeatherSettings.shared).newYearZone, done: {})
                        .frame(height: 300)
                } label: {
                    Text("Time zone: \(TimeZonePicker.city(WeatherSettings.shared.newYearZone))")
                }
                #if DEBUG // developer version only
                Text("See New Year happen now: the countdown jumps to its last 5 seconds, every firework you've put out goes off and the gifts drop. Open all the gifts and everything is back to normal.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                EasterEggButton(theme: editor.theme, prominent: true)
                #endif
            }
            if editor.theme?.hasWorld == true {
                Text("Screen").font(.headline)
                Toggle("Dress the menu bar & Dock when a window fills the screen", isOn: Bindable(WeatherSettings.shared).screenBars)
            }
            Divider()
            Text("Sound").font(.headline)
            SoundControls()
        }
        .toggleStyle(.switch)
    }
}

#if DEBUG
/// Developer version only: the theme's easter egg, right now — one per theme (Thanksgiving has none). Customers
/// never see these: they come across the surprises on their own.
private struct EasterEggButton: View {
    let theme: Theme?
    var prominent = false

    var body: some View {
        if let egg {
            let button = Button(action: egg.action) { Label(egg.title, systemImage: egg.symbol) }
                .help(egg.help)
                .disabled(egg.disabled)
            if prominent { button.buttonStyle(.borderedProminent) } else { button }
        }
    }

    private typealias Egg = (title: String, symbol: String, help: String, disabled: Bool, action: () -> Void)

    private var egg: Egg? {
        let editor = WorldEditor.shared
        switch theme {
        case .christmas?:
            let caught = WeatherSettings.shared.santaUnlocked
            return ("Santa", "gift.fill",
                    caught ? "Santa is already caught. Reset him in Dashboard → Settings → Reset Santa easter egg (debug)."
                           : "Santa flies in now and lands on a roof (put out at least one house). Click him on the roof to catch him.",
                    caught, editor.onSanta)
        case .newYear?:
            return ("Test Midnight", "sparkles",
                    "The countdown jumps to 5 seconds and midnight happens now: fireworks and gifts. Open all the gifts to end the test.",
                    false, editor.onTestMidnight)
        case .rain?:
            return ("Storm", "cloud.bolt.rain.fill", "Zeus comes down on his cloud and throws his thunderbolts, then Poseidon rises on a wave.",
                    false, editor.onSummonStorm)
        case .easter?:
            return ("Egg Hunt", "hare.fill", "The Easter Bunny hops past now and hides eggs for you to find.", false, editor.onEggHunt)
        case .valentine?:
            return ("Cupid", "heart.fill", "Cupid flies past now and shoots his arrows: whoever he hits falls in love.", false, editor.onCupid)
        case .halloween?:
            return ("Spooky", "moon.stars.fill", "The witch flies across the moon now, and a ghost drifts through.", false, editor.onSpooks)
        case .stPatrick?:
            return ("Rainbow", "rainbow", "A rainbow across the sky now, and the leprechaun jigging along the Dock.", false, editor.onRainbow)
        case .summer?:
            return ("Seagulls", "bird.fill", "A flock of seagulls glides over now.", false, editor.onGulls)
        default:
            return nil
        }
    }
}
#endif
