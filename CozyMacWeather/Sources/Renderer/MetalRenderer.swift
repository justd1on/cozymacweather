import AppKit
import MetalKit
import QuartzCore

/// Must match `Uniforms` in Shaders.metal.
struct Uniforms {
    var viewSize: SIMD2<Float>
    var time: Float
    var mode: UInt32
}

/// Device, queue and pipeline shared by every overlay.
final class MetalContext {
    static let shared = MetalContext()
    let device: MTLDevice
    let queue: MTLCommandQueue
    let pipeline: MTLRenderPipelineState
    let library: MTLLibrary
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    private init() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            fatalError("Metal is not available on this Mac")
        }
        self.device = device
        self.queue = queue

        do {
            let library = try Self.makeLibrary(device)
            self.library = library
            let desc = MTLRenderPipelineDescriptor()
            desc.vertexFunction = library.makeFunction(name: "particleVertex")
            desc.fragmentFunction = library.makeFunction(name: "particleFragment")
            let color = desc.colorAttachments[0]!
            color.pixelFormat = Self.pixelFormat
            color.isBlendingEnabled = true // premultiplied alpha
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            pipeline = try device.makeRenderPipelineState(descriptor: desc)
        } catch {
            fatalError("Failed to build Metal pipeline: \(error)")
        }
        prepareBlast()
    }

    /// Santa's snow blast: one full-screen pass (premultiplied alpha, like the weather). Compiled in the background
    /// at launch, so the moment he lands never waits for it.
    private(set) var blastPipeline: MTLRenderPipelineState?

    private func prepareBlast() {
        let desc = MTLRenderPipelineDescriptor()
        desc.vertexFunction = library.makeFunction(name: "blastVertex")
        desc.fragmentFunction = library.makeFunction(name: "blastFragment")
        let color = desc.colorAttachments[0]!
        color.pixelFormat = Self.pixelFormat
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        device.makeRenderPipelineState(descriptor: desc) { state, _ in
            DispatchQueue.main.async { MetalContext.shared.blastPipeline = state }
        }
    }

    /// Packaged app: precompiled default.metallib or Shaders.metal in Contents/Resources (see scripts/build-app.sh).
    /// `swift run`: the source from SwiftPM's resource bundle. Source is compiled at runtime, so builds never need a metallib.
    private static func makeLibrary(_ device: MTLDevice) throws -> MTLLibrary {
        if Bundle.main.url(forResource: "default", withExtension: "metallib") != nil, let library = device.makeDefaultLibrary() {
            return library
        }
        guard let url = Bundle.main.url(forResource: "Shaders", withExtension: "metal")
                ?? Bundle.module.url(forResource: "Shaders", withExtension: "metal") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
    }
}

/// Simulates and draws one display's weather, drifts and toys in a single instanced draw call.
@MainActor
final class MetalRenderer: NSObject, MTKViewDelegate {
    static let maxParticles = 10_000
    /// Weather particles + debris + one instance per drift bin + toys.
    static let maxInstances = 16_384
    static let maxPixels: CGFloat = 1920 * 1080
    private static let framesInFlight = 3

    let particles: ParticleSystem
    let toys: DesktopToysEngine
    let characters: CharacterEngine
    /// The display this renderer covers, in AppKit global coordinates.
    let screenFrame: CGRect
    /// Called when the overlay should start (true) or stop (false) receiving mouse events.
    var onMouseCapture: ((Bool) -> Void)?
    /// The characters layer takes the mouse only while the pointer is over one of them.
    var onCharacterCapture: ((Bool) -> Void)?
    /// Called every frame with the characters to show and the snow splats on the screen glass.
    var onCharacters: (([ActorSprite], [ActorSprite], [PuppetFrame]) -> Void)?
    /// The New Year countdown / greeting to show big on the screen (called when it changes).
    var onBanner: ((String?) -> Void)?
    private var shownBanner: String?
    private var capturesCharacterMouse = false

    private let context = MetalContext.shared
    // Ring of instance buffers so the CPU never writes into a buffer the GPU is still reading.
    private let buffers: [MTLBuffer]
    private let inFlight = DispatchSemaphore(value: framesInFlight)
    private var bufferIndex = 0
    private var capturesMouse = false
    private let startTime = CACurrentMediaTime()
    private var lastTime = CACurrentMediaTime()
    private var lastTheme: Theme?

