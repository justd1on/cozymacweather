import AppKit
import QuartzCore

// While a window fills the screen (the desktop is out of sight), the Christmas theme dresses what's left around
// it: behind every window (over the wallpaper) a festive red background with candy canes, presents and little trees
// slides in — the top half down from above, the bottom half up from below — and a gold frame, a little bigger than
// the window, sits right behind it, so a gold rim shows all round the window. Layers, bottom to top: wallpaper →
// red background → gold frame → the window. The menu bar and the Dock show it through their glass. Back on the
// desktop it slides away again. Drawn once (a tiled picture): it costs nothing while it's up.

@MainActor
final class ScreenBars {
    private var backdrops: [String: Backdrop] = [:]
    private(set) var shown = false

    /// `frames`: per display, the window filling it (AppKit global coordinates).
    func show(_ on: Bool, theme: Theme?, frames: [String: CGRect] = [:]) {
        if on {
            for screen in NSScreen.screens {
                guard let frame = frames[screen.localizedName] else { backdrops[screen.localizedName]?.hide(); continue }
                let backdrop = backdrops[screen.localizedName] ?? {
                    let b = Backdrop(screen: screen)
                    backdrops[screen.localizedName] = b
                    return b
                }()
                backdrop.show(around: frame, theme: theme)
            }
        } else {
            backdrops.values.forEach { $0.hide() }
        }
        shown = on
    }
}

private final class Backdrop: NSPanel {
    private let topHalf = CALayer(), bottomHalf = CALayer(), rim = CAShapeLayer()
    private let screenFrame: CGRect
    private var isIn = false
    private var tiled: Theme?

    init(screen: NSScreen) {
        screenFrame = screen.frame
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Over the wallpaper and the desktop icons, under every app window.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        canHide = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        setFrame(screen.frame, display: false)

        let size = screen.frame.size
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.wantsLayer = true
        view.layer?.masksToBounds = true
        for (half, y) in [(bottomHalf, CGFloat(0)), (topHalf, size.height / 2)] {
            half.frame = CGRect(x: 0, y: y, width: size.width, height: size.height / 2 + 1)
            view.layer?.addSublayer(half)
        }
        retile(.christmas)
        rim.fillColor = CGColor(srgbRed: 0.99, green: 0.82, blue: 0.34, alpha: 1)
        rim.strokeColor = CGColor(srgbRed: 0.72, green: 0.50, blue: 0.12, alpha: 1)
        rim.lineWidth = 1
        rim.fillRule = .evenOdd
        rim.opacity = 0
        view.layer?.addSublayer(rim)
        contentView = view
    }

    override var canBecomeKey: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// The theme's pattern (its icons over its colour).
    private func retile(_ theme: Theme?) {
        guard tiled != theme || tiled == nil, let look = (theme ?? .christmas).backdrop ?? Theme.christmas.backdrop else { return }
        tiled = theme
        let base = CGColor(srgbRed: look.base.0, green: look.base.1, blue: look.base.2, alpha: 1)
        let pattern = Self.tile(icons: look.icons, base: base).map { NSColor(patternImage: $0).cgColor } ?? base
        CATransaction.begin(); CATransaction.setDisableActions(true)
        topHalf.backgroundColor = pattern
        bottomHalf.backgroundColor = pattern
        CATransaction.commit()
    }

