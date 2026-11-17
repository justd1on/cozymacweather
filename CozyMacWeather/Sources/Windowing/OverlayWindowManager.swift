import AppKit
import MetalKit
import SwiftUI

/// Borderless, transparent, click-through window covering one whole display on every Space.
/// A non-activating panel, so grabbing a toy never steals focus from the app the user is working in.
class ClickThroughWindow: NSPanel {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        hidesOnDeactivate = false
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

/// The Metal weather layer for one display.
final class OverlayWindow: ClickThroughWindow {
    let displayScreen: NSScreen
    let metalView: MTKView
    let renderer: MetalRenderer
    /// The theme's placed decorations: plain image layers under the weather, so snow falls in front of them.
    private let decorations = NSView()
    private var cloudPopover: NSPopover?

    override init(screen: NSScreen) {
        displayScreen = screen
        let frame = screen.frame
        renderer = MetalRenderer(screen: screen)
        metalView = MTKView(frame: CGRect(origin: .zero, size: frame.size), device: MetalContext.shared.device)
        super.init(screen: screen)
        // Selective click-through: only take the mouse while it hovers a toy or a rollable drift.
        renderer.onMouseCapture = { [weak self] capture in self?.ignoresMouseEvents = !capture }
        renderer.toys.onCloudClicked = { [weak self] id, rect in self?.showCloudControls(id: id, rect: rect) }

        metalView.colorPixelFormat = MetalContext.pixelFormat
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.layer?.isOpaque = false
        metalView.autoResizeDrawable = false
        metalView.drawableSize = MetalRenderer.drawableSize(for: frame.size, backingScale: screen.backingScaleFactor)
        metalView.delegate = renderer

        let container = NSView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        decorations.frame = container.bounds
        decorations.wantsLayer = true
        metalView.frame = container.bounds
        for view in [decorations, metalView] as [NSView] {
            view.autoresizingMask = [.width, .height]
            container.addSubview(view)
        }
        contentView = container
        track { [weak self] in self?.layoutDecorations() }
    }

    /// Rebuilds the decoration layers from the live theme's saved setup (runs only when that setup changes).
    private func layoutDecorations() {
        let name = displayScreen.localizedName, size = displayScreen.frame.size
        let placed = ThemeStore.shared.live.decorations.filter { $0.screen == name }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        decorations.layer?.sublayers = placed.compactMap { decoration in
            guard let image = SpriteLibrary.image(decoration.sprite),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
            let height = decoration.height, width = height * image.size.width / max(image.size.height, 1)
            let layer = CALayer()
            layer.contents = cgImage
            layer.contentsGravity = .resizeAspect
            layer.contentsScale = displayScreen.backingScaleFactor
            layer.frame = CGRect(x: decoration.x * size.width - width / 2, y: decoration.y * size.height,
                                 width: width, height: height)
            return layer
        }
        CATransaction.commit()
    }

    override func sendEvent(_ event: NSEvent) {
        let p = SIMD2(Float(event.locationInWindow.x), Float(event.locationInWindow.y))
        switch event.type {
        case .leftMouseDown: renderer.toys.mouseDown(at: p, time: event.timestamp)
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
    private var frames: [ChristmasFrameWindow] = []
    /// Overlays whose display is covered by a native full-screen app.
    private var fullScreen: Set<ObjectIdentifier> = []
    private var isDrawingCloud = false
    private var escapeMonitor: Any?

    init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        WindowTracker.shared.onUpdate = { [weak self] in self?.detectFullScreen() }
        rebuild()
        track { [weak self] in self?.applySettings() }
    }

    private func rebuild() {
        overlays.forEach { $0.close() }
        frames.forEach { $0.close() }
        overlays = NSScreen.screens.map(OverlayWindow.init)
        frames = NSScreen.screens.map(ChristmasFrameWindow.init)
        fullScreen = []
        applySettings()
    }

    /// A regular app window exactly covering a whole display (menu bar area included) means a full-screen app.
    private func detectFullScreen() {
        let windows = WindowTracker.shared.windows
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
        let paused = s.isPaused || s.isSystemPaused
        let drawing = s.isDrawingCloud
        WindowTracker.shared.isActive = !paused
        if drawing != isDrawingCloud {
            isDrawingCloud = drawing
            drawing ? beginDrawingCloud() : endDrawingCloud()
        }
        for (overlay, frame) in zip(overlays, frames) {
            let hidden = paused || fullScreen.contains(ObjectIdentifier(overlay))
            // While drawing a cloud every overlay sits above all windows and takes the mouse everywhere.
            overlay.level = drawing ? .popUpMenu : level
            overlay.acceptsMouseMovedEvents = drawing
            if drawing { overlay.ignoresMouseEvents = false }
            overlay.metalView.preferredFramesPerSecond =
                lowPower ? 20 : maxPerformance ? overlay.displayScreen.maximumFramesPerSecond : 30
            overlay.metalView.isPaused = hidden
            if hidden { overlay.orderOut(nil) } else { overlay.orderFrontRegardless() }
            if hidden || !showFrame { frame.orderOut(nil) } else { frame.orderFrontRegardless() }
        }
    }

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
