import AppKit

/// Entry point: a regular app (Dock icon, main menu) that also lives in the menu bar. Plain AppKit (no SwiftUI `App`), so `cozymacweather://` links reliably reach
/// `AppDelegate.application(_:open:)` — including the one that cold-launches the app.
@main
enum CozyMacWeatherApp {
    @MainActor
    static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--wallpaper-guard"), i + 1 < CommandLine.arguments.count,
           let pid = pid_t(CommandLine.arguments[i + 1]) {
            // Before NSApplication: once that starts, the helper counts as an app opened, and the Dock kept a second
            // icon of it among its recent apps. It needs none of that (the screens and the wallpaper work without).
            WallpaperManager.runGuardian(watching: pid)
        }
        let app = NSApplication.shared
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-puppet"), i + 1 < CommandLine.arguments.count {
            snapshotPuppets(to: CommandLine.arguments[i + 1])
            return
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1], pro: CommandLine.arguments.contains("--pro"))
            return
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.regular) // a Dock icon the user can keep in the Dock and open the app from
        app.run()
    }
}

#if DEBUG
import SwiftUI

/// Dev aid: a contact sheet of puppet poses. Row per character: the design's four frames (stand, scoop, carry,
/// throw), then the walk, the shovelling cycle and the rest.
@MainActor
private func snapshotPuppets(to path: String) {
    func poses() -> [PuppetPose] {
        [PuppetMotion.idle(1), PuppetMotion.shovelling(0.18, clock: 0), PuppetMotion.shovelling(0.6, clock: 0),
         PuppetMotion.throwing(0)]
            + [0.0, 0.25, 0.5, 0.75].map { PuppetMotion.walking(CGFloat($0), stride: 14) }
            + [{ var p = PuppetMotion.idle(1); p.blink = 1; return p }(), PuppetMotion.lookingAround(1), PuppetMotion.warmingHands(1),
               PuppetMotion.gettingUp(0.5, clock: 0), PuppetMotion.gettingUp(0.8, clock: 0)]
            + [0.0, 0.25, 0.5, 0.75].map { PuppetMotion.pushing(CGFloat($0), stride: 14) }
            + [0.0, 0.3, 0.6, 0.7, 0.84].map { PuppetMotion.shovelling(CGFloat($0), clock: 0) }
            + [PuppetMotion.waving(0.3), PuppetMotion.angry(0.3), PuppetMotion.dangling(0.4), PuppetMotion.flailing(0.4, spin: 0.6),
               PuppetMotion.lying(0.2)]
    }
    let styles: [PuppetStyle] = [.man, .woman]
    let cell = CGSize(width: 96, height: 84), columns = poses().count, scale: CGFloat = 4
    let ctx = CGContext(data: nil, width: Int(cell.width * scale) * columns, height: Int(cell.height * scale) * styles.count,
                        bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(CGColor(srgbRed: 0.35, green: 0.51, blue: 0.75, alpha: 1))
    ctx.fill(CGRect(x: 0, y: 0, width: ctx.width, height: ctx.height))
    for (row, style) in styles.enumerated() {
        for (i, pose) in poses().enumerated() {
            let layer = PuppetLayer()
            layer.bounds = CGRect(x: -36, y: -8, width: cell.width, height: cell.height)
            layer.configure(style, scale: scale)
            layer.apply(PuppetSolver.solve(pose, rig: layer.rig))
            ctx.saveGState()
            ctx.translateBy(x: CGFloat(i) * cell.width * scale, y: CGFloat(styles.count - 1 - row) * cell.height * scale)
            ctx.setFillColor(CGColor(srgbRed: 0.95, green: 0.97, blue: 1, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: cell.width * scale, height: 8 * scale)) // snowy ground line
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: 36, y: 8) // render(in:) draws the layer's own coordinates: put its origin at the feet
            layer.render(in: ctx)
            ctx.restoreGState()
        }
    }
    try? NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

/// Dev aid: writes the window server's copy of one of our own windows to a PNG (own windows need no
/// Screen Recording permission). Looked up dynamically because the API is deprecated.
@MainActor
func captureWindow(id: CGWindowID, to url: URL) {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"),
          let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, id, 1 << 0 | 1 << 3)?.takeRetainedValue() else { return }
    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
}

@MainActor
func captureWindow(_ window: NSWindow, to url: URL) {
    typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), // RTLD_DEFAULT
          let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?
            .takeRetainedValue() else { return } // including window, ignore framing, best resolution
    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: url)
}

/// Dev aid: renders the dashboard, settings, Theme Studio and the upgrade prompt to PNGs in `dir`, off screen.
@MainActor
private func snapshot(to dir: String, pro: Bool) {
    let license = LicenseManager.shared
    let previous = license.debugOverride
    license.debugOverride = pro
    defer { license.debugOverride = previous }

    func render<V: View>(_ view: V, size: CGSize, appearance: NSAppearance.Name, to name: String) {
        // A real window far off every display (borderless, so AppKit never pulls it back on screen):
        // AppKit-backed lists, forms and sliders only draw once their window is ordered in.
        let window = NSWindow(contentRect: CGRect(origin: CGPoint(x: -30000, y: -30000), size: size),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(origin: .zero, size: size)
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(1.2)) // let lists, forms and transitions settle
        captureWindow(window, to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        window.close()
    }

    for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        render(DashboardView(), size: CGSize(width: 1000, height: 700), appearance: appearance, to: "dashboard-\(suffix).png")
        DashboardState.shared.tab = .presets
        render(DashboardView(), size: CGSize(width: 1000, height: 700), appearance: appearance, to: "presets-\(suffix).png")
        DashboardState.shared.tab = .cozyTV
        render(DashboardView(), size: CGSize(width: 1000, height: 700), appearance: appearance, to: "cozytv-page-\(suffix).png")
        DashboardState.shared.tab = .themes
        render(SettingsView(), size: CGSize(width: 520, height: 620), appearance: appearance, to: "settings-\(suffix).png")
    }

    render(UpgradeView(time: 7.3), size: UpgradeView.size, appearance: .darkAqua, to: "upgrade.png")
    for theme in Theme.allCases { // the Theme Studio palette of every theme: nothing in it may be cut short
        WorldEditor.shared.debugTheme = theme
        render(WorldEditor.paletteForSnapshot, size: WorldEditor.paletteSize, appearance: .darkAqua, to: "studio-\(theme.rawValue).png")
    }
    WorldEditor.shared.debugTheme = nil
    render(WorldEditor.layersForSnapshot, size: CGSize(width: 300, height: 480), appearance: .darkAqua, to: "layers.png")
    render(CozyTV.snapshotCards, size: CGSize(width: 540, height: 520), appearance: .darkAqua, to: "cozytv.png")
}
#endif
