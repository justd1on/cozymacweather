import AppKit
import MetalKit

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

    override init(screen: NSScreen) {
        displayScreen = screen
        let frame = screen.frame
        renderer = MetalRenderer(screen: screen)
        metalView = MTKView(frame: CGRect(origin: .zero, size: frame.size), device: MetalContext.shared.device)
        super.init(screen: screen)
        // Selective click-through: only take the mouse while it hovers a toy or a rollable drift.
        renderer.onMouseCapture = { [weak self] capture in self?.ignoresMouseEvents = !capture }

        metalView.colorPixelFormat = MetalContext.pixelFormat
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.layer?.isOpaque = false
        metalView.autoResizeDrawable = false
        metalView.drawableSize = MetalRenderer.drawableSize(for: frame.size, backingScale: screen.backingScaleFactor)
        metalView.delegate = renderer
        contentView = metalView
    }

    override func sendEvent(_ event: NSEvent) {
        let p = SIMD2(Float(event.locationInWindow.x), Float(event.locationInWindow.y))
        switch event.type {
        case .leftMouseDown: renderer.toys.mouseDown(at: p, time: event.timestamp)
        case .leftMouseDragged: renderer.toys.mouseDragged(to: p, time: event.timestamp)
        case .leftMouseUp: renderer.toys.mouseUp(at: p, time: event.timestamp)
        default: super.sendEvent(event)
        }
    }
}

/// Keeps exactly one weather overlay (and optional Christmas frame) per display and applies settings.
@MainActor
final class OverlayWindowManager {
    private var overlays: [OverlayWindow] = []
    private var frames: [ChristmasFrameWindow] = []

    init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        rebuild()
        track { [weak self] in self?.applySettings() }
    }

    private func rebuild() {
        overlays.forEach { $0.close() }
        frames.forEach { $0.close() }
        overlays = NSScreen.screens.map(OverlayWindow.init)
        frames = NSScreen.screens.map(ChristmasFrameWindow.init)
        applySettings()
    }

    private func applySettings() {
        let s = WeatherSettings.shared
        let (level, paused, maxPerformance, showFrame) = (s.layer.windowLevel, s.isPaused, s.maxPerformance, s.christmasFrame)
        WindowTracker.shared.isActive = !paused
        for window in overlays {
            window.level = level
            window.metalView.preferredFramesPerSecond = maxPerformance ? window.displayScreen.maximumFramesPerSecond : 30
            window.metalView.isPaused = paused
            if paused { window.orderOut(nil) } else { window.orderFrontRegardless() }
        }
        for window in frames {
            if paused || !showFrame { window.orderOut(nil) } else { window.orderFrontRegardless() }
        }
    }
}
