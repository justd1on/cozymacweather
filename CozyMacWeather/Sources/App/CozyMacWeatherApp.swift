import SwiftUI

@main
struct CozyMacWeatherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    // Menu bar agent: no regular windows, everything lives in the status item popover.
    var body: some Scene {
        Settings { EmptyView() }
    }
}
