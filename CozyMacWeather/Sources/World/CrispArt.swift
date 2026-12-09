import AppKit
import CoreImage

/// Objects stay sharp at any size, their ink outline always the same thin line.
///
/// The pictures come with their outline painted on (a dark ring round the silhouette), so scaling one up made the
/// ring thicker and everything blurrier. Each picture is looked at once: is there a painted ring, and how wide?
/// Then a distance field is made — how far in from the outside every pixel is — and for the size it's shown at,
/// the picture is resampled (Lanczos) and its silhouette cut from the scaled-up distance field (the trick behind
/// crisp game text): the cut is sharp at any size, and placed so that exactly `outline` points of the painted
/// ring remain. Nothing is redrawn — where the outline meets the lines inside, it stays the artist's. Pictures
/// without a ring (soft glows, shadows) are only resampled. Holes (a house's window) are left as they are.
///
/// The work happens off the main thread; until it's ready the layer shows the last sharp version (or the picture).
enum CrispArt {
    /// The outline's width in points, whatever the object's size.
    static let outline: CGFloat = 1.4

    // MARK: Main thread

    @MainActor private static var done: [String: CGImage] = [:]
    @MainActor private static var order: [String] = []
    @MainActor private static var latest: [ObjectIdentifier: CGImage] = [:]

