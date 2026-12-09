import AppKit
import Metal
import MetalKit
import QuartzCore
import simd

/// Santa lands in the snow and it bursts out of that very spot: lumps fly, a billowing wave of snow swells until the
/// whole screen is buried white, then a big snowplow drives across and scrapes it away one layer at a time, from the
/// top down, back and forth, pushing a churning heap in front of its blade.
///
/// Drawn by one full-screen shader (`blastFragment`) in its own see-through window above everything, on its own
/// display clock: every frame is computed for the moment it will be on screen, so the motion is perfectly even.
/// The window exists only while it plays.
@MainActor
final class SnowBlast: NSObject, CAMetalDisplayLinkDelegate {
    /// Must match `BlastUniforms` in Shaders.metal.
    struct Uniforms {
        var view: SIMD2<Float>
        var origin: SIMD2<Float>
        var scale: Float
        var time: Float
        var reach: Float
        var level0: Float
        var level1: Float
        var blade: Float
        var dir: Float
        var plow: Float
        var heap: Float
        var wheel: Float
        var alpha: Float
        var clumps: UInt32
    }

    private struct Clump { let dir: SIMD2<Float>, speed: Float, delay: Float, radius: Float }

    private let screen: NSScreen
    private var window: SnowBlastWindow?
    private var link: CAMetalDisplayLink?
    private var start: CFTimeInterval?
    private var origin: SIMD2<Float> = .zero
    private var clumps: [Clump] = []
    private var lastPass = -1
    private let size: SIMD2<Float>

    // The timeline (seconds from the landing).
    /// The burst has covered everything by then; the plow drives in.
    static let fill: Float = 1.7
    private var bands: Int { max(3, min(6, Int((size.y / 165).rounded()))) }
    /// Points per plow unit: its blade (22 units tall) is about one layer of snow.
    private var plowScale: Float { size.y / Float(bands) / 22 }
    /// The first cut takes the whole plow's height off the top (so it's seen whole); the rest is in even layers.
    private func level(after k: Int) -> Float {
        let first = size.y - 41 * plowScale
        return k <= 0 ? 1e5 : k >= bands ? -8 : first * (1 - Float(k - 1) / Float(bands - 1))
    }
    private var band: Float { level(after: 1) / Float(bands - 1) }
    private var speed: Float { max(1700, size.x * 1.25) }
    private var passTime: Float { (size.x + 70 * plowScale + 40) / speed }
    /// How long the whole thing takes.
    var duration: Float { Self.fill + Float(bands) * passTime + 0.2 }
    var isPlaying: Bool { link != nil }

    init(screen: NSScreen) {
        self.screen = screen
        size = SIMD2(Float(screen.frame.width), Float(screen.frame.height))
    }

