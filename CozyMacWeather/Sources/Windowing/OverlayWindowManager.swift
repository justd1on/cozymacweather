import AppKit
import MetalKit

/// Transparent, click-through, borderless window covering one display.
final class OverlayWindow: NSWindow {
    let displayScreen: NSScreen
    let metalView: MTKView
    let renderer: MetalRenderer

    init(screen: NSScreen) {
        displayScreen = screen
        let frame = screen.frame
        renderer = MetalRenderer(screenFrame: frame)
        metalView = MTKView(frame: CGRect(origin: .zero, size: frame.size), device: MetalContext.shared.device)
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setFrame(frame, display: false)

        metalView.colorPixelFormat = MetalContext.pixelFormat
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.layer?.isOpaque = false
        metalView.autoResizeDrawable = false
        metalView.drawableSize = MetalRenderer.drawableSize(for: frame.size, backingScale: screen.backingScaleFactor)
        metalView.delegate = renderer
        contentView = metalView
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    // Borderless windows must be allowed to cover the menu bar area too.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Keeps exactly one overlay per connected display and applies layer / pause / frame-rate settings.
@MainActor
final class OverlayWindowManager {
    private var overlays: [OverlayWindow] = []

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
        overlays = NSScreen.screens.map(OverlayWindow.init)
        applySettings()
    }

    private func applySettings() {
        let s = WeatherSettings.shared
        let (level, paused, maxPerformance) = (s.layer.windowLevel, s.isPaused, s.maxPerformance)
        WindowTracker.shared.isActive = !paused
        for window in overlays {
            window.level = level
            window.metalView.preferredFramesPerSecond = maxPerformance ? window.displayScreen.maximumFramesPerSecond : 30
            window.metalView.isPaused = paused
            if paused { window.orderOut(nil) } else { window.orderFrontRegardless() }
        }
    }
}