    /// Slides the backdrop in (if it isn't up yet) and puts the gold frame right behind the window.
    func show(around window: CGRect, theme: Theme?) {
        retile(theme)
        let local = window.offsetBy(dx: -screenFrame.minX, dy: -screenFrame.minY)
        let outset: CGFloat = 4 // a little bigger than the window: this much gold shows round it
        let r = local.insetBy(dx: -outset, dy: -outset)
        CATransaction.begin(); CATransaction.setDisableActions(true)
        // A ring, not a slab: when the window goes (closed, minimised) only red shows where it was, never a gold sheet.
        let ring = CGMutablePath()
        ring.addPath(CGPath(roundedRect: r, cornerWidth: 12 + outset, cornerHeight: 12 + outset, transform: nil))
        ring.addPath(CGPath(roundedRect: local, cornerWidth: 12, cornerHeight: 12, transform: nil))
        rim.path = ring
        CATransaction.commit()
        guard !isIn else { return }
        isIn = true
        orderFrontRegardless()
        slide(in: true)
        #if DEBUG // dev aid: `--capture-bars <dir>` saves the backdrop once it's in
        if let i = CommandLine.arguments.firstIndex(of: "--capture-bars"), i + 1 < CommandLine.arguments.count {
            let url = URL(fileURLWithPath: CommandLine.arguments[i + 1]).appendingPathComponent("backdrop.png")
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in if let self { captureWindow(self, to: url) } }
        }
        #endif
    }

    func hide() {
        guard isIn else { return }
        isIn = false
        slide(in: false) { [weak self] in if self?.isIn == false { self?.orderOut(nil) } }
    }

    /// In: the top half comes down from above the screen, the bottom half rolls up from below; then the gold frame
    /// glows in. Out: the frame goes at once and the red melts away while its halves drift apart a little — the
    /// desktop shows through smoothly (no hard line opening in the middle).
    private func slide(in coming: Bool, done: (() -> Void)? = nil) {
        let h = screenFrame.height / 2
        CATransaction.begin()
        CATransaction.setCompletionBlock { done?() }
        for (layer, away) in [(topHalf, h), (bottomHalf, -h)] {
            let out = CATransform3DMakeTranslation(0, coming ? away : away * 0.18, 0)
            let anim = CABasicAnimation(keyPath: "transform")
            anim.fromValue = coming ? out : CATransform3DIdentity
            anim.toValue = coming ? CATransform3DIdentity : out
            anim.duration = coming ? 0.6 : 0.55
            anim.timingFunction = CAMediaTimingFunction(name: coming ? .easeOut : .easeInEaseOut)
            layer.transform = coming ? CATransform3DIdentity : out
            layer.add(anim, forKey: "slide")
            let melt = CABasicAnimation(keyPath: "opacity") // in: fully there at once; out: fades
            melt.fromValue = coming ? 1 : 1
            melt.toValue = coming ? 1 : 0
            melt.duration = anim.duration
            melt.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.opacity = coming ? 1 : 0
            layer.add(melt, forKey: "melt")
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = coming ? 0 : 1
        fade.toValue = coming ? 1 : 0
        fade.beginTime = CACurrentMediaTime() + (coming ? 0.45 : 0)
        fade.duration = coming ? 0.25 : 0.15
        fade.fillMode = .backwards
        rim.opacity = coming ? 1 : 0
        rim.add(fade, forKey: "fade")
        CATransaction.commit()
    }

    /// One tile of the pattern: the theme's colour with two staggered rows of its icons and a few light dots.
    private static func tile(icons names: [String], base: CGColor) -> NSImage? {
        let icons = names.compactMap { SpriteLibrary.image($0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
        guard !icons.isEmpty else { return nil }
        let cell: CGFloat = 46, size = CGSize(width: cell * CGFloat(icons.count), height: cell * 2)
        let image = NSImage(size: size)
        image.lockFocus()
        defer { image.unlockFocus() }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return nil }
        ctx.setFillColor(base)
        ctx.fill(CGRect(origin: .zero, size: size))
        let iconHeight: CGFloat = 24
        for row in 0..<2 {
            for k in 0..<icons.count {
                let picture = icons[(k + row * 3) % icons.count]
                let w = iconHeight * CGFloat(picture.width) / CGFloat(picture.height)
                let x = CGFloat(k) * cell + (row == 1 ? cell / 2 : 0) + (cell - w) / 2
                let y = CGFloat(row) * cell + (cell - iconHeight) / 2
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: CGColor(gray: 0, alpha: 0.35))
                // The shifted row wraps round the tile's edge, so the pattern repeats seamlessly.
                for dx in [0, -size.width] { ctx.draw(picture, in: CGRect(x: x + dx, y: y, width: w, height: iconHeight)) }
                ctx.restoreGState()
            }
        }
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.45))
        for k in 0..<icons.count * 2 {
            let x = (CGFloat(k) * cell / 2 + 9).truncatingRemainder(dividingBy: size.width)
            let y = CGFloat(k % 4) * cell / 2 + 5
            ctx.fillEllipse(in: CGRect(x: x, y: y, width: 2.6, height: 2.6))
        }
        return image
    }
}