    /// Bursts out of `p` (display points, y up); `fps`: the frame rate to run at. Returns how long it takes
    /// (nil: one is already playing, or Metal can't draw it).
    @discardableResult
    func fire(at p: SIMD2<Float>, fps: Int) -> Float? {
        guard !isPlaying, MetalContext.shared.blastPipeline != nil else { return nil }
        origin = simd_clamp(p, .zero, size)
        clumps = (0..<56).map { _ in
            let a = Float.random(in: 0...(2 * .pi))
            let h = Float.random(in: 0...1)
            return Clump(dir: simd_normalize(SIMD2(cos(a), sin(a) * 0.85 + 0.3)), speed: .random(in: 900...2800),
                         delay: .random(in: 0...0.16), radius: 7 + 28 * h * h)
        }
        start = nil
        lastPass = -1
        prepare()
        guard let window else { return nil }
        window.orderFrontRegardless()
        let link = CAMetalDisplayLink(metalLayer: window.metalLayer)
        link.delegate = self
        link.preferredFrameLatency = 1
        let top = Float(min(fps, max(screen.maximumFramesPerSecond, 30)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: top, maximum: top, preferred: top)
        link.add(to: .main, forMode: .common)
        self.link = link
        #if DEBUG
        if CommandLine.arguments.contains("--fps-log") { FileHandle.standardError.write("snow blast from \(Int(p.x)),\(Int(p.y)) for \(duration) s\n".data(using: .utf8)!) }
        #endif
        Sound.play(.land, volume: 1)
        Sound.play(.snowCrunch, volume: 1)
        Sound.play(.whoosh, volume: 0.8)
        return duration
    }

    /// The plow's picture (beacon lit / dim), drawn at exactly the size it drives at.
    private var plowTextures: (MTLTexture, MTLTexture)?

    /// Makes the window and the plow's pictures ahead of time (hidden), so the first blast starts at once.
    func prepare() {
        if window == nil { window = SnowBlastWindow(screen: screen) }
        guard plowTextures == nil, let window else { return }
        let scale = CGFloat(window.metalLayer.drawableSize.width) / CGFloat(size.x)
        let pixels = Int((CGFloat(plowScale) * 40 * scale).rounded())
        let loader = MTKTextureLoader(device: MetalContext.shared.device)
        let options: [MTKTextureLoader.Option: Any] = [.SRGB: false, .textureUsage: MTLTextureUsage.shaderRead.rawValue]
        guard let lit = PlowArt.image(pixels: pixels, lit: true, outline: 1.4 * scale),
              let dim = PlowArt.image(pixels: pixels, lit: false, outline: 1.4 * scale),
              let a = try? loader.newTexture(cgImage: lit, options: options),
              let b = try? loader.newTexture(cgImage: dim, options: options) else { return }
        plowTextures = (a, b)
    }

    func stop() {
        link?.invalidate()
        link = nil
        window?.orderOut(nil)
    }

    nonisolated func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        MainActor.assumeIsolated { render(update.drawable, at: update.targetPresentationTimestamp) }
    }

    private func render(_ drawable: CAMetalDrawable, at time: CFTimeInterval) {
        guard let window, let pipeline = MetalContext.shared.blastPipeline else { stop(); return }
        let start = self.start ?? time
        self.start = start
        let t = Float(time - start)
        guard t < duration else { stop(); return }

        guard let commands = MetalContext.shared.queue.makeCommandBuffer() else { return }
        encode(t, into: drawable.texture, commands: commands, pipeline: pipeline)
        commands.present(drawable)
        commands.commit()
    }

    private func encode(_ t: Float, into texture: MTLTexture, commands: MTLCommandBuffer, pipeline: MTLRenderPipelineState) {
        var u = state(at: t)
        u.scale = Float(texture.width) / size.x
        var lumps = flying(at: t, u)
        u.clumps = UInt32(lumps.count)
        if lumps.isEmpty { lumps = [.zero] }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(lumps, length: MemoryLayout<SIMD4<Float>>.stride * lumps.count, index: 1)
        encoder.setFragmentTexture(plowTextures?.0, index: 0)
        encoder.setFragmentTexture(plowTextures?.1, index: 1)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
    }

