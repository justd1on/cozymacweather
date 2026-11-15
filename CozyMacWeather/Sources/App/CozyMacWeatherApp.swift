import AppKit

/// Menu bar agent entry point. Plain AppKit (no SwiftUI `App`), so `cozymacweather://` links reliably reach
/// `AppDelegate.application(_:open:)` — including the one that cold-launches the app.
@main
enum CozyMacWeatherApp {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory) // no Dock icon; everything lives in the status item
        app.run()
    }
}
