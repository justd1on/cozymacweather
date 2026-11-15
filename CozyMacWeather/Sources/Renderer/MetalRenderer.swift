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

    /// Prefers a precompiled metallib if one was bundled, otherwise compiles the shipped source.
    private static func makeLibrary(_ device: MTLDevice) throws -> MTLLibrary {
        if let library = try? device.makeDefaultLibrary(bundle: .module) { return library }
        guard let url = Bundle.module.url(forResource: "Shaders", withExtension: "metal") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try device.makeLibrary(source: String(contentsOf: url, encoding: .utf8), options: nil)
    }
}

/// Simulates and draws one display's particles in a single instanced draw call.
@MainActor
final class MetalRenderer: NSObject, MTKViewDelegate {
    static let maxParticles = 10_000
    /// Weather particles + debris + one instance per drift bin.
    static let maxInstances = 16_384
    static let maxPixels: CGFloat = 1920 * 1080
    private static let framesInFlight = 3

    let particles: ParticleSystem
    /// The display this renderer covers, in AppKit global coordinates.
    let screenFrame: CGRect
    private let context = MetalContext.shared
    // Ring of instance buffers so the CPU never writes into a buffer the GPU is still reading.
    private let buffers: [MTLBuffer]
    private let inFlight = DispatchSemaphore(value: framesInFlight)
    private var bufferIndex = 0
    private let startTime = CACurrentMediaTime()
    private var lastTime = CACurrentMediaTime()

    init(screenFrame: CGRect) {
        self.screenFrame = screenFrame
        particles = ParticleSystem(bounds: [Float(screenFrame.width), Float(screenFrame.height)])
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
        let target = Int(Float(settings.mode.baseParticles) * Float(settings.intensity) * area)
        let mouse = NSEvent.mouseLocation
        particles.update(dt: dt, mode: settings.mode, target: min(max(target, 1), Self.maxParticles),
                         wind: Float(settings.wind),
                         cursor: [Float(mouse.x - screenFrame.minX), Float(mouse.y - screenFrame.minY)],
                         screen: screenFrame, accumulate: settings.accumulation, melting: settings.melting)

        inFlight.wait()
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = context.queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            inFlight.signal()
            return
        }

        bufferIndex = (bufferIndex + 1) % Self.framesInFlight
        let buffer = buffers[bufferIndex]
        let count = particles.write(into: buffer.contents().bindMemory(to: Instance.self, capacity: Self.maxInstances),
                                    capacity: Self.maxInstances)
        var uniforms = Uniforms(viewSize: particles.bounds, time: Float(now - startTime),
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
