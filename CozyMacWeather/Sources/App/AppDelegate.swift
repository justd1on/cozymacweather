import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var dashboard: NSWindow?
    private var overlays: OverlayWindowManager!
    private var hotKeys: [EventHotKeyRef?] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlays = OverlayWindowManager()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "CozyMacWeather"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        let host = NSHostingController(rootView: MenuBarView())
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        statusItem.button?.image = AppResource.image("Sprites/app/MenuBarIcon.png", points: 18, template: true)
            ?? NSImage(systemSymbolName: "cloud.snow.fill", accessibilityDescription: nil)
        statusItem.button?.setAccessibilityLabel("CozyMacWeather")
        track { [weak self] in
            self?.statusItem.button?.appearsDisabled = WeatherSettings.shared.isPaused // dimmed while paused
        }
        registerHotKeys()
        observeSystem()

        // The menu bar icon can be hidden behind the notch on a crowded menu bar, so always greet with the dashboard.
        showDashboard()
    }

    /// Launching the app again (Finder, Spotlight, Launchpad) while it already runs brings the dashboard back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showDashboard()
        return false
    }

    private enum PauseReason { case displaySleep, screenLocked, sessionInactive }
    private var pauseReasons: Set<PauseReason> = [] {
        didSet { WeatherSettings.shared.isSystemPaused = !pauseReasons.isEmpty }
    }

    /// Stops rendering entirely while nobody can see it, and throttles in Low Power Mode.
    private func observeSystem() {
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ body: @escaping @MainActor () -> Void) {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated(body) }
        }
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        on(workspace, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.pauseReasons.insert(.displaySleep) }
        on(workspace, NSWorkspace.screensDidWakeNotification) { [weak self] in self?.pauseReasons.remove(.displaySleep) }
        on(workspace, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.pauseReasons.insert(.sessionInactive) }
        on(workspace, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in self?.pauseReasons.remove(.sessionInactive) }
        on(distributed, Notification.Name("com.apple.screenIsLocked")) { [weak self] in self?.pauseReasons.insert(.screenLocked) }
        on(distributed, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] in self?.pauseReasons.remove(.screenLocked) }
        on(.default, .NSProcessInfoPowerStateDidChange) {
            WeatherSettings.shared.isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
    }

    /// `cozymacweather://activate?key=…` from the post-checkout page.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where LicenseManager.shared.handle(url) {
            showDashboard() // shows the freshly unlocked state
        }
    }

    // MARK: Popover & dashboard

    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let button = statusItem.button {
            NSApp.activate()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    /// The same controls as the popover, in a normal window that doesn't depend on the menu bar icon being visible.
    func showDashboard() {
        popover.performClose(nil)
        let window = dashboard ?? {
            let host = NSHostingController(rootView: MenuBarView())
            host.sizingOptions = .preferredContentSize
            let window = NSWindow(contentViewController: host)
            window.title = "CozyMacWeather"
            window.styleMask = [.titled, .closable, .miniaturizable]
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.center()
            dashboard = window
            return window
        }()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func toggleDashboard() {
        if let dashboard, dashboard.isVisible, NSApp.isActive { dashboard.close() } else { showDashboard() }
    }

    // MARK: Global hotkeys

    /// ⌃⌥⌘L toggles pause, ⌃⌥⌘W toggles the dashboard. Carbon hotkeys work without Accessibility permission.
    private func registerHotKeys() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if id.id == 1 {
                        WeatherSettings.shared.isPaused.toggle()
                    } else {
                        (NSApp.delegate as? AppDelegate)?.toggleDashboard()
                    }
                }
            }
            return noErr
        }, 1, &spec, nil, nil)

        for (number, key) in [(UInt32(1), kVK_ANSI_L), (2, kVK_ANSI_W)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey | cmdKey),
                                EventHotKeyID(signature: OSType(0x434D_5745), id: number), // 'CMWE'
                                GetApplicationEventTarget(), 0, &ref)
            hotKeys.append(ref)
        }
    }
}