    #if DEBUG
    /// Dev aid: `--capture-blast <folder> <x> <y>` — frames of a blast from (x, y) as PNGs (premultiplied, see-through).
    func capture(from p: SIMD2<Float>, to folder: String, times: [Float]) {
        guard let pipeline = MetalContext.shared.blastPipeline else { print("no blast pipeline"); return }
        prepare()
        origin = p
        _ = { [self] in clumps = (0..<56).map { _ in
            let a = Float.random(in: 0...(2 * .pi)), h = Float.random(in: 0...1)
            return Clump(dir: simd_normalize(SIMD2(cos(a), sin(a) * 0.85 + 0.3)), speed: .random(in: 900...2800),
                         delay: .random(in: 0...0.16), radius: 7 + 28 * h * h) } }()
        let px = MetalRenderer.drawableSize(for: screen.frame.size, backingScale: screen.backingScaleFactor)
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: MetalContext.pixelFormat, width: Int(px.width), height: Int(px.height), mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .shared
        guard let texture = MetalContext.shared.device.makeTexture(descriptor: desc) else { return }
        for t in times {
            guard let commands = MetalContext.shared.queue.makeCommandBuffer() else { return }
            encode(t, into: texture, commands: commands, pipeline: pipeline)
            commands.commit()
            commands.waitUntilCompleted()
            let w = texture.width, h = texture.height
            var bytes = [UInt8](repeating: 0, count: w * h * 4)
            texture.getBytes(&bytes, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            let ctx = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
            let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + String(format: "/blast_%05.2f.png", t)))
        }
        print("blast duration \(duration)")
    }
    #endif

    /// Where everything is `t` seconds after the landing.
    private func state(at t: Float) -> Uniforms {
        let corners: [SIMD2<Float>] = [.zero, [size.x, 0], [0, size.y], size]
        let far = corners.map { simd_distance($0, origin) }.max() ?? size.x
        var u = Uniforms(view: size, origin: origin, scale: 2, time: t, reach: far * 1.3 + 60, level0: 1e5, level1: 1e5,
                         blade: -1e5, dir: 1, plow: 0, heap: 0, wheel: 0, alpha: 1, clumps: 0)
        guard t >= Self.fill else { return u }
        let s = plowScale
        let along = (t - Self.fill) / passTime
        let k = min(Int(along), bands - 1)
        let f = min(along - Float(k), 1)
        if k != lastPass { lastPass = k; Sound.play(.swoosh, volume: 0.35) }
        let dir: Float = k % 2 == 0 ? 1 : -1
        let from: Float = dir > 0 ? -12 : size.x + 12
        let to: Float = dir > 0 ? size.x + 70 * s + 28 : -(70 * s + 28)
        u.dir = dir
        u.blade = from + (to - from) * f
        u.plow = s
        u.level0 = level(after: k)
        u.level1 = level(after: k + 1)
        let travelled = abs(u.blade - from)
        u.heap = band * 0.6 * min(travelled / (size.x * 0.35), 1)
        u.wheel = travelled / (6.5 * s)
        return u
    }

    /// The lumps in the air: the burst's (first second and a half) and those tumbling off the plow's heap.
    private func flying(at t: Float, _ u: Uniforms) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        if t < 1.45 {
            let fade = 1 - smoothstep(1.0, 1.45, t)
            for c in clumps {
                let tau = t - c.delay
                guard tau > 0 else { continue }
                let drag: Float = 1.3
                let p = origin + c.dir * (c.speed * (1 - exp(-drag * tau)) / drag) - SIMD2(0, 450 * tau * tau)
                out.append(SIMD4(p.x, p.y, c.radius * min(1, 0.35 + tau * 5), fade))
            }
        }
        if u.plow > 0, u.level0 < size.y + 40, u.heap > band * 0.15 {
            let s = u.plow, passT = t - Self.fill
            for i in 0..<12 {
                let h = { (k: Float) in fract(sin(Float(i) * 12.9898 + k * 78.233) * 43758.547) }
                let phase = fract(passT * 1.7 + Float(i) / 12 + h(1))
                let tau = phase * 0.6
                let from = SIMD2(u.blade + u.dir * 26 * s * (0.1 + 0.5 * h(2)), u.level0 + u.heap * (0.7 + 0.3 * h(3)))
                let v = SIMD2(u.dir * (180 + 380 * h(4)), 160 + 300 * h(5))
                let p = from + v * tau - SIMD2(0, 750 * tau * tau)
                let a = smoothstep(0, 0.08, phase) * (1 - smoothstep(0.75, 1, phase))
                out.append(SIMD4(p.x, p.y, (3 + 6 * h(6)) * s / 7, a))
            }
        }
        return out
    }
}

private func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

private func fract(_ x: Float) -> Float { x - floor(x) }

/// The see-through window the blast is drawn in: above everything (the Dock and the menu bar too), never clickable.
final class SnowBlastWindow: ClickThroughWindow {
    let metalLayer = CAMetalLayer()

    override init(screen: NSScreen) {
        super.init(screen: screen)
        level = .popUpMenu
        metalLayer.device = MetalContext.shared.device
        metalLayer.pixelFormat = MetalContext.pixelFormat
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        metalLayer.maximumDrawableCount = 3
        metalLayer.contentsScale = screen.backingScaleFactor
        metalLayer.drawableSize = MetalRenderer.drawableSize(for: screen.frame.size, backingScale: screen.backingScaleFactor)
        let view = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        view.layer = metalLayer
        view.wantsLayer = true
        metalLayer.frame = view.bounds
        contentView = view
    }
}
