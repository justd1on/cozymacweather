import AppKit

/// Menu bar agent entry point. Plain AppKit (no SwiftUI `App`), so `cozymacweather://` links reliably reach
/// `AppDelegate.application(_:open:)` — including the one that cold-launches the app.
@main
enum CozyMacWeatherApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot-dashboard"), i + 1 < CommandLine.arguments.count {
            snapshotDashboard(to: CommandLine.arguments[i + 1], pro: CommandLine.arguments.contains("--pro"))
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

/// Dev aid: renders the dashboard (light + dark) to a PNG without showing anything on screen.
@MainActor
private func snapshotDashboard(to path: String, pro: Bool) {
    let license = LicenseManager.shared
    let previous = license.debugOverride
    license.debugOverride = pro
    defer { license.debugOverride = previous }

    let images = [NSAppearance.Name.aqua, .darkAqua].map { name -> NSBitmapImageRep in
        let view = NSHostingView(rootView: MenuBarView().background(Color(nsColor: .windowBackgroundColor)))
        view.appearance = NSAppearance(named: name)
        view.frame = CGRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }
    let size = CGSize(width: images.map(\.size.width).reduce(0, +) + 20, height: images.map(\.size.height).max()!)
    let combined = NSImage(size: size, flipped: false) { _ in
        var x: CGFloat = 0
        for rep in images { rep.draw(in: CGRect(x: x, y: size.height - rep.size.height, width: rep.size.width, height: rep.size.height)); x += rep.size.width + 20 }
        return true
    }
    let tiff = combined.tiffRepresentation!
    try? NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
#endif
