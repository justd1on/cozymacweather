import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var overlays: OverlayWindowManager!
    private var hotKey: EventHotKeyRef?

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlays = OverlayWindowManager()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover)

        let host = NSHostingController(rootView: MenuBarView())
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient

        track { [weak self] in
            let paused = WeatherSettings.shared.isPaused
            self?.statusItem.button?.image = NSImage(
                systemSymbolName: paused ? "cloud.snow" : "cloud.snow.fill",
                accessibilityDescription: "CozyMacWeather")
        }
        registerHotKey()
        observeSystem()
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
            showPopover() // shows the freshly unlocked state
        }
    }

    @objc private func togglePopover() {
        popover.isShown ? popover.performClose(nil) : showPopover()
    }

    private func showPopover() {
        guard let button = statusItem?.button else { return }
        NSApp.activate()
        if !popover.isShown { popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY) }
    }

    /// ⌃⌥⌘L toggles pause. Carbon hotkeys work system-wide without Accessibility permission.
    private func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { WeatherSettings.shared.isPaused.toggle() } }
            return noErr
        }, 1, &spec, nil, nil)

        let id = EventHotKeyID(signature: OSType(0x434D_5745), id: 1) // 'CMWE'
        RegisterEventHotKey(UInt32(kVK_ANSI_L), UInt32(controlKey | optionKey | cmdKey),
                            id, GetApplicationEventTarget(), 0, &hotKey)
    }
}
