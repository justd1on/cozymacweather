import AppKit

/// The snowplow, drawn as vectors at exactly the size it's shown: sharp at any size, its ink outline always the
/// same thin line (a picture scaled up would blur and thicken it). Same frame as the old picture — 72 x 40 units,
/// origin in the middle, wheels at (-20, -13) and (10, -13), blade face at x = 34 — so placed plows, their base
/// point and the big plow of Santa's snow blast all line up.
enum PlowArt {
    private static var cache: [String: CGImage] = [:]

    static let ink = CGColor(srgbRed: 24 / 255, green: 22 / 255, blue: 40 / 255, alpha: 1)

    /// The plow `pixels` tall (beacon lit or dim); `outline`: the ink line's width in pixels.
    static func image(pixels: Int, lit: Bool = true, outline: CGFloat? = nil) -> CGImage? {
        let h = max(pixels, 8)
        let line = outline ?? max(CGFloat(h) / 40 * 0.9, 1.6).clamped(to: 1.6...4)
        let key = "\(h)-\(lit)-\(Int(line * 10))"
        if let cached = cache[key] { return cached }
        let w = Int((CGFloat(h) * 72 / 40).rounded())
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = CGFloat(h) / 40
        ctx.scaleBy(x: k, y: k)
        ctx.translateBy(x: 36, y: 20)
        draw(ctx, lit: lit, line: line / k)
        guard let image = ctx.makeImage() else { return nil }
        if cache.count > 40 { cache.removeAll() }
        cache[key] = image
        return image
    }

