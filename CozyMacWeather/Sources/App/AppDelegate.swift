import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var dashboard: NSWindow?
    private var upgrade: NSWindow?
    private var overlays: OverlayWindowManager!
    private var hotKeys: [EventHotKeyRef?] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlays = OverlayWindowManager()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "CozyMacWeather"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)

        statusItem.button?.image = AppResource.image("Sprites/app/MenuBarIcon.png", points: 18, template: true)
            ?? NSImage(systemSymbolName: "cloud.snow.fill", accessibilityDescription: nil)
        statusItem.button?.setAccessibilityLabel("CozyMacWeather")
        track { [weak self] in
            self?.statusItem.button?.appearsDisabled = WeatherSettings.shared.isPaused // dimmed while paused
        }
        track { [weak self] in
            if LicenseManager.shared.isPro { self?.upgrade?.close() } // unlocked: the offer has done its job
        }
        registerHotKeys()
        observeSystem()

        // The menu bar icon can be hidden behind the notch on a crowded menu bar, so always greet with Theme Studio,
        // and on the free tier put the Unlimited offer in front of it.
        showDashboard()
        if !LicenseManager.shared.isPro { showUpgrade() }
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

    // MARK: Windows

    @objc private func statusItemClicked() { toggleDashboard() }

    /// Theme Studio, the app's main window.
    func showDashboard() {
        let window = dashboard ?? {
            let window = NSWindow(contentViewController: NSHostingController(rootView: ThemeStudioView()))
            window.title = "Theme Studio"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 900, height: 640))
            window.contentMinSize = NSSize(width: 760, height: 520)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.setFrameAutosaveName("ThemeStudio")
            if !window.setFrameUsingName("ThemeStudio") { window.center() }
            dashboard = window
            return window
        }()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The Unlimited offer shown at every launch on the free tier.
    func showUpgrade() {
        let window = upgrade ?? {
            let view = UpgradeView(
                onUnlock: { LicenseManager.shared.openCheckout() },
                onContinue: { [weak self] in self?.upgrade?.close() },
                onHaveKey: { [weak self] in
                    self?.upgrade?.close()
                    StudioNavigation.shared.page = .settings
                    self?.showDashboard()
                })
            let window = NSWindow(contentRect: CGRect(origin: .zero, size: UpgradeView.size),
                                  styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
            window.contentViewController = NSHostingController(rootView: view)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "CozyMacWeather Unlimited"
            window.isMovableByWindowBackground = true
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(red: 0.05, green: 0.07, blue: 0.16, alpha: 1)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.center()
            upgrade = window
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