    init(screen: NSScreen) {
        let frame = screen.frame
        screenFrame = frame
        let bounds = SIMD2(Float(frame.width), Float(frame.height))
        particles = ParticleSystem(bounds: bounds)

        // Cable car anchor: centre of the notch if there is one, else the top centre, just below the menu bar.
        var notchX = frame.width / 2
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notchX = (left.width + frame.width - right.width) / 2
        }
        let menuBar = frame.maxY - screen.visibleFrame.maxY
        toys = DesktopToysEngine(particles: particles, bounds: bounds,
                                 anchor: [Float(notchX), Float(frame.height - menuBar)],
                                 isPrimary: screen == NSScreen.screens.first)
        characters = CharacterEngine(particles: particles, bounds: bounds, isPrimary: screen == NSScreen.screens.first,
                                     screenName: screen.localizedName)

        if screen == NSScreen.screens.first { // one display plays the fireworks' sounds
            particles.fireworks.onSound = { effect, volume in MainActor.assumeIsolated { Sound.play(effect, volume: volume, minGap: 0.04) } }
        }

        let length = MemoryLayout<Instance>.stride * Self.maxInstances
        buffers = (0..<Self.framesInFlight).map { _ in
            MetalContext.shared.device.makeBuffer(length: length, options: .storageModeShared)!
        }
    }

    /// Caps the drawable at ~2.07 MP so Retina displays don't multiply GPU cost.
    static func drawableSize(for size: CGSize, backingScale: CGFloat) -> CGSize {
        let scale = min(backingScale, sqrt(maxPixels / max(size.width * size.height, 1)))
        return CGSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    private var charactersTime = CACurrentMediaTime()
    #if DEBUG
    static let launch = CACurrentMediaTime()
    #endif

    /// The characters live in their own layer above app windows and run on their own clock, so they keep going
    /// even while macOS stops drawing the weather because maximised windows hide it.
    /// When the frame being made will be on screen (the display's clock); nil: now.
    var frameTime: CFTimeInterval?

    func tickCharacters(at time: CFTimeInterval? = nil) {
        let now = time ?? CACurrentMediaTime()
        let dt = Float(min(now - charactersTime, 1.0 / 15))
        charactersTime = now
        particles.bins.sync(screen: screenFrame, at: now)
        let mouse = NSEvent.mouseLocation
        let cursor = SIMD2(Float(mouse.x - screenFrame.minX), Float(mouse.y - screenFrame.minY))
        characters.update(dt: dt, now: now, cursor: cursor)
        onCharacters?(characters.sprites, characters.glassSprites, characters.puppets)
        let overCharacter = characters.wantsMouse(at: cursor)
        if overCharacter != capturesCharacterMouse {
            capturesCharacterMouse = overCharacter
            onCharacterCapture?(overCharacter)
        }
        if particles.bins.released.count > 3000 { particles.bins.released.removeFirst(1000) } // thrown snow waits for the weather
    }

    #if DEBUG
    nonisolated(unsafe) static var gpuTime: CFTimeInterval = 0
    nonisolated(unsafe) static var drawableWait: CFTimeInterval = 0
    #endif

    func draw(in view: MTKView) {
        render(size: view.bounds.size, visible: view.window?.occlusionState.contains(.visible) ?? false) { view.currentDrawable }
    }

    /// One frame: the weather moves on to `frameTime` and is drawn into the drawable `next` gives (the display
    /// clock hands one over ready, so nothing waits for it).
    func render(size: CGSize, visible: Bool, drawable next: () -> CAMetalDrawable?) {
        let now = frameTime ?? CACurrentMediaTime()
        let dt = Float(min(now - lastTime, 1.0 / 15))
        lastTime = now

        let settings = WeatherSettings.shared
        particles.bounds = [Float(size.width), Float(size.height)]
        let area = particles.bounds.x * particles.bounds.y / (1440 * 900)
        let mode = settings.effectiveMode
        let target = Int(Float(mode.baseParticles) * Float(settings.intensity) * area * (settings.isLowPower ? 0.5 : 1))
        let mouse = NSEvent.mouseLocation
        var cursor = SIMD2(Float(mouse.x - screenFrame.minX), Float(mouse.y - screenFrame.minY))
        #if DEBUG // dev aid: `--sweep-test <seconds>` sweeps a pretend pointer along the Dock top from then, for 2 s
        if let i = CommandLine.arguments.firstIndex(of: "--sweep-test"), i + 1 < CommandLine.arguments.count,
           let at = Double(CommandLine.arguments[i + 1]),
           let dock = CommandLine.arguments.contains("--sweep-widget")
               ? particles.bins.surfaces.filter({ if case .window = $0.key { return $0.value.present } else { return false } })
                   .min(by: { $0.value.width < $1.value.width })?.value
               : particles.bins.surfaces[.dock] {
            let t = Float(now - Self.launch - at)
            let speed = CommandLine.arguments.firstIndex(of: "--sweep-speed").flatMap { Float(CommandLine.arguments[$0 + 1]) } ?? 300
            let from: Float = CommandLine.arguments.contains("--sweep-widget") ? 20 : 120
            let span: Float = dock.width + 30 - from // off the far end, over the rounded corner
            if t > 0, t < span / speed { cursor = [dock.origin.x + from + speed * t, dock.origin.y + 4] }
        }
        #endif

        if settings.effectiveTheme != lastTheme { // a new theme starts clean: no snow left from Christmas
            if lastTheme != nil { particles.clearAll(); toys.meltSnow() }
            lastTheme = settings.effectiveTheme
        }
        particles.fireworksOn = settings.effectiveTheme == .newYear
        particles.update(dt: dt, mode: mode, target: min(max(target, 0), Self.maxParticles),
                         wind: Float(settings.wind), cursor: cursor, plow: !toys.isInteracting,
                         screen: screenFrame, accumulate: settings.accumulation, melting: settings.melting)
        toys.update(dt: dt, now: now, cursor: cursor)

        if particles.fireworks.banner != shownBanner {
            shownBanner = particles.fireworks.banner
            onBanner?(shownBanner)
        }

        // Characters come first: over Santa's legs in the chimney (or anyone standing in the snow) the click is
        // theirs, not the snow's — unless a toy or a lump of snow is already being dragged.
        let wantsMouse = toys.wantsMouse(at: cursor) && (toys.isBusy || !characters.wantsMouse(at: cursor))
        if wantsMouse != capturesMouse {
            capturesMouse = wantsMouse
            onMouseCapture?(wantsMouse)
        }

        // Never wait for a drawable of a covered window (it may not come for a second; see OverlayWindow.refreshPause).
        guard visible else { return }
        guard inFlight.wait(timeout: .now()) == .success else { return } // GPU still busy: skip, don't block
        #if DEBUG
        let waitStart = CACurrentMediaTime()
        defer { Self.drawableWait = CACurrentMediaTime() - waitStart }
        #endif
        guard let drawable = next(), let commands = context.queue.makeCommandBuffer() else {
            inFlight.signal()
            return
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            inFlight.signal()
            return
        }

        bufferIndex = (bufferIndex + 1) % Self.framesInFlight
        let buffer = buffers[bufferIndex]
        let out = buffer.contents().bindMemory(to: Instance.self, capacity: Self.maxInstances)
        // Back to front: fireworks in the sky, drifts, toys, falling weather and debris.
        var count = particles.fireworks.write(into: out, at: 0, capacity: Self.maxInstances)
        count = particles.bins.write(into: out, at: count, capacity: Self.maxInstances)
        count = toys.write(into: out, at: count, capacity: Self.maxInstances)
        count = particles.write(into: out, at: count, capacity: Self.maxInstances)

        // Wrapped so Float precision stays fine for animations after days of uptime.
        var uniforms = Uniforms(viewSize: particles.bounds, time: Float(fmod(now - startTime, 10_000)),
                                mode: particles.mode.shaderID)

        if count > 0 {
            encoder.setRenderPipelineState(context.pipeline)
            encoder.setVertexBuffer(buffer, offset: 0, index: 0)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        encoder.endEncoding()
        commands.present(drawable)
        let semaphore = inFlight
        commands.addCompletedHandler { done in
            #if DEBUG
            MetalRenderer.gpuTime = done.gpuEndTime - done.gpuStartTime
            #endif
            semaphore.signal()
        }
        commands.commit()
    }
}
