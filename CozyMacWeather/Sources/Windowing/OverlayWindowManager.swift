import AppKit
import MetalKit
import simd
import SwiftUI

/// Borderless, transparent, click-through window covering one whole display on every Space.
/// A non-activating panel, so grabbing a toy never steals focus from the app the user is working in.
class ClickThroughWindow: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        hidesOnDeactivate = false
        canHide = false // ⌘H / Dock › Hide must not take the weather and characters away
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Borderless windows must be allowed to cover the menu bar area too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Characters (shovellers, Santa, his sleigh) and snow splats on the screen glass, above app windows — like the
/// Dock — so the Christmas cast stays visible even when maximised windows hide the desktop.
final class CharacterWindow: ClickThroughWindow {
    private let actors = CALayer(), glassLayer = CALayer()
    /// Where a loaded cannon will shoot (dashed), over everything placed.
    private let flightLayer = CAShapeLayer(), flightEdge = CAShapeLayer()
    private var shownFlights: [CGPoint] = []
    private let world: WorldRenderer
    private let displayName: String
    /// Where everything in the world is right now (houses for Santa, surfaces for the editor).
    private(set) var worldLayout: WorldLayout?
    private var layers: [Int: CALayer] = [:]
    private var puppetLayers: [Int: PuppetLayer] = [:]
    var onMouse: ((NSEvent, SIMD2<Float>) -> Void)?