    /// Shows `image` in `layer` at `size` points (`scale` pixels per point), sharp and with a thin outline.
    @MainActor
    static func apply(_ image: CGImage, to layer: CALayer, size: CGSize, scale: CGFloat) {
        let w = Int((size.width * scale).rounded()), h = Int((size.height * scale).rounded())
        let id = ObjectIdentifier(image)
        guard w >= 4, h >= 4, w <= 4096, h <= 4096 else { layer.contents = image; return }
        let key = "\(id.hashValue)-\(w)x\(h)"
        if let ready = done[key] { layer.contents = ready; return }
        layer.contents = latest[id] ?? image // meanwhile (stretched a little)
        let token = UUID().uuidString
        layer.setValue(token, forKey: "crisp")
        // While an object is being resized its size changes every frame: start once it settles a moment.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak layer] in
            guard let layer, layer.value(forKey: "crisp") as? String == token else { return }
            let box = ImageBox(image)
            queue.async {
                let result = render(box.image, width: w, height: h, scale: scale).map(ImageBox.init)
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let result else { return }
                        done[key] = result.image
                        order.append(key)
                        if order.count > 160 { done[order.removeFirst()] = nil }
                        latest[id] = result.image
                        guard layer.value(forKey: "crisp") as? String == token else { return }
                        CATransaction.begin(); CATransaction.setDisableActions(true)
                        layer.contents = result.image
                        CATransaction.commit()
                    }
                }
            }
        }
    }

    #if DEBUG
    /// Dev aid (`--crisp-test`): the sharp version, made right away.
    static func renderNow(_ image: CGImage, width: Int, height: Int, scale: CGFloat) -> CGImage? {
        queue.sync { render(image, width: width, height: height, scale: scale) }
    }
    #endif

    // MARK: Off the main thread

    private final class ImageBox: @unchecked Sendable {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    /// A picture with a painted ring, and its distance field.
    private struct Prepared {
        let picture: CIImage
        let distance: CIImage    // 0…1 = 0…`reach` pixels in from the outside (16-bit grey)
        let reach: CGFloat
        let ring: CGFloat        // how wide the painted ring is, in the picture's pixels
    }

    private static let queue = DispatchQueue(label: "cozymacweather.crisp-art", qos: .userInitiated)
    private nonisolated(unsafe) static var prepared: [ObjectIdentifier: (image: CGImage, result: Prepared?)] = [:]
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    private static func render(_ image: CGImage, width w: Int, height h: Int, scale: CGFloat) -> CGImage? {
        let id = ObjectIdentifier(image)
        if prepared[id] == nil { prepared[id] = (image, prepare(image)) }
        let rect = CGRect(x: 0, y: 0, width: w, height: h)
        let sx = CGFloat(w) / CGFloat(image.width), sy = CGFloat(h) / CGFloat(image.height)
        func resampled(_ ci: CIImage) -> CIImage {
            ci.applyingFilter("CILanczosScaleTransform", parameters: [kCIInputScaleKey: sy, kCIInputAspectRatioKey: sx / sy])
        }
        guard let p = prepared[id]?.result else { // no painted ring: just resampled sharply
            return context.createCGImage(resampled(CIImage(cgImage: image)).cropped(to: rect), from: rect, format: .RGBA8, colorSpace: srgb)
        }
        // Where to cut, in pixels in from the outside: leaves `outline` points of the ring (all of it when it's thinner).
        let cut = max(p.ring * sy - outline * scale, 0)
        let k = p.reach * sy // shown pixels per unit of the field
        let field = p.distance.clampedToExtent().samplingLinear().transformed(by: CGAffineTransform(scaleX: sx, y: sy))
        let mask = field.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: k, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 0, y: k, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: k, w: 0), "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0.5 - cut, y: 0.5 - cut, z: 0.5 - cut, w: 0),
        ]).applyingFilter("CIColorClamp").cropped(to: rect)
        let out = resampled(p.picture).cropped(to: rect)
            .applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: CIImage.empty(), kCIInputMaskImageKey: mask])
        return context.createCGImage(out, from: rect, format: .RGBA8, colorSpace: srgb)
    }

    /// Finds the painted ring (nil: there isn't a clear one) and builds the inside without it.
    private static func prepare(_ image: CGImage) -> Prepared? {
        let w = image.width, h = image.height, n = w * h
        guard n > 64, n < 9_000_000 else { return nil }
        // (The contexts own their memory: a Swift array's pointer would only be valid during the call.)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: srgb,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let data = ctx.data else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let px = data.bindMemory(to: UInt8.self, capacity: n * 4)

        // Outside: the see-through area reached from the picture's edge (enclosed holes are not outside).
        var outside = [Bool](repeating: false, count: n)
        var stack: [Int] = []
        stack.reserveCapacity(4096)
        func seed(_ i: Int) { if !outside[i], px[i * 4 + 3] < 128 { outside[i] = true; stack.append(i) } }
        for x in 0..<w { seed(x); seed((h - 1) * w + x) }
        for y in 0..<h { seed(y * w); seed(y * w + w - 1) }
        while let i = stack.popLast() {
            let x = i % w, y = i / w
            if x > 0 { seed(i - 1) }
            if x < w - 1 { seed(i + 1) }
            if y > 0 { seed(i - w) }
            if y < h - 1 { seed(i + w) }
        }
        guard outside.contains(true) else { return nil }

        // Distance in from the outside (chamfer 3-4: thirds of a pixel).
        let far: Int32 = 1 << 28
        var d = outside.map { $0 ? Int32(0) : far }
        for y in 0..<h {
            for x in 0..<w {
                let i = y * w + x
                var v = d[i]
                if x > 0 { v = min(v, d[i - 1] + 3) }
                if y > 0 {
                    v = min(v, d[i - w] + 3)
                    if x > 0 { v = min(v, d[i - w - 1] + 4) }
                    if x < w - 1 { v = min(v, d[i - w + 1] + 4) }
                }
                d[i] = v
            }
        }
        for y in stride(from: h - 1, through: 0, by: -1) {
            for x in stride(from: w - 1, through: 0, by: -1) {
                let i = y * w + x
                var v = d[i]
                if x < w - 1 { v = min(v, d[i + 1] + 3) }
                if y < h - 1 {
                    v = min(v, d[i + w] + 3)
                    if x < w - 1 { v = min(v, d[i + w + 1] + 4) }
                    if x > 0 { v = min(v, d[i + w - 1] + 4) }
                }
                d[i] = v
            }
        }

        func color(_ i: Int) -> (r: Float, g: Float, b: Float, a: Float) {
            let a = Float(px[i * 4 + 3]) / 255
            guard a > 0 else { return (0, 0, 0, 0) }
            return (Float(px[i * 4]) / 255 / a, Float(px[i * 4 + 1]) / 255 / a, Float(px[i * 4 + 2]) / 255 / a, a)
        }
        // The ink: the dark pixels just inside the edge.
        var sum: (Float, Float, Float) = (0, 0, 0), count = 0, total = 0
        for i in 0..<n where d[i] >= 3 && d[i] < 9 {
            total += 1
            let c = color(i)
            guard c.a > 0.5, 0.3 * c.r + 0.59 * c.g + 0.11 * c.b < 0.33 else { continue }
            sum.0 += c.r; sum.1 += c.g; sum.2 += c.b; count += 1
        }
        guard total > 0, Float(count) / Float(total) > 0.55 else { return nil } // no clear ring round it
        let ink = (sum.0 / Float(count), sum.1 / Float(count), sum.2 / Float(count))
        func isInk(_ i: Int) -> Bool {
            let c = color(i)
            let dr = c.r - ink.0, dg = c.g - ink.1, db = c.b - ink.2
            return c.a > 0.5 && dr * dr + dg * dg + db * db < 0.05
        }
        // How wide: the bands one pixel apart, in from the edge, while most of each is ink.
        let limit = max(min(min(w, h) / 10, 40), 3)
        var bands = [(ink: Int, all: Int)](repeating: (0, 0), count: limit + 2)
        for i in 0..<n where d[i] >= 3 {
            let k = Int(d[i] / 3)
            guard k <= limit else { continue }
            bands[k].all += 1
            if isInk(i) { bands[k].ink += 1 }
        }
        var ring = 0
        for k in 1...limit {
            guard bands[k].all > 0, Float(bands[k].ink) / Float(bands[k].all) >= 0.5 else { break }
            ring = k
        }
        guard ring >= 2, ring < limit else { return nil }

        // The distance field, up to a few pixels past the ring (16-bit: smooth when scaled up a lot).
        let reach = Float(ring + 6)
        guard let fieldCtx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 16, bytesPerRow: w * 2,
                                       space: CGColorSpaceCreateDeviceGray(),
                                       bitmapInfo: CGImageAlphaInfo.none.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
              let fieldData = fieldCtx.data else { return nil }
        let field = fieldData.bindMemory(to: UInt16.self, capacity: n)
        for i in 0..<n { field[i] = UInt16(min(Float(d[i]) / 3 / reach, 1) * 65535) }
        guard let distance = fieldCtx.makeImage() else { return nil }
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--crisp-test") {
            try? NSBitmapImageRep(cgImage: distance).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1] + "/prep_\(w)x\(h)_ring\(ring)_field.png"))
        }
        #endif
        return Prepared(picture: CIImage(cgImage: image), distance: CIImage(cgImage: distance, options: [.colorSpace: NSNull()]), reach: CGFloat(reach), ring: CGFloat(ring))
    }
}
