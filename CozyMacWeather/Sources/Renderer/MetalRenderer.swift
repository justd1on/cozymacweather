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
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    private init() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            fatalError("Metal is not available on this Mac")
        }
        self.device = device
        self.queue = queue

        do {
            let library = try Self.makeLibrary(device)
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
    /// The display this renderer covers, in AppKit global coordinates.
    let screenFrame: CGRect
    /// Called when the overlay should start (true) or stop (false) receiving mouse events.
    var onMouseCapture: ((Bool) -> Void)?

    private let context = MetalContext.shared
    // Ring of instance buffers so the CPU never writes into a buffer the GPU is still reading.
    private let buffers: [MTLBuffer]
    private let inFlight = DispatchSemaphore(value: framesInFlight)
    private var bufferIndex = 0
    private var capturesMouse = false
    private let startTime = CACurrentMediaTime()
    private var lastTime = CACurrentMediaTime()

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

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = Float(min(now - lastTime, 1.0 / 15))
        lastTime = now

        let settings = WeatherSettings.shared
        particles.bounds = [Float(view.bounds.width), Float(view.bounds.height)]
        let area = particles.bounds.x * particles.bounds.y / (1440 * 900)
        let mode = settings.effectiveMode
        let target = Int(Float(mode.baseParticles) * Float(settings.intensity) * area * (settings.isLowPower ? 0.5 : 1))
        let mouse = NSEvent.mouseLocation
        let cursor = SIMD2(Float(mouse.x - screenFrame.minX), Float(mouse.y - screenFrame.minY))

        particles.update(dt: dt, mode: mode, target: min(max(target, 0), Self.maxParticles),
                         wind: Float(settings.wind), cursor: cursor, plow: !toys.isInteracting,
                         screen: screenFrame, accumulate: settings.accumulation, melting: settings.melting)
        toys.update(dt: dt, now: now, cursor: cursor)

        let wantsMouse = toys.wantsMouse(at: cursor)
        if wantsMouse != capturesMouse {
            capturesMouse = wantsMouse
            onMouseCapture?(wantsMouse)
        }

        inFlight.wait()
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = context.queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            inFlight.signal()
            return
        }

        bufferIndex = (bufferIndex + 1) % Self.framesInFlight
        let buffer = buffers[bufferIndex]
        let out = buffer.contents().bindMemory(to: Instance.self, capacity: Self.maxInstances)
        // Back to front: drifts, toys, falling weather and debris.
        var count = particles.bins.write(into: out, capacity: Self.maxInstances)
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
        commands.addCompletedHandler { _ in semaphore.signal() }
        commands.commit()
    }
}
