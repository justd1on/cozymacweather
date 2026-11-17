import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var dashboard: NSWindow?
    private var studio: NSWindow?
    private var studioModel: StudioModel?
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

        // The menu bar icon can be hidden behind the notch on a crowded menu bar, so always greet with the dashboard,
        // and on the free tier put the Unlimited offer in front of it.
        showDashboard()
        if !LicenseManager.shared.isPro { showUpgrade() }
    }

    /// Launching the app again (Finder, Spotlight, Launchpad) while it already runs brings its window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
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
            showMainWindow() // shows the freshly unlocked state
        }
    }

    // MARK: Windows

    @objc private func statusItemClicked() { toggleDashboard() }

    /// Theme Studio while a session is open, otherwise the dashboard.
    func showMainWindow() {
        if let studio, studioModel != nil { focus(studio) } else { showDashboard() }
    }

    /// The start screen with every theme.
    func showDashboard() {
        let window = dashboard ?? {
            let view = DashboardView(onOpen: { [weak self] theme in self?.open(theme) })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "CozyMacWeather"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 1000, height: 700))
            window.contentMinSize = NSSize(width: 620, height: 480)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.setFrameAutosaveName("Dashboard")
            if !window.setFrameUsingName("Dashboard") { window.center() }
            dashboard = window
            return window
        }()
        focus(window)
    }

    /// Picking a theme puts it on the desktop (settings + wallpaper) and swaps the dashboard for Theme Studio.
    private func open(_ theme: Theme) {
        guard theme.isAvailable else { return }
        guard theme.isFree || LicenseManager.shared.isPro else { showUpgrade(); return }
        ThemeStore.shared.activate(theme)

        let model = StudioModel(theme: theme)
        studioModel = model
        let view = StudioView(model: model, onBack: { [weak self] in self?.backToDashboard() })
        let window = studio ?? {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1200, height: 780),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.contentMinSize = NSSize(width: 900, height: 600)
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.delegate = self
            window.setFrameAutosaveName("ThemeStudio")
            if !window.setFrameUsingName("ThemeStudio") { window.center() }
            studio = window
            return window
        }()
        window.title = "\(theme.title) — Theme Studio"
        window.contentViewController = NSHostingController(rootView: view)
        focus(window)
        dashboard?.orderOut(nil)
    }

    private func backToDashboard() {
        guard confirmLeavingStudio() else { return }
        studio?.orderOut(nil)
        studioModel = nil
        showDashboard()
    }

    /// Unsaved changes: Save, Don't Save or Cancel. Returns whether the studio may close.
    private func confirmLeavingStudio() -> Bool {
        guard let model = studioModel, model.isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \(model.theme.title)?"
        alert.informativeText = "Your desktop keeps its last saved setup if you don't save."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: model.save(); return true
        case .alertSecondButtonReturn: return true
        default: return false
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === studio else { return true }
        if confirmLeavingStudio() { studioModel = nil; return true }
        return false
    }

    private func focus(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Menu bar icon and ⌃⌥⌘W: hide our windows (a studio draft is kept) or bring the right one back.
    func toggleDashboard() {
        let visible = [dashboard, studio].compactMap { $0 }.filter(\.isVisible)
        if NSApp.isActive, !visible.isEmpty {
            visible.forEach { $0.orderOut(nil) }
        } else {
            showMainWindow()
        }
    }

    /// The Unlimited offer shown at every launch on the free tier.
    func showUpgrade() {
        let window = upgrade ?? {
            let view = UpgradeView(
                onUnlock: { LicenseManager.shared.openCheckout() },
                onContinue: { [weak self] in self?.upgrade?.close() },
                onHaveKey: { [weak self] in
                    self?.upgrade?.close()
                    self?.showDashboard()
                    DashboardState.shared.showSettings = true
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
