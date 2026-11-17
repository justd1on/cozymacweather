import AppKit

/// Menu bar agent entry point. Plain AppKit (no SwiftUI `App`), so `cozymacweather://` links reliably reach
/// `AppDelegate.application(_:open:)` — including the one that cold-launches the app.
@main
enum CozyMacWeatherApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            snapshot(to: CommandLine.arguments[i + 1], pro: CommandLine.arguments.contains("--pro"))
            return
        }
        #endif
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // no Dock icon; everything lives in the status item
        app.run()
    }
}

#if DEBUG
import SwiftUI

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
        // The window server's copy of our own window (no Screen Recording permission needed for own windows).
        // Looked up dynamically because the API is deprecated, and this is only a dev aid.
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        if let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), // RTLD_DEFAULT
           let image = unsafeBitCast(symbol, to: Capture.self)(.null, 1 << 3, UInt32(window.windowNumber), 1 << 0 | 1 << 3)?
            .takeRetainedValue() { // including window, ignore framing, best resolution
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: dir).appendingPathComponent(name))
        }
        window.close()
    }

    for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        render(DashboardView(), size: CGSize(width: 1000, height: 700), appearance: appearance, to: "dashboard-\(suffix).png")
        render(SettingsView(), size: CGSize(width: 520, height: 620), appearance: appearance, to: "settings-\(suffix).png")
    }
    for theme in [Theme.rain, .christmas] {
        let model = StudioModel(theme: theme)
        if theme == .christmas, let item = theme.decorationItems.first { model.add(item) }
        render(StudioView(model: model), size: CGSize(width: 1200, height: 780), appearance: .darkAqua, to: "studio-\(theme.rawValue).png")
    }
    render(UpgradeView(time: 7.3), size: UpgradeView.size, appearance: .darkAqua, to: "upgrade.png")
}
#endif