    override init(screen: NSScreen) {
        world = WorldRenderer(screen: screen, size: screen.frame.size)
        displayName = screen.localizedName
        super.init(screen: screen)
        level = .floating
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer?.addSublayer(world.root)
        for layer in [actors, glassLayer] {
            layer.frame = view.bounds
            view.layer?.addSublayer(layer)
        }
        for (layer, color, width) in [(flightEdge, CGColor(gray: 0.08, alpha: 0.5), CGFloat(4.5)), (flightLayer, CGColor(gray: 1, alpha: 0.95), 2.2)] {
            layer.frame = view.bounds
            layer.fillColor = nil
            layer.strokeColor = color
            layer.lineWidth = width
            layer.lineCap = .round
            layer.lineDashPattern = [7, 7]
            view.layer?.insertSublayer(layer, below: actors)
        }
        contentView = view
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            onMouse?(event, SIMD2(Float(event.locationInWindow.x), Float(event.locationInWindow.y)))
        default:
            super.sendEvent(event)
        }
    }

    /// A window fills this display: hide the world (and the walking characters and glass) so only the Dock group
    /// and the frame remain. Objects standing on the Dock stay because they live in the Dock group.
    func setScreenFilled(_ on: Bool) {
        let back = !on && actors.isHidden // the window just went
        world.screenFilled = on
        actors.isHidden = on
        glassLayer.isHidden = on
        if back { [actors, glassLayer].forEach(WorldRenderer.fadeIn) } // people and glass come back gently too
    }

    /// Houses of the world on this display, with Blender's chimney / ridge / door points in display coordinates.
    func houseSpots() -> [CharacterEngine.HouseSpot] {
        (worldLayout?.placed ?? []).compactMap { p in
            guard WorldArt.isHouse(p.object.kind), let chimney = p.art.anchors["chimney"], let l = p.art.anchors["ridge_left"],
                  let r = p.art.anchors["ridge_right"], let door = p.art.anchors["door_bottom"] else { return nil }
            let f = p.frame
            func at(_ a: CGPoint) -> SIMD2<Float> { SIMD2(Float(f.minX + a.x * f.width), Float(f.minY + a.y * f.height)) }
            return CharacterEngine.HouseSpot(id: p.object.id, chimney: at(chimney), ridgeLeft: at(l), ridgeRight: at(r),
                                             door: at(door), height: Float(f.height), surface: surfaceID(of: p))
        }
    }

    /// Things placed in Theme Studio that do something when clicked on the desktop (champagne, balloons, fireworks).
    func propSpots() -> [CharacterEngine.PropSpot] {
        (worldLayout?.placed ?? []).compactMap { p in
            WorldArt.reacts(p.object.kind) ? CharacterEngine.PropSpot(id: p.object.id, kind: p.object.kind, frame: p.frame) : nil
        } + (extraProps?() ?? [])
    }

    /// A little note popping up above something (a love letter opened), gone after a few seconds.
    func note(_ text: String, above p: CGPoint) {
        let label = CATextLayer()
        label.string = text
        label.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        label.fontSize = 13
        label.foregroundColor = CGColor(srgbRed: 0.55, green: 0.1, blue: 0.2, alpha: 1)
        label.alignmentMode = .center
        label.contentsScale = backingScaleFactor
        label.isWrapped = true
        let w = min(CGFloat(text.count) * 7.4 + 24, 230)
        let lines = ceil(CGFloat(text.count) * 7.4 / (w - 24))
        let card = CALayer()
        card.bounds = CGRect(x: 0, y: 0, width: w, height: 16 * lines + 16)
        card.position = CGPoint(x: p.x, y: p.y + card.bounds.height / 2)
        card.backgroundColor = CGColor(srgbRed: 1, green: 0.96, blue: 0.93, alpha: 1)
        card.cornerRadius = 10
        card.borderColor = CGColor(srgbRed: 0.9, green: 0.45, blue: 0.55, alpha: 1); card.borderWidth = 2
        card.shadowOpacity = 0.25; card.shadowRadius = 5; card.shadowOffset = CGSize(width: 0, height: -2)
        label.frame = card.bounds.insetBy(dx: 10, dy: 7)
        card.addSublayer(label)
        actors.addSublayer(card)
        let pop = CAKeyframeAnimation(keyPath: "transform.scale"); pop.values = [0.2, 1.1, 1]; pop.duration = 0.35
        card.add(pop, forKey: "pop")
        let fade = CABasicAnimation(keyPath: "opacity"); fade.fromValue = 1; fade.toValue = 0
        fade.beginTime = CACurrentMediaTime() + 4.5; fade.duration = 0.6; fade.fillMode = .forwards; fade.isRemovedOnCompletion = false
        CATransaction.begin()
        CATransaction.setCompletionBlock { card.removeFromSuperlayer() }
        card.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    /// More clickable things that aren't placed in the world (the egg hunt's eggs).
    var extraProps: (() -> [CharacterEngine.PropSpot])?
    /// The layer something standing on `s` is drawn in.
    func layer(for s: WorldSurface) -> CALayer { world.layer(for: s) }
    /// The layer a placed thing is drawn in.
    func host(ofObject id: UUID) -> CALayer? { world.host(ofObject: id) }

    /// A pumpkin's candle put out or lit again.
    @discardableResult func toggleGlow(_ id: UUID) -> Bool { world.toggleGlow(id) }
    /// A placed thing answering a click (see `WorldRenderer.jiggle`).
    func jiggle(_ id: UUID, _ style: WorldRenderer.Jiggle) { world.jiggle(id, style) }
    /// The sky over the desktop (hidden by windows): lightning is drawn in it.
    var skyLayer: CALayer { world.sky }

    /// A placed thing used up for a moment (see `WorldRenderer.vanish`).
    func vanish(_ id: UUID, for seconds: Double) { world.vanish(id, for: seconds) }

    /// A champagne cork flying off in an arc, spinning, and dropping out of sight.
    func flyCork(from p: CGPoint, toward dir: CGFloat) {
        guard let image = SpriteLibrary.image("newyear/cork")?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        let cork = CALayer()
        cork.contents = image
        cork.bounds = CGRect(x: 0, y: 0, width: 9, height: 9)
        cork.position = p
        actors.addSublayer(cork)
        let path = CGMutablePath()
        path.move(to: p)
        let land = CGPoint(x: p.x + dir * 260, y: -40)
        path.addQuadCurve(to: land, control: CGPoint(x: p.x + dir * 120, y: p.y + 260))
        let fly = CAKeyframeAnimation(keyPath: "position")
        fly.path = path
        fly.duration = 1.3
        fly.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let spin = CABasicAnimation(keyPath: "transform.rotation")
        spin.byValue = dir * 14
        spin.duration = 1.3
        CATransaction.begin()
        CATransaction.setCompletionBlock { cork.removeFromSuperlayer() }
        cork.position = land
        cork.add(fly, forKey: "fly"); cork.add(spin, forKey: "spin")
        CATransaction.commit()
    }

    /// Opens the doors people are going through.
    func showDoors(_ doors: [UUID: Float]) { world.setDoors(doors) }

    /// People placed in Theme Studio: the engine keeps one walking character on each one's surface.
    func personSpots() -> [CharacterEngine.PersonSpot] {
        (worldLayout?.placed ?? []).compactMap { p in
            let santa = p.object.kind == WorldArt.santa
            // (Santa is locked again at every launch, but one already put out in a scene stays: only the palette
            // waits until he's caught again.)
            guard let style = santa ? .man : WorldArt.personStyle(p.object.kind) else { return nil }
            // Made bigger or smaller in Theme Studio: the character is drawn that much bigger or smaller.
            let size = Float(p.object.height / (santa ? 60 : 50))
            if p.object.anchor.kind == .free { // put in mid-air
                return CharacterEngine.PersonSpot(id: p.object.id, style: style, santa: santa, surface: nil, x: Float(p.base.x), y: Float(p.base.y), size: size)
            }
            guard let surface = surfaceID(of: p) else { return nil }
            return CharacterEngine.PersonSpot(id: p.object.id, style: style, santa: santa, surface: surface, x: Float(p.base.x), size: size)
        }
    }

    /// Christmas Cannons placed in Theme Studio.
    func cannonSpots() -> [CharacterEngine.CannonSpot] {
        (worldLayout?.placed ?? []).compactMap { p in
            guard p.object.kind == Cannon.kind else { return nil }
            let g = Cannon.geometry(p)
            return CharacterEngine.CannonSpot(id: p.object.id, mouth: SIMD2(Float(g.mouth.x), Float(g.mouth.y)),
                                              velocity: SIMD2(Float(g.velocity.dx), Float(g.velocity.dy)), radius: Float(g.catchRadius))
        }
    }

    /// Reindeer placed in Theme Studio (they can be picked up and thrown into a cannon).
    func animalSpots() -> [CharacterEngine.AnimalSpot] {
        (worldLayout?.placed ?? []).compactMap { p in
            guard Cannon.isAnimal(p.object.kind) else { return nil }
            return CharacterEngine.AnimalSpot(id: p.object.id, frame: p.frame, base: SIMD2(Float(p.base.x), Float(p.base.y)),
                                              height: Float(p.size.height))
        }
    }

    /// The dashed flights of the loaded cannons (only redrawn when they change).
    func showFlights(_ flights: [UUID: [CGPoint]]) {
        let all = flights.keys.sorted { $0.uuidString < $1.uuidString }.flatMap { flights[$0] ?? [] }
        guard all != shownFlights else { return }
        shownFlights = all
        let path = CGMutablePath()
        for points in flights.values where points.count > 1 { path.addLines(between: points) }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        flightLayer.path = path; flightEdge.path = path
        CATransaction.commit()
    }

    /// Snowplows placed in Theme Studio.
    func plowSpots() -> [CharacterEngine.PlowSpot] {
        (worldLayout?.placed ?? []).compactMap { p in
            guard p.object.kind == WorldArt.snowplow, var surface = surfaceID(of: p) else { return nil }
            // Put on the ground under the Dock it would drive about hidden behind it: it clears the Dock instead.
            if surface == .floor, let dock = worldLayout?.surfaces.first(where: { if case .dock = $0.kind { true } else { false } }),
               p.base.x >= min(dock.from.x, dock.to.x), p.base.x <= max(dock.from.x, dock.to.x) { surface = .dock }
            return CharacterEngine.PlowSpot(id: p.object.id, surface: surface, x: Float(p.base.x), height: Float(p.size.height))
        }
    }

    /// The tops of the flying islands, where snow settles and people walk.
    func islandEdges() -> [UUID: (from: CGPoint, to: CGPoint)] {
        var edges: [UUID: (from: CGPoint, to: CGPoint)] = [:]
        for s in worldLayout?.surfaces ?? [] { if case .island(let id) = s.kind { edges[id] = (s.from, s.to) } }
        return edges
    }

    /// The snow surface an object stands on (nil for things floating freely).
    private func surfaceID(of p: WorldLayout.Placed) -> SurfaceID? {
        let a = p.object.anchor
        switch a.kind {
        case .dock: // a hidden Dock: it stands on the ground below
            return worldLayout?.surfaces.contains(where: { if case .dock = $0.kind { true } else { false } }) == true ? .dock : .floor
        case .floor: return .floor
        case .island: return UUID(uuidString: a.key).map { .island($0) }
        case .window, .widget:
            let s = worldLayout?.surface(for: a)
            switch s?.kind {
            case .window(let w), .widget(let w): return .window(w.id)
            default: return nil
            }
        case .free, .icon: return nil
        }
    }

    /// Reuses one layer per character; only changes what moved or changed frame.
    func show(_ figures: [ActorSprite], glass: [ActorSprite], puppets: [PuppetFrame]) {
        // The world: the theme's placed objects (the live draft while Theme Studio is open).
        let editor = WorldEditor.shared
        let objects = editor.isEditing ? editor.objects : ThemeStore.shared.live.world
        // (Also while characters are out: they hide behind windows with whatever they stand on.)
        if !objects.isEmpty || worldLayout?.placed.isEmpty == false || editor.isEditing || !puppets.isEmpty || !figures.isEmpty
            || ThemeStore.shared.live.frost || [.rain, .easter, .halloween].contains(WeatherSettings.shared.effectiveTheme) {
            let layout = world.update(objects, time: CACurrentMediaTime())
            worldLayout = layout
            if editor.isEditing { editor.layouts[displayName] = layout }
        }
        // Nothing to show and nothing on screen: skip the transaction entirely.
        if figures.isEmpty, glass.isEmpty, puppets.isEmpty, layers.isEmpty, puppetLayers.isEmpty { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var live = Set<Int>()
        for frame in puppets { // jointed characters: one layer per body part, re-posed every frame
            live.insert(frame.id)
            let puppet = puppetLayers[frame.id] ?? {
                let layer = PuppetLayer()
                layer.bounds = CGRect(x: -60, y: -25, width: 120, height: 110)
                layer.anchorPoint = CGPoint(x: 0.5, y: 25.0 / 110)
                actors.addSublayer(layer)
                puppetLayers[frame.id] = layer
                return layer
            }()
            puppet.configure(frame.style, scale: backingScaleFactor)
            puppet.dress(PuppetCostume.of(WeatherSettings.shared.effectiveTheme))
            puppet.umbrellaOut = frame.inside == nil
            let size = CGFloat(CharacterEngine.puppetScale * frame.scale)
            let flip = CGFloat(frame.facing < 0 ? -1 : 1) * max(abs(CGFloat(frame.facing)), 0.08) // turning: through the profile
            if let house = frame.inside, let slot = world.windowSlot(of: house) {
                // Waving from the window: upper body inside the lit room, clipped by the window frame.
                if puppet.superlayer !== slot { slot.addSublayer(puppet) }
                // The pane shows shoulders to pompom (puppet units 24…64), the waving mitten beside the head.
                let k = slot.bounds.height / 40
                puppet.setPosition(CGPoint(x: slot.bounds.midX + 3.5 * k, y: -24 * k))
                puppet.setAffine(CGAffineTransform(scaleX: k, y: k))
            } else if let house = frame.doorway, let slot = world.doorSlot(of: house) {
                // Going through the door: the frame hides whatever isn't in the doorway.
                if puppet.superlayer !== slot { slot.addSublayer(puppet) }
                puppet.setPosition(slot.convert(CGPoint(x: CGFloat(frame.origin.x), y: CGFloat(frame.origin.y)), from: actors))
                puppet.setAffine(CGAffineTransform(scaleX: flip * size, y: size))
            } else {
                // Drawn with what it stands on, so it's hidden behind the same windows (in the air: above all).
                let host = world.host(for: frame.surface, x: CGFloat(frame.origin.x)) ?? actors
                if puppet.superlayer !== host { host.addSublayer(puppet) }
                puppet.setPosition(CGPoint(x: CGFloat(frame.origin.x), y: CGFloat(frame.origin.y)))
                puppet.setAffine(CGAffineTransform(scaleX: flip * size, y: size))
            }
            puppet.setOpacity(frame.alpha)
            puppet.apply(PuppetSolver.solve(frame.pose, rig: puppet.rig))
        }
        for (id, layer) in puppetLayers where !live.contains(id) {
            layer.removeFromSuperlayer()
            puppetLayers[id] = nil
        }
        var seen = Set<Int>()
        for (sprites, parent) in [(figures, actors), (glass, glassLayer)] {
            for sprite in sprites {
                guard let image = SpriteLibrary.image(sprite.sprite) else { continue }
                seen.insert(sprite.id)
                let layer = layers[sprite.id] ?? {
                    let layer = CALayer()
                    layer.contentsGravity = .resizeAspect
                    layer.contentsScale = backingScaleFactor
                    parent.addSublayer(layer)
                    layers[sprite.id] = layer
                    return layer
                }()
                let host = sprite.sky ? world.sky : sprite.host.flatMap { world.host(ofObject: $0) } ?? parent // e.g. the sleigh on a hidden roof
                if layer.superlayer !== host { host.addSublayer(layer) }
                let size = sprite.size
                if sprite.sprite.hasPrefix("xmas/snowplow") { // drawn as vectors at exactly its size: sharp, thin outline
                    let name = "\(sprite.sprite)@\(Int(CGFloat(size.y) * backingScaleFactor))"
                    if layer.name != name {
                        layer.name = name
                        layer.contents = PlowArt.image(pixels: Int(CGFloat(size.y) * backingScaleFactor), lit: !sprite.sprite.hasSuffix("_1"),
                                                       outline: 1.3 * backingScaleFactor)
                    }
                } else if layer.name != sprite.sprite {
                    layer.name = sprite.sprite
                    layer.contents = image.cgImage(forProposedRect: nil, context: nil, hints: nil)
                }
                let bounds = CGRect(x: 0, y: 0, width: CGFloat(size.x), height: CGFloat(size.y))
                if layer.bounds != bounds { layer.bounds = bounds }
                layer.setPosition(CGPoint(x: CGFloat(sprite.bottom.x), y: CGFloat(sprite.bottom.y + size.y / 2)))
                var t = CATransform3DMakeRotation(CGFloat(sprite.rotation), 0, 0, 1)
                if sprite.flip { t = CATransform3DScale(t, -1, 1, 1) }
                if !CATransform3DEqualToTransform(layer.transform, t) { layer.transform = t }
                layer.setOpacity(sprite.alpha)
            }
        }
        for (id, layer) in layers where !seen.contains(id) {
            layer.removeFromSuperlayer()
            layers[id] = nil
        }
        CATransaction.commit()
    }
}

/// Receives the weather clock's frames (CAMetalDisplayLink wants an NSObject delegate).
private final class WeatherClockTarget: NSObject, CAMetalDisplayLinkDelegate {
    weak var window: OverlayWindow?
    init(_ window: OverlayWindow) { self.window = window }
    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        MainActor.assumeIsolated { window?.tick(at: update.targetPresentationTimestamp, drawable: update.drawable) }
    }
}