    // MARK: Drawing (units: 72 x 40, origin in the middle, y up)

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
    }

    private static let yellow = rgb(255, 196, 38), yellowLight = rgb(255, 222, 110), yellowDark = rgb(214, 142, 18)
    private static let orange = rgb(246, 112, 28), orangeLight = rgb(255, 160, 72), orangeDark = rgb(196, 72, 16)
    private static let steel = rgb(126, 132, 146), steelLight = rgb(186, 192, 204), steelDark = rgb(78, 82, 96)
    private static let rubber = rgb(38, 38, 46), glass = rgb(150, 204, 240), glassLight = rgb(226, 244, 255)
    private static let snow = rgb(252, 253, 255), snowShade = rgb(205, 220, 242)

    /// Fills a path with a top-to-bottom gradient, then inks its outline.
    private static func shape(_ ctx: CGContext, _ path: CGPath, top: CGColor, bottom: CGColor, line: CGFloat, stroke: Bool = true) {
        let box = path.boundingBoxOfPath
        ctx.saveGState()
        ctx.addPath(path); ctx.clip()
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [top, bottom] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: box.maxY), end: CGPoint(x: 0, y: box.minY), options: [])
        }
        ctx.restoreGState()
        if stroke { ink(ctx, path, line) }
    }

    private static func ink(_ ctx: CGContext, _ path: CGPath, _ line: CGFloat) {
        ctx.addPath(path)
        ctx.setStrokeColor(ink); ctx.setLineWidth(line); ctx.setLineJoin(.round); ctx.setLineCap(.round)
        ctx.strokePath()
    }

    private static func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
        CGPath(roundedRect: r, cornerWidth: min(radius, r.width / 2), cornerHeight: min(radius, r.height / 2), transform: nil)
    }

    private static func draw(_ ctx: CGContext, lit: Bool, line: CGFloat) {
        // Exhaust pipe behind the cab.
        shape(ctx, rounded(CGRect(x: -0.6, y: 2, width: 2.6, height: 11.5), 1.1), top: steelLight, bottom: steel, line: line)
        shape(ctx, rounded(CGRect(x: -1.2, y: 12.4, width: 3.8, height: 1.8), 0.8), top: steelDark, bottom: rubber, line: line)

        // Hydraulic arm to the blade (behind the body's nose).
        let arm = CGMutablePath()
        arm.addRoundedRect(in: CGRect(x: 15, y: -10.2, width: 13, height: 5.4), cornerWidth: 1.4, cornerHeight: 1.4)
        shape(ctx, arm, top: steelLight, bottom: steelDark, line: line)
        let piston = CGMutablePath()
        piston.move(to: CGPoint(x: 13, y: 1)); piston.addLine(to: CGPoint(x: 26, y: -3.5))
        ctx.addPath(piston); ctx.setStrokeColor(ink); ctx.setLineWidth(2.6); ctx.setLineCap(.round); ctx.strokePath()
        ctx.addPath(piston); ctx.setStrokeColor(steelLight); ctx.setLineWidth(2.6 - line * 1.6); ctx.strokePath()

        // Body: a long yellow hull, a darker band low down, mudguards over the wheels.
        let body = rounded(CGRect(x: -26, y: -11, width: 44, height: 16), 3.2)
        shape(ctx, body, top: yellowLight, bottom: yellow, line: line)
        ctx.saveGState(); ctx.addPath(body); ctx.clip()
        ctx.setFillColor(yellowDark); ctx.fill(CGRect(x: -27, y: -11.5, width: 46, height: 5))
        ctx.setFillColor(rgb(255, 255, 255, 0.35)); ctx.fill(CGRect(x: -24, y: 2.2, width: 40, height: 1.1)) // glossy line
        ctx.restoreGState()
        ink(ctx, body, line)
        for x in [CGFloat(-20), 10] {
            let guardPath = CGMutablePath()
            guardPath.addArc(center: CGPoint(x: x, y: -13), radius: 8.6, startAngle: .pi * 0.08, endAngle: .pi * 0.92, clockwise: false)
            ctx.addPath(guardPath); ctx.setStrokeColor(ink); ctx.setLineWidth(2.4 + line); ctx.setLineCap(.round); ctx.strokePath()
            ctx.addPath(guardPath); ctx.setStrokeColor(yellowDark); ctx.setLineWidth(2.4); ctx.strokePath()
        }
        // Grille and headlight on the nose.
        for k in 0..<3 {
            let y = -1.2 - CGFloat(k) * 2
            let slat = CGMutablePath(); slat.move(to: CGPoint(x: 12.2, y: y)); slat.addLine(to: CGPoint(x: 16.4, y: y))
            ctx.addPath(slat); ctx.setStrokeColor(ink); ctx.setLineWidth(line * 0.9); ctx.strokePath()
        }
        let lamp = CGPath(ellipseIn: CGRect(x: 15.2, y: 1, width: 3.4, height: 2.8), transform: nil)
        shape(ctx, lamp, top: rgb(255, 252, 220), bottom: rgb(255, 226, 140), line: line)

        // Cab: slanted windscreen, a roof with snow on it.
        let cab = CGMutablePath()
        cab.move(to: CGPoint(x: -22, y: 3.5)); cab.addLine(to: CGPoint(x: -22, y: 14.5))
        cab.addQuadCurve(to: CGPoint(x: -20, y: 16.5), control: CGPoint(x: -22, y: 16.5))
        cab.addLine(to: CGPoint(x: -8.6, y: 16.5)); cab.addLine(to: CGPoint(x: -3.6, y: 3.5)); cab.closeSubpath()
        shape(ctx, cab, top: yellowLight, bottom: yellow, line: line)
        let window = CGMutablePath()
        window.move(to: CGPoint(x: -19.4, y: 6.3)); window.addLine(to: CGPoint(x: -19.4, y: 13.2))
        window.addQuadCurve(to: CGPoint(x: -18.2, y: 14.3), control: CGPoint(x: -19.4, y: 14.3))
        window.addLine(to: CGPoint(x: -10.2, y: 14.3)); window.addLine(to: CGPoint(x: -6.6, y: 6.3)); window.closeSubpath()
        shape(ctx, window, top: glassLight, bottom: glass, line: line)
        ctx.saveGState(); ctx.addPath(window); ctx.clip() // reflections
        ctx.setFillColor(rgb(255, 255, 255, 0.75))
        for (x, w) in [(CGFloat(-17), CGFloat(1.6)), (-14.2, 0.8)] {
            let streak = CGMutablePath()
            streak.addLines(between: [CGPoint(x: x, y: 5), CGPoint(x: x + w, y: 5), CGPoint(x: x + w + 4.5, y: 15), CGPoint(x: x + 4.5, y: 15)])
            ctx.addPath(streak); ctx.fillPath()
        }
        ctx.restoreGState()
        // Snow piled on the roof.
        let cap = CGMutablePath()
        cap.move(to: CGPoint(x: -22.6, y: 16.2))
        cap.addCurve(to: CGPoint(x: -15, y: 18.8), control1: CGPoint(x: -22.4, y: 18.6), control2: CGPoint(x: -18.6, y: 19.2))
        cap.addCurve(to: CGPoint(x: -8.2, y: 16.2), control1: CGPoint(x: -11.8, y: 18.6), control2: CGPoint(x: -8.4, y: 18.4))
        cap.closeSubpath()
        shape(ctx, cap, top: snow, bottom: snowShade, line: line)

        // Beacon on the roof (lit: a warm glow round it).
        let beacon = CGPath(roundedRect: CGRect(x: -14.5, y: 17.0, width: 3.4, height: 2.3), cornerWidth: 1.5, cornerHeight: 1.2, transform: nil)
        if lit {
            ctx.saveGState()
            if let glow = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
                                     colors: [rgb(255, 170, 60, 0.55), rgb(255, 140, 40, 0)] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(glow, startCenter: CGPoint(x: -12.8, y: 18.1), startRadius: 0,
                                       endCenter: CGPoint(x: -12.8, y: 18.1), endRadius: 4.5, options: [])
            }
            ctx.restoreGState()
        }
        shape(ctx, beacon, top: lit ? rgb(255, 214, 120) : rgb(196, 96, 24), bottom: lit ? rgb(255, 128, 20) : rgb(140, 58, 10), line: line)
        shape(ctx, rounded(CGRect(x: -15.3, y: 16.3, width: 5.0, height: 1.1), 0.5), top: steelDark, bottom: rubber, line: line)

        // Blade: curved, orange, a steel edge along the bottom, a little snow caught on top.
        let blade = CGMutablePath()
        blade.move(to: CGPoint(x: 27, y: -19)); blade.addLine(to: CGPoint(x: 34.6, y: -19))
        blade.addQuadCurve(to: CGPoint(x: 34.2, y: 3.4), control: CGPoint(x: 31, y: -8))
        blade.addLine(to: CGPoint(x: 27.6, y: 3.4))
        blade.addQuadCurve(to: CGPoint(x: 27, y: -19), control: CGPoint(x: 25.4, y: -8))
        blade.closeSubpath()
        shape(ctx, blade, top: orangeLight, bottom: orange, line: line, stroke: false)
        ctx.saveGState(); ctx.addPath(blade); ctx.clip()
        ctx.setFillColor(orangeDark); ctx.fill(CGRect(x: 26, y: -8.5, width: 10, height: 1.1))
        ctx.setFillColor(orangeDark); ctx.fill(CGRect(x: 26, y: -2.5, width: 10, height: 1.1))
        if let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [steelLight, steelDark] as CFArray, locations: [0, 1]) {
            ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: -15.6), end: CGPoint(x: 0, y: -19.5), options: [])
        }
        ctx.restoreGState()
        ink(ctx, blade, line)
        let edge = CGMutablePath(); edge.move(to: CGPoint(x: 26.6, y: -15.6)); edge.addLine(to: CGPoint(x: 33.6, y: -15.6))
        ctx.addPath(edge); ctx.setStrokeColor(ink); ctx.setLineWidth(line * 0.8); ctx.strokePath()
        let bladeSnow = CGMutablePath()
        bladeSnow.move(to: CGPoint(x: 27.2, y: 3.2))
        bladeSnow.addCurve(to: CGPoint(x: 34.6, y: 3.2), control1: CGPoint(x: 28, y: 6), control2: CGPoint(x: 33.6, y: 5.6))
        bladeSnow.closeSubpath()
        shape(ctx, bladeSnow, top: snow, bottom: snowShade, line: line)

        // Wheels: tyres with tread, steel rims, bolts.
        for x in [CGFloat(-20), 10] {
            let c = CGPoint(x: x, y: -13)
            let tyre = CGPath(ellipseIn: CGRect(x: c.x - 6.6, y: c.y - 6.6, width: 13.2, height: 13.2), transform: nil)
            shape(ctx, tyre, top: rgb(64, 64, 74), bottom: rubber, line: line)
            ctx.setStrokeColor(rgb(16, 16, 22)); ctx.setLineWidth(line * 0.7)
            for i in 0..<14 { // tread notches round the rim of the tyre
                let a = CGFloat(i) / 14 * 2 * .pi
                let notch = CGMutablePath()
                notch.move(to: CGPoint(x: c.x + cos(a) * 5.1, y: c.y + sin(a) * 5.1))
                notch.addLine(to: CGPoint(x: c.x + cos(a) * 6.2, y: c.y + sin(a) * 6.2))
                ctx.addPath(notch); ctx.strokePath()
            }
            let rim = CGPath(ellipseIn: CGRect(x: c.x - 3.4, y: c.y - 3.4, width: 6.8, height: 6.8), transform: nil)
            shape(ctx, rim, top: steelLight, bottom: steel, line: line)
            ctx.setFillColor(steelDark)
            for i in 0..<5 {
                let a = CGFloat(i) / 5 * 2 * .pi + 0.3
                ctx.fillEllipse(in: CGRect(x: c.x + cos(a) * 2 - 0.45, y: c.y + sin(a) * 2 - 0.45, width: 0.9, height: 0.9))
            }
            let hub = CGPath(ellipseIn: CGRect(x: c.x - 1, y: c.y - 1, width: 2, height: 2), transform: nil)
            shape(ctx, hub, top: yellowLight, bottom: yellowDark, line: line * 0.7)
        }
    }
}

private extension CGFloat {
    func clamped(to r: ClosedRange<CGFloat>) -> CGFloat { Swift.min(Swift.max(self, r.lowerBound), r.upperBound) }
}