/// The Metal weather layer for one display.
final class OverlayWindow: ClickThroughWindow {
    let displayScreen: NSScreen
    let metalView: MTKView
    let renderer: MetalRenderer
    let characterWindow: CharacterWindow
    private var cloudPopover: NSPopover?

    override init(screen: NSScreen) {
        displayScreen = screen
        let frame = screen.frame
        renderer = MetalRenderer(screen: screen)
        characterWindow = CharacterWindow(screen: screen)
        metalView = MTKView(frame: CGRect(origin: .zero, size: frame.size), device: MetalContext.shared.device)
        super.init(screen: screen)
        // Selective click-through: only take the mouse while it hovers a toy or a rollable drift.
        renderer.onMouseCapture = { [weak self] capture in // over a drift or a toy: it takes the mouse — with a film,
            self?.ignoresMouseEvents = !capture             // so a click on a see-through spot isn't passed to the desktop
            // Snow behind everything sits under the Desktop's folders, whose window takes every click: lifted just
            // over them while the pointer is on a drift or a toy, so they can still be rolled and thrown.
            if let self, WeatherSettings.shared.layer == .behind {
                let behind = OverlayLayer.behind.windowLevel, lifted = NSWindow.Level(rawValue: behind.rawValue + 2)
                if self.level == behind || self.level == lifted { self.level = capture ? lifted : behind }
            }
            if WeatherSettings.shared.isDrawingCloud == false { self?.backgroundColor = capture ? NSColor(white: 0, alpha: 0.012) : .clear }
        }
        renderer.toys.onCloudClicked = { [weak self] id, rect in self?.showCloudControls(id: id, rect: rect) }
        let characters = characterWindow
        renderer.onCharacters = { [weak renderer] in
            characters.show($0, glass: $1, puppets: $2)
            renderer?.characters.houses = characters.houseSpots() // Santa visits houses; people go in and out of them
            renderer?.characters.people = characters.personSpots()
            renderer?.characters.plows = characters.plowSpots()
            renderer?.characters.cannons = characters.cannonSpots()
            renderer?.characters.animals = characters.animalSpots()
            characters.showFlights(renderer?.characters.flights ?? [:])
            renderer?.characters.props = characters.propSpots()
            characters.showDoors(renderer?.characters.doors ?? [:])
            renderer?.particles.bins.syncIslands(characters.islandEdges())
        }
        renderer.characters.onSnowBlast = { [weak self] p in
            guard let self else { return nil }
            let s = WeatherSettings.shared
            return self.snowBlast.fire(at: p, fps: s.isLowPower ? 30 : s.maxPerformance ? self.displayScreen.maximumFramesPerSecond : 60)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.snowBlast.prepare()
            if screen == NSScreen.screens.first { Sound.preload([.land, .snowCrunch, .whoosh, .swoosh, .dizzy, .unlock, .grunt]) }
        }
        renderer.onCharacterCapture = { capture in
            characters.ignoresMouseEvents = !capture
            characters.backgroundColor = capture ? NSColor(white: 0, alpha: 0.012) : .clear
        }
        renderer.particles.fireworks.onMidnight = { [weak renderer, weak characters] in
            MainActor.assumeIsolated {
                guard let renderer else { return }
                Self.fireAll(renderer: renderer, characters: characters, aim: screen == NSScreen.screens.first) // the show is on the main display
                // …and presents drop out of the sky (on the main display), a moment into the finale.
                guard screen == NSScreen.screens.first else { return }
                renderer.particles.fireworks.after(1.0) { // a moment after "Happy new year", the presents spring up
                    MainActor.assumeIsolated {
                        let now = Date()
                        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = Fireworks.timeZone
                        NewYearGifts.shared.drop(test: Fireworks.testMidnight != nil, year: calendar.component(.year, from: now))
                    }
                }
            }
        }
        renderer.characters.onProp = { [weak self, weak renderer, weak characters] spot, p in
            guard let renderer else { return }
            Self.react(spot, at: p, renderer: renderer, characters: characters, storm: self?.storm, hunt: self?.eggHunt, cupid: self?.cupid,
                       spooky: self?.spooky, leprechaun: self?.leprechaun)
        }
        characterWindow.extraProps = { [weak self] in (self?.eggHunt.spots() ?? []) + (self?.spooky.spots() ?? []) + (self?.leprechaun.spots() ?? []) }
        characterWindow.onMouse = { [weak renderer] event, p in
            guard let engine = renderer?.characters else { return }
            switch event.type {
            case .leftMouseDown: _ = engine.mouseDown(at: p, time: event.timestamp, clicks: event.clickCount)
            case .leftMouseDragged: engine.mouseDragged(to: p, time: event.timestamp)
            default: engine.mouseUp(at: p, time: event.timestamp)
            }
        }

        metalView.colorPixelFormat = MetalContext.pixelFormat
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.layer?.isOpaque = false
        metalView.autoResizeDrawable = false
        metalView.drawableSize = MetalRenderer.drawableSize(for: frame.size, backingScale: screen.backingScaleFactor)
        metalView.delegate = renderer
        // Drawn by the display's own clock (see `frame(_:)`), not the view's timer.
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = false

        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        metalView.frame = container.bounds
        for view in [metalView] as [NSView] {
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
        }
        contentView = container
        banner.alignmentMode = .center
        banner.contentsScale = screen.backingScaleFactor
        banner.foregroundColor = CGColor(srgbRed: 1, green: 0.85, blue: 0.4, alpha: 1)
        banner.shadowColor = CGColor(srgbRed: 1, green: 0.6, blue: 0.2, alpha: 1)
        banner.shadowRadius = 18; banner.shadowOpacity = 0.9; banner.shadowOffset = .zero
        banner.isHidden = true
        container.layer?.addSublayer(banner)
        // (the countdown's big numbers and the greeting are the show in the middle now: `NewYearShow`)
        occlusionObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.refreshPause() } }
    }

    private var occlusionObserver: NSObjectProtocol?
    /// Santa's snow blast on this display (its window exists only while it plays).
    private(set) lazy var snowBlast = SnowBlast(screen: displayScreen)
    private let banner = CATextLayer()
    /// Rain's thunderstorms on this display (the main display makes the thunder).
    /// Summer's seagulls (on the main display).
    private(set) lazy var gulls = Gulls(sky: characterWindow.skyLayer, size: displayScreen.frame.size)
    /// St. Patrick's rainbow and leprechaun (on the main display).
    private(set) lazy var leprechaun = Leprechaun(sky: characterWindow.skyLayer, renderer: renderer, characters: characterWindow,
                                                  size: displayScreen.frame.size)
    /// Halloween's bats, ghost and witch (on the main display).
    private(set) lazy var spooky = Spooky(sky: characterWindow.skyLayer, renderer: renderer, characters: characterWindow, size: displayScreen.frame.size)
    /// Valentine's Cupid (on the main display).
    private(set) lazy var cupid = Cupid(sky: characterWindow.skyLayer, renderer: renderer, characters: characterWindow, size: displayScreen.frame.size)
    /// Easter's egg hunt (on the main display).
    private(set) lazy var eggHunt = EggHunt(characters: characterWindow, renderer: renderer, size: displayScreen.frame.size)
    private(set) lazy var storm = Storm(sky: characterWindow.skyLayer, renderer: renderer, characters: characterWindow,
                                        size: displayScreen.frame.size, plays: displayScreen == NSScreen.screens.first)

    /// A firework lit with a click. Tied to others by fuses, it lights them too: the spark runs along each fuse
    /// and sets the next one off as it gets there — a show.
    private static func ignite(_ spot: CharacterEngine.PropSpot, renderer: MetalRenderer, characters: CharacterWindow?, aim: Bool = false) {
        let props = renderer.characters.props
        let links = characters?.worldLayout?.fuseLinks ?? []
        let fw = renderer.particles.fireworks, bounds = renderer.particles.bounds
        let step: Float = 0.8 // how long the spark takes along one fuse
        var hop: [UUID: Int] = [spot.id: 0]
        var queue = [spot.id]
        var burns: [(from: CGRect, to: CGRect, at: Int)] = []
        while !queue.isEmpty {
            let id = queue.removeFirst()
            for (a, b) in links where a == id || b == id {
                let other = a == id ? b : a
                guard hop[other] == nil, let from = props.first(where: { $0.id == id }), let to = props.first(where: { $0.id == other }) else { continue }
                hop[other] = hop[id]! + 1
                queue.append(other)
                burns.append((from.frame, to.frame, hop[id]!))
            }
        }
        for (id, h) in hop {
            guard let p = props.first(where: { $0.id == id }) else { continue }
            if h == 0 { fire(p.kind, frame: p.frame, id: p.id, fireworks: fw, bounds: bounds, characters: characters, aim: aim); continue }
            fw.after(Float(h) * step) {
                MainActor.assumeIsolated { fire(p.kind, frame: p.frame, id: p.id, fireworks: fw, bounds: bounds, characters: characters, aim: aim) }
            }
        }
        for burn in burns { // the spark fizzing along the fuse
            let a = SIMD2(Float(burn.from.midX), Float(burn.from.minY + min(burn.from.height * 0.12, 6)))
            let b = SIMD2(Float(burn.to.midX), Float(burn.to.minY + min(burn.to.height * 0.12, 6)))
            let sag = 4 + simd_distance(a, b) * 0.09
            for k in 0...12 {
                let u = Float(k) / 12
                let at = a + (b - a) * u - [0, sag * 4 * u * (1 - u)]
                fw.after(Float(burn.at) * step + u * step) { fw.fountain(at: at, seconds: 0.1, rate: 140, speed: 30...90, spread: 1.5) }
            }
        }
        if hop.count > 1 { Sound.play(.fountain, volume: 0.3) } // the fuse hisses
    }

    /// Midnight: every firework on this display goes off by itself, one after another (tied ones along their fuses).
    private static func fireAll(renderer: MetalRenderer, characters: CharacterWindow?, aim: Bool) {
        let fireworks = renderer.characters.props.filter { WorldLayout.isFirework($0.kind) }
        let fw = renderer.particles.fireworks
        if aim { fw.focus = SIMD2(fw.focusBounds.x / 2, fw.focusBounds.y / 2 + 150) } else { fw.focus = nil }
        fw.autoFinale = fireworks.isEmpty // nothing put out: the sky's own rockets burst behind the greeting
        let links = characters?.worldLayout?.fuseLinks ?? []
        var lit = Set<UUID>()
        var order = 0
        for spot in fireworks where !lit.contains(spot.id) {
            // light each group once, from one of its fireworks
            var group: Set<UUID> = [spot.id], queue = [spot.id]
            while let id = queue.popLast() {
                for (a, b) in links where a == id || b == id { let o = a == id ? b : a; if group.insert(o).inserted { queue.append(o) } }
            }
            lit.formUnion(group)
            renderer.particles.fireworks.after(0.6 + Float(order) * 0.7) {
                MainActor.assumeIsolated { ignite(spot, renderer: renderer, characters: characters, aim: aim) }
            }
            order += 1
        }
    }

    /// Fireworks set off with a click — each its own way.
    private static func fire(_ kind: String, frame f: CGRect, id: UUID, fireworks fw: Fireworks, bounds: SIMD2<Float>, characters: CharacterWindow?,
                             aim: Bool = false) {
        // At midnight they all burst behind the greeting in the middle of the screen.
        func spot() -> SIMD2<Float>? { aim ? fw.nearFocus() : nil }
        func at(_ x: CGFloat, _ y: CGFloat) -> SIMD2<Float> { SIMD2(Float(f.minX + x * f.width), Float(f.minY + y * f.height)) }
        let top = at(0.5, 1)
        switch kind {
        case "newyear/rocket_box": // three rockets, the middle one big
            for k in 0..<3 {
                fw.after(Float(k) * 0.35) { fw.launch(from: top + [Float(k - 1) * 8, -6], bounds: bounds, big: k == 1, target: spot()) }
            }
        case "newyear/pyro_cannon": // a boom, a big shell out of the muzzle, smoke and sparks
            let muzzle = at(0.92, 0.86)
            fw.bang(at: muzzle, size: 1.3)
            fw.launch(from: muzzle, bounds: bounds, big: true, shape: .peony, angle: 0.35, sound: false, target: spot())
            Sound.play(.fireworkBoomBig, volume: 0.8)
        case "newyear/pyro_rocket":
            characters?.vanish(id, for: 4)
            fw.launch(from: top, bounds: bounds, shape: .peony, color: 0.3, target: spot())
        case "newyear/pyro_golden":
            characters?.vanish(id, for: 4)
            fw.launch(from: top, bounds: bounds, shape: .willow, color: 0.05, target: spot())
        case "newyear/pyro_comet":
            characters?.vanish(id, for: 4)
            fw.launch(from: top, bounds: bounds, shape: .ring, color: 0.45, target: spot())
        case "newyear/pyro_whistler":
            characters?.vanish(id, for: 4)
            fw.launch(from: top, bounds: bounds, shape: .crackle, color: 0.75, whistle: true, target: spot())
        case "newyear/pyro_bigbang":
            characters?.vanish(id, for: 5)
            fw.launch(from: top, bounds: bounds, big: true, shape: .peony, double: true, target: spot())
        case "newyear/pyro_roman": // six coloured stars, one after another
            fw.fountain(at: top, seconds: 0.4, rate: 60, speed: 60...120, spread: 0.6)
            for k in 0..<6 {
                fw.after(0.4 + Float(k) * 0.45) {
                    fw.launch(from: top, bounds: bounds, shape: .peony, color: Float(k) / 6, peak: top.y + Float.random(in: 220...380), scale: 0.45, target: spot())
                }
            }
        case "newyear/pyro_battery": // nine shots, left to right and back
            for k in 0..<9 {
                fw.after(0.3 + Float(k) * 0.28) {
                    let lean = Float(k % 3 - 1) * 0.18
                    fw.launch(from: top, bounds: bounds, shape: k % 2 == 0 ? .peony : .crackle, color: Float(k) / 9,
                              peak: top.y + Float.random(in: 260...460), scale: 0.6, angle: lean, target: spot())
                }
            }
        case "newyear/pyro_fountain":
            fw.fountain(at: top, seconds: 3.2)
            Sound.play(.fountain, volume: 0.6)
        case "newyear/pyro_firecracker": // the fuse fizzes, then BANG
            fw.fountain(at: at(0.75, 0.98), seconds: 0.9, rate: 70, speed: 30...90, spread: 1.2)
            fw.after(0.9) { fw.bang(at: at(0.5, 0.5), size: 1.2); MainActor.assumeIsolated { characters?.vanish(id, for: 3) } }
        case "newyear/pyro_string": // a rattle of little bangs up the string
            fw.fountain(at: at(0.5, 0.05), seconds: 0.4, rate: 70, speed: 30...90, spread: 1.2)
            for k in 0..<8 {
                fw.after(0.4 + Float(k) * 0.16) { fw.bang(at: at(k % 2 == 0 ? 0.3 : 0.7, 0.12 + 0.11 * CGFloat(k)), size: 0.6) }
            }
            fw.after(1.8) { MainActor.assumeIsolated { characters?.vanish(id, for: 3) } }
        default: break
        }
    }

    /// A party thing clicked on the desktop: the fireworks box sends up a few rockets, the champagne pops its cork
    /// (foam spraying), a balloon bursts into confetti (and is gone).
    private static func react(_ spot: CharacterEngine.PropSpot, at p: SIMD2<Float>, renderer: MetalRenderer, characters: CharacterWindow?,
                              storm: Storm?, hunt: EggHunt?, cupid: Cupid?, spooky: Spooky?, leprechaun: Leprechaun?) {
        let f = spot.frame
        let particles = renderer.particles
        let top = SIMD2(Float(f.midX), Float(f.maxY))
        func drops(_ n: Int, at q: SIMD2<Float>, speed: ClosedRange<Float>, spread: Float = 1) {
            for _ in 0..<n {
                let a = Float.pi / 2 + .random(in: -1...1) * spread
                particles.spray(.debris(.rain, at: q, velocity: SIMD2(cos(a), sin(a)) * Float.random(in: speed), size: Float.random(in: 0.8...1.4)))
            }
        }
        switch spot.kind {
        case "summer/ball": // a kick: up it goes
            characters?.jiggle(spot.id, .bounce); Sound.play(.boing, volume: 0.5)
        case "summer/crab":
            characters?.jiggle(spot.id, .scuttle); Sound.play(.click, volume: 0.5)
        case "summer/parasol", "summer/palm", "summer/chair":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.swoosh, volume: 0.3)
        case "summer/castle":
            characters?.jiggle(spot.id, .squash); Sound.play(.splash, volume: 0.3)
        case "summer/icecream":
            characters?.jiggle(spot.id, .hop); Sound.play(.pop, volume: 0.5)
        case "stpatrick:leprechaun": // caught!
            leprechaun?.caught(spot.id)
        case "stpatrick/leprechaun", "stpatrick/pot":
            characters?.jiggle(spot.id, .hop)
            leprechaun?.burst(at: CGPoint(x: f.midX, y: f.minY + f.height * 0.7), coins: 18)
        case "stpatrick/harp":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.harp, volume: 0.7)
            renderer.particles.fireworks.fountain(at: [Float(f.midX), Float(f.maxY)], seconds: 0.5, rate: 60, speed: 20...70, spread: 3.1, color: 0.1)
        case "stpatrick/horseshoe":
            characters?.jiggle(spot.id, .spin); Sound.play(.coin, volume: 0.6)
            renderer.particles.fireworks.fountain(at: [Float(f.midX), Float(f.midY)], seconds: 0.4, rate: 90, speed: 30...90, spread: 3.1, color: 0.1)
        case "stpatrick/hat", "stpatrick/clover":
            characters?.jiggle(spot.id, .hop); Sound.play(.boing, volume: 0.5)
        case "thanksgiving/leafpile": // a kick into the pile: leaves fly
            characters?.jiggle(spot.id, .squash); Sound.play(.swoosh, volume: 0.5)
            for _ in 0..<40 {
                let a = Float.random(in: 0.3...(.pi - 0.3))
                particles.spray(.debris(.leaves, at: top - [0, Float(f.height) * 0.3], velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 80...240),
                                        size: Float.random(in: 6...10)))
            }
        case "spooky:ghost":
            spooky?.poof(spot.id)
        case let kind where kind.hasPrefix("halloween/pumpkin"):
            let lit = characters?.toggleGlow(spot.id) ?? true
            characters?.jiggle(spot.id, .squash)
            if !lit { spooky?.puff(at: CGPoint(x: f.midX, y: f.maxY)) } // a wisp of smoke from the snuffed candle
            Sound.play(lit ? .sparkle : .swoosh, volume: 0.5)
        case "halloween/lantern":
            characters?.toggleGlow(spot.id); Sound.play(.sparkle, volume: 0.4)
        case "halloween/ghost":
            characters?.jiggle(spot.id, .rise); Sound.play(.boo, volume: 0.7)
        case "halloween/witch":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.cackle, volume: 0.6)
            renderer.particles.fireworks.fountain(at: [Float(f.maxX - f.width * 0.1), Float(f.minY + f.height * 0.3)], seconds: 0.6, rate: 120,
                                                  speed: 20...80, spread: 3.1, color: 0.75)
        case "halloween/cat":
            characters?.jiggle(spot.id, .hop); Sound.play(.meow, volume: 0.7)
        case "halloween/owl", "halloween/tree":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.hoot, volume: 0.7)
        case "halloween/cauldron":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.bubble, volume: 0.7)
            renderer.particles.fireworks.fountain(at: [Float(f.midX), Float(f.maxY - f.height * 0.1)], seconds: 0.8, rate: 90, speed: 40...120,
                                                  spread: 0.5, color: 0.33)
        case "halloween/grave", "halloween/scarecrow":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.creak, volume: 0.7)
        case "halloween/candy":
            characters?.jiggle(spot.id, .squash); Sound.play(.pop, volume: 0.5)
        case WorldArt.spider:
            characters?.jiggle(spot.id, .squash); Sound.play(.boo, volume: 0.3)
        case "valentine/cupid": // he shoots
            characters?.jiggle(spot.id, .wiggle)
            cupid?.shoot(from: CGPoint(x: f.minX + Cupid.bow.x * f.width, y: f.minY + Cupid.bow.y * f.height))
        case "valentine/balloon_red", "valentine/balloon_pink": // pops into hearts, and a new one is there a while later
            Sound.play(.balloonPop, volume: 0.8)
            cupid?.burst(at: CGPoint(x: f.midX, y: f.maxY - f.width * 0.5), count: 14)
            characters?.vanish(spot.id, for: 20)
        case "valentine/letter":
            characters?.jiggle(spot.id, .hop)
            Sound.play(.paper, volume: 0.6)
            characters?.note(Self.loveNotes.randomElement()!, above: CGPoint(x: f.midX, y: f.maxY + 6))
        case "valentine/heart":
            characters?.jiggle(spot.id, .squash); Sound.play(.kiss, volume: 0.7)
            cupid?.burst(at: CGPoint(x: f.midX, y: f.maxY), count: 8)
        case "valentine/roses", "valentine/rosebush":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.swoosh, volume: 0.3)
            for _ in 0..<18 {
                let a = Float.random(in: 0.3...(.pi - 0.3))
                particles.spray(.debris(.blossom, at: top, velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 40...120), size: Float.random(in: 1.6...2.4)))
            }
        case "valentine/chocolates":
            characters?.jiggle(spot.id, .squash); Sound.play(.pop, volume: 0.5)
        case "valentine/teddy":
            characters?.jiggle(spot.id, .squash); Sound.play(.squeak, volume: 0.6)
        case "valentine/lantern":
            characters?.jiggle(spot.id, .flicker); Sound.play(.sparkle, volume: 0.4)
        case "hunt:egg":
            hunt?.collect(spot.id)
        case let kind where kind.hasPrefix("easter/egg_"): // a painted egg hatches (and is back a while later)
            characters?.jiggle(spot.id, .wiggle)
            guard let host = characters?.host(ofObject: spot.id) else { return }
            let id = spot.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                characters?.vanish(id, for: 9)
                hunt?.hatch(at: CGPoint(x: f.midX, y: f.minY), in: host)
            }
        case "easter/chick":
            characters?.jiggle(spot.id, .hop); Sound.play(.cheep, volume: 0.8)
        case "easter/bunny":
            characters?.jiggle(spot.id, .hop); Sound.play(.boing, volume: 0.7)
        case "easter/lamb":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.baa, volume: 0.8)
        case "easter/choco":
            characters?.jiggle(spot.id, .squash); Sound.play(.pop, volume: 0.5)
        case "easter/basket", "easter/eggtree", "easter/tulips", "easter/daffodils", "easter/carrots":
            characters?.jiggle(spot.id, .wiggle); Sound.play(.swoosh, volume: 0.3)
        case "rain/zeus": // he hurls a bolt from his raised hand
            characters?.jiggle(spot.id, .wiggle)
            storm?.strike(from: CGPoint(x: f.minX + Storm.zeusHand.x * f.width, y: f.minY + Storm.zeusHand.y * f.height), thunder: 0.1)
        case "rain/poseidon": // up on his wave, and the water flies
            characters?.jiggle(spot.id, .rise)
            Sound.play(.splash, volume: 0.9)
            storm?.splash(at: CGPoint(x: f.midX, y: f.minY + f.height * 0.15), amount: 70, width: f.width * 1.4)
        case "rain/duck":
            characters?.jiggle(spot.id, .squash)
            Sound.play(.squeak, volume: 0.8)
        case "rain/frog":
            characters?.jiggle(spot.id, .hop)
            Sound.play(.croak, volume: 0.8)
        case "rain/umbrella": // a twirl shakes the rain off
            characters?.jiggle(spot.id, .spin)
            Sound.play(.swoosh, volume: 0.5)
            for _ in 0..<40 {
                let a = Float.random(in: 0...(2 * .pi))
                particles.spray(.debris(.rain, at: [Float(f.midX), Float(f.maxY - f.height * 0.22)], velocity: SIMD2(cos(a), abs(sin(a)) * 0.6) * Float.random(in: 120...280),
                                        size: .random(in: 0.8...1.3)))
            }
        case "rain/puddle":
            characters?.jiggle(spot.id, .squash)
            Sound.play(.splash, volume: 0.7)
            drops(40, at: [Float(f.midX), Float(f.midY)], speed: 120...300, spread: 0.9)
        case "rain/barrel":
            characters?.jiggle(spot.id, .wiggle)
            Sound.play(.splash, volume: 0.5)
            drops(24, at: top, speed: 80...200, spread: 0.7)
        case "rain/boat":
            characters?.jiggle(spot.id, .rock)
            Sound.play(.splash, volume: 0.3)
        case "rain/snail":
            characters?.jiggle(spot.id, .squash)
            Sound.play(.pop, volume: 0.4)
        case "rain/lamp":
            characters?.jiggle(spot.id, .flicker)
            Sound.play(.buzz, volume: 0.5)
        case "newyear/champagne":
            Sound.play(.corkPop, volume: 0.8)
            let dir: CGFloat = p.x < Float(f.midX) ? 1 : -1 // away from where it was clicked
            characters?.flyCork(from: CGPoint(x: f.midX, y: f.maxY - 2), toward: dir)
            for _ in 0..<40 { // foam fizzing up out of the neck
                let v = SIMD2<Float>(Float(dir) * .random(in: 10...70), .random(in: 120...300))
                particles.spray(.debris(.snow, at: top + [.random(in: -2...2), -3], velocity: v, size: .random(in: 1.2...2.4)))
            }
        case let kind where WorldLayout.isFirework(kind):
            ignite(spot, renderer: renderer, characters: characters)
        default: // a balloon
            guard spot.kind.hasPrefix("newyear/balloon") else { return }
            Sound.play(.balloonPop, volume: 0.8)
            let c = SIMD2(Float(f.midX), Float(f.maxY - f.width * 0.5))
            for _ in 0..<60 {
                let a = Float.random(in: 0...(2 * .pi))
                particles.spray(.debris(.confetti, at: c, velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 60...260), size: .random(in: 2...3.6)))
            }
            ThemeStore.shared.removeObject(spot.id)
        }
    }

    /// What a love letter says when it's opened.
    static let loveNotes = ["You make my heart skip a beat", "Be my Valentine?", "You're my favourite person", "I like you a latte",
                            "Every day with you is my favourite day", "You're the cheese to my macaroni", "Love you to the moon and back",
                            "You had me at hello", "We go together like rain and umbrellas", "You're one in a melon"]

    /// The New Year countdown ("10" … "1") and greeting, big in the upper middle of the screen: each number pops in.
    private func showBanner(_ text: String?) {
        guard let text else { banner.isHidden = true; return }
        let big = text.count <= 2
        let size: CGFloat = big ? 180 : 96
        banner.font = NSFont.systemFont(ofSize: size, weight: .black)
        banner.fontSize = size
        banner.string = text
        let bounds = contentView?.bounds ?? frame
        banner.frame = CGRect(x: 0, y: bounds.height * 0.55, width: bounds.width, height: size * 1.3)
        banner.isHidden = false
        let pop = CABasicAnimation(keyPath: "transform.scale")
        pop.fromValue = 1.5; pop.toValue = 1; pop.duration = 0.35
        pop.timingFunction = CAMediaTimingFunction(name: .easeOut)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0; fade.toValue = 1; fade.duration = 0.2
        banner.add(pop, forKey: "pop"); banner.add(fade, forKey: "fade")
    }

    /// Paused by the app (user pause, sleep, a full-screen app).
    var suspended = false { didSet { refreshPause() } }
    /// The weather isn't drawn (hidden or covered); the characters may still run.
    private var drawPaused = true

    /// A hidden window must not draw: asking a covered CAMetalLayer for a drawable can block the main thread for up
    /// to a second, which froze the whole app whenever maximised windows hid the weather.
    func refreshPause() {
        drawPaused = suspended || !occlusionState.contains(.visible)
        pauseClocks()
    }

    /// Re-levelling or re-ordering changes visibility before AppKit reports it: pause now, re-check shortly.
    func pauseWhileReordering() {
        drawPaused = true
        pauseClocks()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.refreshPause() }
    }

    /// Drawing: the weather's clock runs everything. Weather hidden: the plain clock keeps the characters going.
    private func pauseClocks() {
        weatherClock?.isPaused = drawPaused
        clock?.isPaused = suspended || !drawPaused
    }

    override func close() {
        snowBlast.stop()
        clock?.invalidate()
        clock = nil
        weatherClock?.invalidate()
        weatherClock = nil
        if let occlusionObserver { NotificationCenter.default.removeObserver(occlusionObserver) }
        occlusionObserver = nil
        drawPaused = true
        metalView.delegate = nil
        super.close()
    }

    /// One clock for everything on this display, ticking with the display itself (60 or 120 times a second, in step
    /// with each refresh): the characters, the world and the weather move together, every frame evenly spaced.
    /// (Before: the weather on the view's own 30 Hz timer and the characters on a separate run-loop timer, which
    /// drifted against the display and made motion judder.)
    private var clock: CADisplayLink?
    /// The weather's clock: hands over a drawable ready for each refresh, so the main thread never waits for one
    /// (asking the layer for the next drawable blocked it for 12–30 ms a frame and halved the frame rate).
    private var weatherClock: CAMetalDisplayLink?
    private lazy var weatherClockTarget = WeatherClockTarget(self)

    /// Normal mode adapts: smooth (60) while something moves fast — the pointer, a dragged window or toy, Santa
    /// flying or falling — and calm (30) when only the snow drifts down, which looks the same and costs half.
    /// (Low Power: always 30; Max Performance: always the display's top rate.)
    var adaptive = false
    private(set) var calm = false
    static let calmFPS = 30, smoothFPS = 60
    private var smoothUntil: CFTimeInterval = 0
    private var lastMouse = NSPoint.zero
    private var lastSpots: [Int: SIMD2<Float>] = [:]
    private var lastAdapt: CFTimeInterval = 0

    private func adaptFrameRate(at time: CFTimeInterval) {
        guard adaptive else { return }
        let dt = time - lastAdapt
        lastAdapt = time
        let mouse = NSEvent.mouseLocation
        var moving = mouse != lastMouse || NSEvent.pressedMouseButtons != 0 || renderer.toys.isBusy || Cannon.isBusy(time: time)
        lastMouse = mouse
        // Characters moving fast (a walk is slow enough for 30; a flight or a fall isn't).
        var spots: [Int: SIMD2<Float>] = [:]
        for s in renderer.characters.sprites { spots[s.id] = s.bottom }
        for p in renderer.characters.puppets { spots[100_000 + p.id] = p.origin }
        if dt > 0, dt < 0.2 {
            let limit = Float(140 * dt)
            for (id, p) in spots { if let q = lastSpots[id], simd_distance(p, q) > limit { moving = true; break } }
        }
        lastSpots = spots
        if moving { smoothUntil = time + 1.5 }
        let nowCalm = time > smoothUntil
        if nowCalm != calm {
            calm = nowCalm
            updateClock(fps: calm ? Self.calmFPS : Self.smoothFPS)
        }
    }

    /// Starts the clocks (once), at `fps` frames a second at most.
    func updateClock(fps: Int) {
        if clock == nil, let layer = metalView.layer as? CAMetalLayer {
            let link = displayScreen.displayLink(target: self, selector: #selector(frame(_:)))
            link.add(to: .main, forMode: .common) // keeps going during window drags and menu tracking
            clock = link
            layer.maximumDrawableCount = 3
            let weather = CAMetalDisplayLink(metalLayer: layer)
            weather.delegate = weatherClockTarget
            weather.preferredFrameLatency = 1
            weather.add(to: .main, forMode: .common)
            weatherClock = weather
        }
        let top = Float(min(fps, max(displayScreen.maximumFramesPerSecond, 30)))
        let range = CAFrameRateRange(minimum: top, maximum: top, preferred: top)
        if clock?.preferredFrameRateRange != range { clock?.preferredFrameRateRange = range }
        if weatherClock?.preferredFrameRateRange != range { weatherClock?.preferredFrameRateRange = range }
        #if DEBUG
        if CommandLine.arguments.contains("--fps-log") {
            FileHandle.standardError.write("clock fps \(fps) top \(top) screen max \(displayScreen.maximumFramesPerSecond) lowPower \(WeatherSettings.shared.isLowPower)\n".data(using: .utf8)!)
        }
        #endif
        pauseClocks()
    }

    #if DEBUG
    private var fpsStart: CFTimeInterval = 0, fpsLast: CFTimeInterval = 0, fpsFrames = 0, fpsWorst: CFTimeInterval = 0
    private var fpsWork: CFTimeInterval = 0, fpsWorkMax: CFTimeInterval = 0, fpsChars: CFTimeInterval = 0
    #endif

    @objc private func frame(_ link: CADisplayLink) { tick(at: link.targetTimestamp, drawable: nil) }

    /// One frame at `time` (when it will be on screen: motion lands exactly there); with a drawable, the weather too.
    fileprivate func tick(at time: CFTimeInterval, drawable: CAMetalDrawable?) {
        #if DEBUG // dev aid: `--fps-log` — frames per second and the longest gap, every 2 s
        if CommandLine.arguments.contains("--fps-log") {
            fpsFrames += 1; fpsWorst = max(fpsWorst, time - fpsLast); fpsLast = time
            if time - fpsStart >= 2 {
                FileHandle.standardError.write(String(format: "fps %.1f worst %.1f ms drawn %@ work avg %.2f max %.2f chars avg %.2f ms gpu %.2f ms wait %.2f ms\n",
                                                      Double(fpsFrames) / (time - fpsStart), fpsWorst * 1000, drawPaused ? "no" : "yes",
                                                      fpsWork / Double(max(fpsFrames, 1)) * 1000, fpsWorkMax * 1000,
                                                      fpsChars / Double(max(fpsFrames, 1)) * 1000, MetalRenderer.gpuTime * 1000,
                                                      MetalRenderer.drawableWait * 1000).data(using: .utf8)!)
                fpsStart = time; fpsFrames = 0; fpsWorst = 0; fpsWork = 0; fpsWorkMax = 0; fpsChars = 0
            }
        }
        #endif
        #if DEBUG
        let t0 = CACurrentMediaTime()
        defer {
            let t2 = CACurrentMediaTime()
            fpsWork += t2 - t0; fpsWorkMax = max(fpsWorkMax, t2 - t0)
        }
        #endif
        if characterWindow.isVisible, !CommandLine.arguments.contains("--no-chars-test") { renderer.tickCharacters(at: time) }
        adaptFrameRate(at: time)
        #if DEBUG
        fpsChars += CACurrentMediaTime() - t0
        #endif
        guard let drawable, !drawPaused else { return }
        renderer.frameTime = time
        renderer.render(size: metalView.bounds.size, visible: true) { drawable }
    }

    override func sendEvent(_ event: NSEvent) {
        let p = SIMD2(Float(event.locationInWindow.x), Float(event.locationInWindow.y))
        switch event.type {
        case .leftMouseDown: renderer.toys.mouseDown(at: p, time: event.timestamp, clicks: event.clickCount)
        case .leftMouseDragged: renderer.toys.mouseDragged(to: p, time: event.timestamp)
        case .leftMouseUp: renderer.toys.mouseUp(at: p, time: event.timestamp)
        case .scrollWheel:
            let step = event.hasPreciseScrollingDeltas ? 0.004 : 0.05
            renderer.toys.scroll(at: p, by: Float(event.scrollingDeltaY * step))
        case .mouseMoved: break
        default: super.sendEvent(event)
        }
        if WeatherSettings.shared.isDrawingCloud { NSCursor.cloud.set() } // keep the cloud pointer while drawing
    }

    /// Small popover under a clicked cloud: snowfall slider and remove button.
    private func showCloudControls(id: Int, rect: CGRect) {
        let toys = renderer.toys
        guard let intensity = toys.cloudIntensity(id) else { return }
        cloudPopover?.performClose(nil)
        let popover = NSPopover()
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: CloudControlsView(
            intensity: Double(intensity),
            onChange: { toys.setCloudIntensity(id, Float($0)) },
            onRemove: { [weak popover] in
                toys.removeCloud(id)
                popover?.performClose(nil)
            }))
        NSApp.activate()
        popover.show(relativeTo: rect, of: metalView, preferredEdge: .minY)
        popover.contentViewController?.view.window?.level = .popUpMenu // above app windows even in Behind mode
        cloudPopover = popover
    }
}

/// Keeps exactly one weather overlay (and optional Christmas frame) per display and applies settings.
@MainActor
final class OverlayWindowManager {
    private var overlays: [OverlayWindow] = []

    /// Theme Studio's "Test Midnight": the countdown jumps to its last 5 seconds, then midnight happens for real —
    /// the finale, every firework set off, the gifts. Once all the gifts are opened, everything is back as it was.
    func summonSpooks() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let main = self?.overlays.first(where: { $0.displayScreen == NSScreen.screens.first }) else { return }
            main.spooky.flyWitch()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { main.spooky.floatGhost() }
        }
    }

    func sendGulls() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.overlays.first { $0.displayScreen == NSScreen.screens.first }?.gulls.fly()
        }
    }

    func showRainbow() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.overlays.first { $0.displayScreen == NSScreen.screens.first }?.leprechaun.show()
        }
    }

    func callCupid() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.overlays.first { $0.displayScreen == NSScreen.screens.first }?.cupid.visit()
        }
    }

    func startEggHunt() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.overlays.first { $0.displayScreen == NSScreen.screens.first }?.eggHunt.start()
        }
    }

    func summonStorm() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            self?.overlays.first { $0.displayScreen == NSScreen.screens.first }?.storm.visit()
        }
    }

    func startMidnightTest() {
        NewYearGifts.shared.clear()
        Fireworks.testMidnight = Date().addingTimeInterval(5.4)
        for overlay in overlays { overlay.renderer.particles.fireworks.endShow() }
        NewYearGifts.shared.onBurst = { [weak self] point in self?.burst(at: point) }
        NewYearGifts.shared.onAllOpened = { [weak self] in
            guard Fireworks.testMidnight != nil else { return }
            self?.endMidnightTest()
        }
    }

    func endMidnightTest() {
        Fireworks.testMidnight = nil
        NewYearGifts.shared.clear()
        for overlay in overlays { overlay.renderer.particles.fireworks.endShow() }
    }

    /// A gift bursting open at `point` (global): a pop of sparks and a puff of confetti on its display.
    private func burst(at point: CGPoint) {
        guard let overlay = overlays.first(where: { $0.displayScreen.frame.contains(point) }) else { return }
        let f = overlay.displayScreen.frame
        let p = SIMD2(Float(point.x - f.minX), Float(point.y - f.minY))
        let particles = overlay.renderer.particles
        particles.fireworks.bang(at: p, size: 0.7, sound: false)
        for _ in 0..<50 {
            let a = Float.random(in: 0.3...(Float.pi - 0.3))
            particles.spray(.debris(.confetti, at: p, velocity: SIMD2(cos(a), sin(a)) * Float.random(in: 120...320), size: .random(in: 2...3.6)))
        }
    }
    var characterWindows: [NSWindow] { overlays.map(\.characterWindow) }
    var weatherWindows: [NSWindow] { overlays }
    /// Created only when the frame is switched on (it's opt-in), one per display.
    private var frames: [ChristmasFrameWindow?] = []
    /// Overlays whose display is covered by a native full-screen app.
    private var fullScreen: Set<ObjectIdentifier> = []
    private var isDrawingCloud = false
    /// While one of our own windows is in front, the weather is lifted just below it, over every other app,
    /// so the theme can be seen playing even when maximised windows hide the desktop.
    private weak var showcase: NSWindow?

    func showcase(below window: NSWindow?) {
        guard window !== showcase else { return }
        showcase = window
        applySettings()
    }
    private var escapeMonitor: Any?

    init() {
        NewYearGifts.shared.onBurst = { [weak self] point in MainActor.assumeIsolated { self?.burst(at: point) } }
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
        WindowTracker.shared.onUpdate = { [weak self] in self?.detectFullScreen() }
        rebuild()
        track { [weak self] in self?.applySettings() }
    }

    private var displaySignature: [String] = []
    private var pendingRebuild: DispatchWorkItem?

    /// Screen-parameter notifications come in bursts (wake, Dock and menu bar changes): wait for the burst to end,
    /// and only rebuild when the displays really changed, so drifts, toys and characters survive.
    private func screensChanged() {
        pendingRebuild?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                if Self.signature() != self.displaySignature { self.rebuild() } else { self.applySettings() }
            }
        }
        pendingRebuild = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    private static func signature() -> [String] {
        NSScreen.screens.map { "\($0.localizedName)|\($0.frame)|\($0.backingScaleFactor)" }
    }

    private func rebuild() {
        displaySignature = Self.signature()
        overlays.forEach { $0.characterWindow.close(); $0.close() }
        frames.forEach { $0?.close() }
        overlays = NSScreen.screens.map(OverlayWindow.init)
        frames = Array(repeating: nil, count: NSScreen.screens.count)
        fullScreen = []
        applySettings()
    }

    /// The frontmost app's window exactly covering a whole display (menu bar area included) means a full-screen
    /// app. Not widgets, and not the system's own full-screen helpers (dragging a widget, showing the desktop,
    /// Mission Control put transparent screen-sized windows up for a moment): those must not hide the theme.
    private static let systemOwners: Set<String> = ["Window Server", "WindowManager", "Notification Centre", "Notification Center",
                                                   "Dock", "Control Centre", "Control Center", "SystemUIServer", "Spotlight",
                                                   "Wallpaper", "loginwindow", "Screenshot", "screencaptureui"]

    private let bars = ScreenBars()

    /// A window filling the screen (the desktop is out of sight): the menu bar and the Dock get the theme's bars.
    private func updateBars() {
        let s = WeatherSettings.shared
        var frames: [String: CGRect] = [:]
        for screen in NSScreen.screens {
            let v = screen.visibleFrame
            // The frontmost window that fills this display (the list runs front to back).
            if let big = WindowTracker.shared.windows.first(where: { w in
                !w.isWidget && !Self.systemOwners.contains(w.owner)
                    && w.frame.width >= v.width * 0.9 && w.frame.height >= v.height * 0.85 && v.intersects(w.frame)
            }) { frames[screen.localizedName] = big.frame }
        }
        // A window fills a display (short of a native full-screen space): the world hides there — only the frame and
        // whatever stands on the Dock stay — and (when the frame is on) the menu bar and Dock get the theme's bars.
        let filling = !frames.isEmpty && fullScreen.isEmpty && s.hasWorld && !s.isPaused && !s.isSystemPaused
        bars.show(filling && s.screenBars, theme: s.effectiveTheme, frames: frames)
        for overlay in overlays {
            overlay.characterWindow.setScreenFilled(filling && frames[overlay.displayScreen.localizedName] != nil)
        }
    }

    private func detectFullScreen() {
        defer { updateBars() }
        let front = NSWorkspace.shared.frontmostApplication?.localizedName
        let windows = WindowTracker.shared.windows.filter { w in
            !w.isWidget && !Self.systemOwners.contains(w.owner) && (front == nil || w.owner == front)
        }
        let covered = Set(overlays.filter { overlay in
            let screen = overlay.displayScreen.frame
            return windows.contains { window in
                let f = window.frame
                return abs(f.minX - screen.minX) < 1 && abs(f.minY - screen.minY) < 1
                    && abs(f.width - screen.width) < 1 && abs(f.height - screen.height) < 1
            }
        }.map(ObjectIdentifier.init))
        guard covered != fullScreen else { return }
        fullScreen = covered
        applySettings()
    }

    private func applySettings() {
        let s = WeatherSettings.shared
        let (level, maxPerformance, showFrame, lowPower) = (s.layer.windowLevel, s.maxPerformance, s.christmasFrame && s.isChristmas, s.isLowPower)
        let paused = s.isPaused || s.isSystemPaused || !s.hasTheme // nothing plays until a theme is chosen
        _ = s.screenBars
        defer { updateBars() }
        let drawing = s.isDrawingCloud
        WindowTracker.shared.isActive = !paused
        if drawing != isDrawingCloud {
            isDrawingCloud = drawing
            drawing ? beginDrawingCloud() : endDrawingCloud()
        }
        let lifted = showcase.flatMap { $0.isVisible && !$0.isMiniaturized ? $0 : nil }
        for (index, overlay) in overlays.enumerated() {
            let hidden = paused || fullScreen.contains(ObjectIdentifier(overlay))
            // Drawing a cloud: above everything, taking the mouse. Showcasing: just below our own window.
            let target: NSWindow.Level = drawing ? .popUpMenu : (lifted?.level ?? level)
            let relevel = overlay.level != target
            if relevel { overlay.pauseWhileReordering(); overlay.level = target } // only touch what changed
            overlay.acceptsMouseMovedEvents = drawing
            if drawing { overlay.ignoresMouseEvents = false }
            // Drawing a cloud: an invisible film so clicks on empty sky aren't passed through to the desktop.
            overlay.backgroundColor = drawing ? NSColor(white: 0, alpha: 0.012) : .clear
            let fps = lowPower ? 30 : maxPerformance ? overlay.displayScreen.maximumFramesPerSecond : 60
            overlay.suspended = hidden
            overlay.adaptive = !lowPower && !maxPerformance
            overlay.updateClock(fps: overlay.adaptive && overlay.calm ? OverlayWindow.calmFPS : fps)
            if hidden {
                if overlay.isVisible { overlay.orderOut(nil) }
            } else if !drawing, let lifted {
                overlay.order(.below, relativeTo: lifted.windowNumber)
                if !overlay.isVisible { overlay.orderFrontRegardless() } // never lose the weather over a reorder
            } else if relevel || !overlay.isVisible {
                overlay.orderFrontRegardless()
            }
            if hidden || !showFrame {
                if frames[index]?.isVisible == true { frames[index]?.orderOut(nil) }
            } else {
                let frame = frames[index] ?? ChristmasFrameWindow(screen: overlay.displayScreen)
                frames[index] = frame
                if !frame.isVisible { frame.orderFrontRegardless() }
            }
            let cast = overlay.characterWindow
            if hidden || !s.hasWorld {
                if cast.isVisible { cast.orderOut(nil) }
            } else if !cast.isVisible {
                cast.orderFrontRegardless()
            }
            // Rain: thunderstorms (while the theme is on and they're wanted).
            overlay.storm.setEnabled(!hidden && s.effectiveTheme == .rain && ThemeStore.shared.live.storms)
            overlay.spooky.setEnabled(!hidden && s.effectiveTheme == .halloween && overlay.displayScreen == NSScreen.screens.first,
                                      bats: ThemeStore.shared.live.bats, visitors: ThemeStore.shared.live.spooks)
            overlay.gulls.setEnabled(!hidden && s.effectiveTheme == .summer && ThemeStore.shared.live.gulls
                                     && overlay.displayScreen == NSScreen.screens.first)
            overlay.leprechaun.setEnabled(!hidden && s.effectiveTheme == .stPatrick && ThemeStore.shared.live.leprechaun
                                          && overlay.displayScreen == NSScreen.screens.first)
            overlay.cupid.setEnabled(!hidden && s.effectiveTheme == .valentine && ThemeStore.shared.live.cupid
                                     && overlay.displayScreen == NSScreen.screens.first)
            // Easter: the bunny's egg hunts (on the main display).
            overlay.eggHunt.setEnabled(!hidden && s.effectiveTheme == .easter && ThemeStore.shared.live.eggHunt
                                       && overlay.displayScreen == NSScreen.screens.first)
        }
        // New Year's Eve: the countdown in the corner from the start (on the main display) — and at midnight the show
        // in the middle, while the corner one steps aside.
        if !paused, s.effectiveTheme == .newYear {
            let clock = newYearClock ?? NewYearClock()
            let fresh = newYearClock == nil
            newYearClock = clock
            clock.show(on: NSScreen.screens.first)
            if showTimer == nil {
                let timer = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.updateShow() } }
                RunLoop.main.add(timer, forMode: .common)
                showTimer = timer
                updateShow()
            }
            #if DEBUG // dev aid: `--capture-countdown <png>` saves the countdown 2 s after it first shows
            if fresh, let i = CommandLine.arguments.firstIndex(of: "--capture-countdown"), i + 1 < CommandLine.arguments.count {
                let url = URL(fileURLWithPath: CommandLine.arguments[i + 1])
                let delay = i + 2 < CommandLine.arguments.count ? Double(CommandLine.arguments[i + 2]) ?? 2 : 2 // `… <png> [seconds]`
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { captureWindow(clock, to: url) }
            }
            #endif
        } else {
            if newYearClock?.isVisible == true { newYearClock?.orderOut(nil) }
            showTimer?.invalidate(); showTimer = nil
            newYearShow?.hide()
        }
    }
    private var showTimer: Timer?
    private var newYearShow: NewYearShow?

    /// The last ten seconds and midnight: the show in the middle on, the corner countdown faded away — and back after.
    private func updateShow() {
        let on = NewYearShow.isOn()
        if on {
            let show = newYearShow ?? NewYearShow()
            #if DEBUG // dev aid: `--capture-show <dir>` saves the show every 0.4 s for 14 s from when it starts
            if newYearShow == nil, let i = CommandLine.arguments.firstIndex(of: "--capture-show"), i + 1 < CommandLine.arguments.count {
                let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
                for k in 0..<35 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 + Double(k) * 0.4) {
                        captureWindow(show, to: dir.appendingPathComponent(String(format: "show_%03d.png", k)))
                    }
                }
            }
            #endif
            newYearShow = show
            show.show(on: NSScreen.screens.first)
        } else {
            newYearShow?.hide()
        }
        if let clock = newYearClock, clock.alphaValue != (on ? 0 : 1) {
            NSAnimationContext.runAnimationGroup { $0.duration = 0.4; clock.animator().alphaValue = on ? 0 : 1 }
        }
    }
    private var newYearClock: NewYearClock?

    private func beginDrawingCloud() {
        NSApp.activate()
        NSCursor.cloud.set()
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event } // Esc cancels
            MainActor.assumeIsolated { WeatherSettings.shared.isDrawingCloud = false }
            return nil
        }
    }

    private func endDrawingCloud() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        NSCursor.arrow.set()
    }
}
