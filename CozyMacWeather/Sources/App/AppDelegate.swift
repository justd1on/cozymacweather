import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var dashboard: NSWindow?
    private var upgrade: NSWindow?
    private var celebration: NSWindow?
    private var overlays: OverlayWindowManager!
    private var hotKeys: [EventHotKeyRef?] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if Bundle.main.bundleIdentifier == nil, let icon = AppResource.image("Sprites/app/AppIcon.png", points: 512) {
            NSApp.applicationIconImage = icon // unbundled `swift run`: the .app gets it from AppIcon.icns
        }
        NSApp.mainMenu = mainMenu()
        #if DEBUG
        if let i = CommandLine.arguments.firstIndex(of: "--tv-check"), i + 1 < CommandLine.arguments.count { CozyTV.check(to: CommandLine.arguments[i + 1]) }
        #endif
        UpdateChecker.shared.start() // a newer version on the website? (asks a few seconds after launch)
        overlays = OverlayWindowManager()
        WorldEditor.shared.onTestMidnight = { [weak self] in // Theme Studio's "Test Midnight": leave the editor, watch it happen
            WorldEditor.shared.finish(save: true)
            self?.overlays.startMidnightTest()
        }
        WorldEditor.shared.onGulls = { [weak self] in // Theme Studio's "Seagulls": a flock over now
            WorldEditor.shared.finish(save: true)
            self?.overlays.sendGulls()
        }
        WorldEditor.shared.onRainbow = { [weak self] in // Theme Studio's "Rainbow": the rainbow and the leprechaun now
            WorldEditor.shared.finish(save: true)
            self?.overlays.showRainbow()
        }
        WorldEditor.shared.onSpooks = { [weak self] in // Theme Studio's "Spooky": the witch and a ghost now
            WorldEditor.shared.finish(save: true)
            self?.overlays.summonSpooks()
        }
        WorldEditor.shared.onCupid = { [weak self] in // Theme Studio's "Cupid": he flies past now
            WorldEditor.shared.finish(save: true)
            self?.overlays.callCupid()
        }
        WorldEditor.shared.onEggHunt = { [weak self] in // Theme Studio's "Egg Hunt": the bunny comes now
            WorldEditor.shared.finish(save: true)
            self?.overlays.startEggHunt()
        }
        WorldEditor.shared.onSanta = { // Developer version's "Santa": he flies in now (needs a house)
            WorldEditor.shared.finish(save: true)
            CharacterEngine.summonRequested = true
        }
        WorldEditor.shared.onSummonStorm = { [weak self] in // Theme Studio's "Summon the Storm": Zeus and Poseidon now
            WorldEditor.shared.finish(save: true)
            self?.overlays.summonStorm()
        }
        CozyTV.shared.surprise = { [weak self] theme in // "With Surprises": the theme's big moment, while it's filmed
            guard let overlays = self?.overlays else { return }
            switch theme {
            case .christmas: CharacterEngine.summonRequested = true
            case .newYear: overlays.startMidnightTest()
            case .rain: overlays.summonStorm()
            case .easter: overlays.startEggHunt()
            case .valentine: overlays.callCupid()
            case .halloween: overlays.summonSpooks()
            case .stPatrick: overlays.showRainbow()
            case .summer: overlays.sendGulls()
            default: break
            }
        }
        CozyTV.shared.surpriseDone = { [weak self] theme in
            if theme == .newYear { self?.overlays.endMidnightTest() } // the gifts go, the show stops
        }
        CozyTV.shared.back = { [weak self] _ in
            DashboardState.shared.tab = .cozyTV
            self?.showDashboard()
        }
        // The theme's wallpaper is only on the desktop while a theme plays (it is given back on quit). Left over from
        // a crash or a forced quit: the user's own comes back now.
        if let theme = WeatherSettings.shared.effectiveTheme { WallpaperManager.apply(theme) }
        else if WeatherSettings.shared.changesWallpaper, !AppIdentity.otherRunning { WallpaperManager.restoreOriginal() } // (or the other version's)
        // macOS sets wallpapers per Space: a Space visited later may still show the theme's.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                let s = WeatherSettings.shared
                if s.changesWallpaper, s.effectiveTheme == nil || s.isPaused, !AppIdentity.otherRunning { WallpaperManager.restoreOriginal() }
            }
        }
        WallpaperManager.prewarmThumbnails()
        WallpaperManager.protectOnExit()
        WallpaperManager.listenForRelease()
        if AppIdentity.isDev { NSApp.dockTile.badgeLabel = "DEV" } // two of them in the Dock: tell them apart
        FolderThemer.start() // Folder Themes: the Desktop's folders follow the theme (normal ones back from a crash)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.autosaveName = "CozyMacWeather"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(statusItemClicked)

        statusItem.button?.image = AppResource.image("Sprites/app/MenuBarIcon.png", points: 18, template: true)
            ?? NSImage(systemSymbolName: "cloud.snow.fill", accessibilityDescription: nil)
        statusItem.button?.setAccessibilityLabel(AppIdentity.name)
        track { [weak self] in
            self?.statusItem.button?.appearsDisabled = WeatherSettings.shared.isPaused // dimmed while paused
        }
        track { [weak self] in
            if LicenseManager.shared.isPro { self?.upgrade?.close() } // unlocked: the offer has done its job
        }
        registerHotKeys()
        observeSystem()
        Sound.updateMusic()
        NotificationCenter.default.addObserver(forName: .santaUnlocked, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.celebrateSanta() }
        }
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
                     NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification,
                     NSWindow.didDeminiaturizeNotification, NSApplication.didUnhideNotification, NSApplication.didHideNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleShowcase() }
            }
        }

        // The menu bar icon can be hidden behind the notch on a crowded menu bar, so always greet with the dashboard,
        // and on the free tier put the Unlimited offer in front of it.
        showDashboard()
        if !LicenseManager.shared.isPro { showUpgrade() }

        #if DEBUG
        // Dev aid: `--open-preset <name> [--finish-after <s>]`: opens a saved scene in Theme Studio (the Dashboard
        // minimised, as a person would), then leaves Theme Studio without saving to play the scene.
        if let i = CommandLine.arguments.firstIndex(of: "--open-preset"), i + 1 < CommandLine.arguments.count,
           let preset = PresetStore.shared.presets.first(where: { $0.name == CommandLine.arguments[i + 1] }) {
            if CommandLine.arguments.contains("--santa-unlocked") { WeatherSettings.shared.santaUnlocked = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                self?.upgrade?.orderOut(nil)
                self?.open(preset)
                // `--demo-cannons`: two cannons on the Dock, the first aimed into the second (in memory only).
                if CommandLine.arguments.contains("--demo-cannons") {
                    let editor = WorldEditor.shared
                    let screen = NSScreen.main?.localizedName ?? ""
                    let air = CommandLine.arguments.contains("--cannons-in-air") // (above Theme Studio's palette, to see them aimed)
                    let a = WorldObject(kind: Cannon.kind, anchor: WorldAnchor(kind: air ? .free : .dock, screen: screen, x: 0.42, y: 0.42), height: 84)
                    var b = WorldObject(kind: Cannon.kind, anchor: WorldAnchor(kind: air ? .free : .dock, screen: screen, x: 0.66, y: 0.42), height: 84)
                    b.aim = 2.2; b.power = 950
                    editor.draft.world += [a, b]
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                        guard let layout = editor.layout(for: screen), let pa = layout.placed.first(where: { $0.object.id == a.id }),
                              let pb = layout.placed.first(where: { $0.object.id == b.id }),
                              let i = editor.draft.world.firstIndex(where: { $0.id == a.id }) else { return }
                        let theta = 1.05, ga = Cannon.geometry(pa), target = Cannon.geometry(pb).mouth
                        let mouth = CGPoint(x: ga.pivot.x + cos(theta) * Cannon.reach * ga.k, y: ga.pivot.y + sin(theta) * Cannon.reach * ga.k)
                        let dx = Double(target.x - mouth.x), dy = Double(target.y - mouth.y)
                        let v2 = Double(Physics.g) * dx * dx / (2 * cos(theta) * cos(theta) * (dx * tan(theta) - dy))
                        editor.draft.world[i].aim = theta
                        editor.draft.world[i].power = v2.squareRoot()
                        editor.selection = a.id
                    }
                }
                if let j = CommandLine.arguments.firstIndex(of: "--finish-after"), let s = Double(CommandLine.arguments[j + 1]) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + s) {
                        if CommandLine.arguments.contains("--demo-cannons") { // played as built (still in memory only)
                            var p = preset; p.config = WorldEditor.shared.draft
                            ThemeStore.shared.load(p)
                        }
                        WorldEditor.shared.finish(save: false)
                        if CommandLine.arguments.contains("--snow-behind") { WeatherSettings.shared.layer = .behind }
                    }
                }
                if let j = CommandLine.arguments.firstIndex(of: "--cannon-test-at"), let s = Double(CommandLine.arguments[j + 1]) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + s) { CharacterEngine.cannonTestRequested = true }
                    DispatchQueue.main.asyncAfter(deadline: .now() + s + 5) { CharacterEngine.reindeerTestRequested = true }
                }
            }
        }
        // Dev aid: `--export-xmas <dir>`: the picture of every Christmas thing in Theme Studio, and the Christmas frame.
        if let i = CommandLine.arguments.firstIndex(of: "--export-xmas"), i + 1 < CommandLine.arguments.count {
            let dir = CommandLine.arguments[i + 1]
            for item in WorldItem.christmas {
                let image = item.category == .folders ? SpriteLibrary.image(item.kind)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
                                                      : WorldArt.art(item.kind)?.image
                let name = item.kind.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
                if let image { try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
            }
            let frame = ChristmasFrameWindow(screen: NSScreen.main ?? NSScreen.screens[0])
            frame.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                captureWindow(frame, to: URL(fileURLWithPath: "\(dir)/christmas_frame.png"))
                frame.orderOut(nil)
                NSApp.terminate(nil)
            }
        }
        // Dev aid: `--capture-widgets <dir>`: each desktop widget's own window (to measure its real shape), then quits.
        if let i = CommandLine.arguments.firstIndex(of: "--capture-widgets"), i + 1 < CommandLine.arguments.count {
            let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                FileHandle.standardError.write("dock \(String(describing: WindowTracker.shared.dockFrame))\n".data(using: .utf8)!)
                for w in WindowTracker.shared.windows where w.isWidget || CommandLine.arguments.contains("--all-windows") {
                    FileHandle.standardError.write("widget \(w.id) \(w.owner) \(w.frame)\n".data(using: .utf8)!)
                    captureWindow(id: w.id, to: dir.appendingPathComponent("widget-\(w.id).png"))
                }
                NSApp.terminate(nil)
            }
        }
        // Dev aid: `--weather-series <dir> <start> <step> <count>` saves the weather layer again and again (to watch motion).
        if let i = CommandLine.arguments.firstIndex(of: "--weather-series"), i + 4 < CommandLine.arguments.count,
           let start = Double(CommandLine.arguments[i + 2]), let step = Double(CommandLine.arguments[i + 3]),
           let count = Int(CommandLine.arguments[i + 4]) {
            let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            for k in 0..<count {
                DispatchQueue.main.asyncAfter(deadline: .now() + start + step * Double(k)) { [weak self] in
                    guard let window = self?.overlays.weatherWindows.first else { return }
                    captureWindow(window, to: dir.appendingPathComponent(String(format: "s_%03d.png", k)))
                    if k == count - 1 { NSApp.terminate(nil) }
                }
            }
        }
        // Dev aid: `--list-desktop-icons` prints what Accessibility shows of the desktop, then quits.
        if CommandLine.arguments.contains("--list-desktop-icons") {
            DesktopIcons.shared.dump()
            NSApp.terminate(nil)
        }
        // Dev aid: `--capture-upgrade <png> <seconds>` opens the Unlimited offer, saves it and quits.
        if let i = CommandLine.arguments.firstIndex(of: "--capture-upgrade"), i + 2 < CommandLine.arguments.count,
           let seconds = Double(CommandLine.arguments[i + 2]) {
            let url = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            showUpgrade()
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                if let window = self.upgrade { captureWindow(window, to: url) }
                NSApp.terminate(nil)
            }
        }
        // Dev aid: `--capture-dashboard <png> <seconds>` opens the Dashboard, saves it and quits
        // (`--scrolled` scrolls the themes down first).
        if let i = CommandLine.arguments.firstIndex(of: "--capture-dashboard"), i + 2 < CommandLine.arguments.count,
           let seconds = Double(CommandLine.arguments[i + 2]) {
            let url = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            NewYearGifts.shared.loadSamples()
            showDashboard()
            if CommandLine.arguments.contains("--show-coupons") { DashboardState.shared.showCoupons = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                if let window = self.dashboard { captureWindow(window, to: url) }
                if let sheet = self.dashboard?.attachedSheet {
                    captureWindow(sheet, to: url.deletingPathExtension().appendingPathExtension("sheet.png"))
                    DashboardState.shared.showCoupons = false
                    self.dashboard?.endSheet(sheet) // an open sheet would hold up quitting
                }
                NSApp.terminate(nil)
            }
        }
        // Dev aid: `--capture-editor <dir> <seconds>` opens Theme Studio (without touching other apps' windows),
        // then saves the editing layer and the palette and quits.
        if let i = CommandLine.arguments.firstIndex(of: "--capture-editor"), i + 2 < CommandLine.arguments.count,
           let seconds = Double(CommandLine.arguments[i + 2]) {
            let dir = URL(fileURLWithPath: CommandLine.arguments[i + 1])
            WorldEditor.shared.begin(WeatherSettings.shared.theme ?? .christmas) // `-theme newYear` edits that one
            if CommandLine.arguments.contains("--demo-houses") { // the Christmas houses side by side (in memory only, never saved)
                let main = (NSScreen.main ?? NSScreen.screens[0]).localizedName
                for (k, kind) in ["house", "npcs_props/cabin_large", "npcs_props/cabin_small"].enumerated() {
                    WorldEditor.shared.draft.world.append(WorldObject(kind: kind, anchor: WorldAnchor(kind: .floor, screen: main, x: 0.25 + 0.25 * Double(k)), height: 260))
                }
            }
            WorldEditor.shared.selection = WorldEditor.shared.objects.first?.id
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
                for (n, window) in NSApp.windows.enumerated() where window.isVisible && window is NSPanel && window.level.rawValue > NSWindow.Level.floating.rawValue {
                    captureWindow(window, to: dir.appendingPathComponent("editor-\(n).png"))
                }
                if let world = self.overlays.characterWindows.first { captureWindow(world, to: dir.appendingPathComponent("editor-world.png")) }
                let main = (NSScreen.main ?? NSScreen.screens[0]).localizedName // the preset picture, without saving one
                if let png = PresetStore.thumbnail(theme: .christmas, layout: WorldEditor.shared.layouts[main]) {
                    try? png.write(to: dir.appendingPathComponent("preset-thumbnail.png"))
                }
                NSApp.terminate(nil)
            }
        }
        // Dev aid: `--capture-characters <png> <seconds>` calls Santa, then saves the characters layer and quits.
        if let i = CommandLine.arguments.firstIndex(of: "--capture-characters"), i + 2 < CommandLine.arguments.count,
           let seconds = Double(CommandLine.arguments[i + 2]) {
            let path = CommandLine.arguments[i + 1]
            CharacterEngine.summonRequested = true
            if let knock = CommandLine.arguments.firstIndex(of: "--knock-at").flatMap({ Double(CommandLine.arguments[$0 + 1]) }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + knock) { CharacterEngine.knockRequested = true }
            }
            if let at = CommandLine.arguments.firstIndex(of: "--pull-santa-at").flatMap({ Double(CommandLine.arguments[$0 + 1]) }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + at) { CharacterEngine.pullSantaRequested = true }
            }
            if let at = CommandLine.arguments.firstIndex(of: "--knock-person-at").flatMap({ Double(CommandLine.arguments[$0 + 1]) }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + at) { CharacterEngine.knockPersonRequested = true }
            }
            for (i, arg) in CommandLine.arguments.enumerated() where arg == "--hit-ice-at" && i + 1 < CommandLine.arguments.count {
                if let at = Double(CommandLine.arguments[i + 1]) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + at) { Frost.hitsRequested += 1 }
                }
            }
            if let at = CommandLine.arguments.firstIndex(of: "--lift-person-at").flatMap({ Double(CommandLine.arguments[$0 + 1]) }) {
                DispatchQueue.main.asyncAfter(deadline: .now() + at) { CharacterEngine.liftPersonRequested = true }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
                if let window = self?.overlays.characterWindows.first { captureWindow(window, to: URL(fileURLWithPath: path)) }
                // `--capture-weather <png>`: the weather and snow drifts too.
                if let j = CommandLine.arguments.firstIndex(of: "--capture-weather"), j + 1 < CommandLine.arguments.count,
                   let window = self?.overlays.weatherWindows.first {
                    captureWindow(window, to: URL(fileURLWithPath: CommandLine.arguments[j + 1]))
                }
                NSApp.terminate(nil)
            }
        }
        // Dev aid: `--crisp-test <folder>`: a few pictures shown 3x bigger, plain (as before) and sharp, then quits.
        if let i = CommandLine.arguments.firstIndex(of: "--crisp-test"), i + 1 < CommandLine.arguments.count {
            for (name, points) in [("world/house", 420.0), ("halloween/pumpkin_cute", 330.0), ("xmas/gift_red", 260.0),
                                   ("npcs_props/snowman_pot", 300.0), ("easter/egg_2", 240.0), ("summer/chair", 300.0)] {
                guard let image = SpriteLibrary.image(name)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { continue }
                let h = Int(points * 2), w = Int(Double(h) * Double(image.width) / Double(image.height))
                let plain = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
                plain.interpolationQuality = .medium // like a layer scaling its contents
                plain.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                let file = name.replacingOccurrences(of: "/", with: "_")
                for (suffix, out) in [("plain", plain.makeImage()), ("crisp", CrispArt.renderNow(image, width: w, height: h, scale: 2))] {
                    guard let out else { print("no \(suffix) for \(name)"); continue }
                    try? NSBitmapImageRep(cgImage: out).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1] + "/\(file)_\(suffix).png"))
                }
            }
            NSApp.terminate(nil)
        }
        // Dev aid: `--export-plow <folder>` writes the vector snowplow as PNGs (lit/dim, 360 px tall) and quits.
        if let i = CommandLine.arguments.firstIndex(of: "--export-plow"), i + 1 < CommandLine.arguments.count {
            for (name, lit) in [("snowplow", true), ("snowplow_0", true), ("snowplow_1", false)] {
                if let image = PlowArt.image(pixels: 360, lit: lit, outline: 3.4) {
                    try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                        .write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1] + "/\(name).png"))
                }
            }
            NSApp.terminate(nil)
        }
        // Dev aid: `--capture-blast <folder> <x> <y>` saves frames of Santa's snow blast from (x, y) and quits.
        if let i = CommandLine.arguments.firstIndex(of: "--capture-blast"), i + 3 < CommandLine.arguments.count,
           let x = Float(CommandLine.arguments[i + 2]), let y = Float(CommandLine.arguments[i + 3]) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                let times: [Float] = [0.04, 0.1, 0.2, 0.35, 0.5, 0.7, 1.0, 1.4, 1.9, 2.2, 2.5, 3.2, 3.6, 4.4, 5.6, 6.6]
                (self?.overlays.weatherWindows.first as? OverlayWindow)?.snowBlast.capture(from: [x, y], to: CommandLine.arguments[i + 1], times: times)
                NSApp.terminate(nil)
            }
        }
        #endif
    }

    /// Quitting gives the user their own wallpaper back.
    func applicationWillTerminate(_ notification: Notification) {
        WallpaperManager.restoreOnExit() // (the other version, if it plays a theme, then puts its wallpaper back up)
        FolderThemer.restoreNow() // and their normal folders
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

    // MARK: Main menu

    private func mainMenu() -> NSMenu {
        func item(_ title: String, _ action: Selector?, _ key: String = "", _ modifiers: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            return item
        }
        let app = NSMenu(title: AppIdentity.name)
        app.addItem(item("About \(AppIdentity.name)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        app.addItem(.separator())
        let settings = item("Settings…", #selector(openSettings), ",")
        settings.target = self
        app.addItem(settings)
        app.addItem(.separator())
        app.addItem(item("Hide \(AppIdentity.name)", #selector(NSApplication.hide(_:)), "h"))
        app.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        app.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item("Quit \(AppIdentity.name)", #selector(NSApplication.terminate(_:)), "q"))

        let edit = NSMenu(title: "Edit") // so ⌘C / ⌘V work in the license key field
        edit.addItem(item("Undo", Selector(("undo:")), "z"))
        edit.addItem(item("Redo", Selector(("redo:")), "z", [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))

        let window = NSMenu(title: "Window")
        window.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"))
        window.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        let dashboardItem = item("Dashboard", #selector(openDashboard), "0")
        dashboardItem.target = self
        window.addItem(.separator())
        window.addItem(dashboardItem)
        NSApp.windowsMenu = window

        let bar = NSMenu()
        for menu in [app, edit, window] {
            let top = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            top.submenu = menu
            bar.addItem(top)
        }
        return bar
    }

    @objc private func openSettings() {
        showDashboard()
        DashboardState.shared.showSettings = true
    }

    @objc private func openDashboard() { showMainWindow() }

    // MARK: Windows

    @objc private func statusItemClicked() { toggleDashboard() }

    /// The dashboard, unless Theme Studio is open on the desktop (its palette is the window then).
    func showMainWindow() {
        if WorldEditor.shared.isEditing { NSApp.activate() } else { showDashboard() }
    }

    /// The start screen with every theme.
    func showDashboard() {
        let window = dashboard ?? {
            let view = DashboardView(onOpen: { [weak self] theme in self?.open(theme) },
                                     onOpenPreset: { [weak self] preset in self?.open(preset) },
                                     onUpgrade: { [weak self] in self?.showUpgrade() },
                                     onMakeTV: { [weak self] theme in self?.makeTV(theme) })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = AppIdentity.name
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
    /// A saved scene: its theme, set up as it was saved, in Theme Studio.
    private func open(_ preset: Preset) {
        guard let theme = Theme(rawValue: preset.theme), theme.isAvailable else { return }
        guard theme.isFree || LicenseManager.shared.isPro else { showUpgrade(); return }
        ThemeStore.shared.load(preset)
        // With the backgrounds it was saved with (the painted 4K ones need Unlimited, else the cartoon ones show).
        if let raw = preset.wallpaperStyle, let style = WallpaperStyle(rawValue: raw) { WeatherSettings.shared.wallpaperStyle = style }
        open(theme, preset: preset.id) // Theme Studio saves into it from now on
    }

    private func open(_ theme: Theme, preset: UUID? = nil) {
        guard theme.isAvailable else { return }
        guard theme.isFree || LicenseManager.shared.isPro else { showUpgrade(); return }
        WorldEditor.shared.preset = preset // a theme picked on its own: saving goes to the theme only
        WorldEditor.shared.onOpenPreset = { [weak self] p in self?.open(p) }
        clearDesktop() // so the new wallpaper and weather are seen at once
        ThemeStore.shared.activate(theme)
        dashboard?.orderOut(nil)
        WorldEditor.shared.onExit = { [weak self] toDashboard in
            if toDashboard { self?.showDashboard() }
            self?.updateShowcase()
        }
        WorldEditor.shared.begin(theme) // Theme Studio: edit the world right on the desktop
        updateShowcase()
    }

    /// The Dashboard's Cozy TV: the theme goes on the desktop as its scene was saved (no Theme Studio), the desktop
    /// is cleared and the Dashboard steps aside — it would hide part of the scene — then the filming starts.
    private func makeTV(_ theme: Theme) {
        guard theme.isAvailable, !CozyTV.shared.isBusy, !WorldEditor.shared.isEditing else { return }
        guard theme.isFree || LicenseManager.shared.isPro else { showUpgrade(); return }
        let switching = WeatherSettings.shared.effectiveTheme != theme || WeatherSettings.shared.isPaused
        clearDesktop()
        if switching { ThemeStore.shared.activate(theme) }
        WeatherSettings.shared.isPaused = false
        dashboard?.orderOut(nil)
        updateShowcase()
        // The windows minimise one by one and a new wallpaper fades in: a moment before the camera rolls.
        DispatchQueue.main.asyncAfter(deadline: .now() + (switching ? 2.5 : 1.5)) { CozyTV.shared.start(theme) }
    }

    /// ⌃⌥⌘T: Theme Studio for the theme that's on (no theme: the Dashboard, to pick one).
    func openStudio(_ wanted: Theme? = nil) {
        guard !WorldEditor.shared.isEditing, !CozyTV.shared.isBusy else { return }
        let s = WeatherSettings.shared
        guard let theme = wanted ?? (s.isPaused ? nil : s.effectiveTheme) else { showDashboard(); return }
        if s.effectiveTheme != theme { open(theme); return }
        dashboard?.orderOut(nil)
        WorldEditor.shared.onOpenPreset = { [weak self] p in self?.open(p) }
        WorldEditor.shared.onExit = { [weak self] toDashboard in
            if toDashboard { self?.showDashboard() }
            self?.updateShowcase()
        }
        WorldEditor.shared.begin(theme)
        updateShowcase()
    }

    /// Minimises every window of the other apps (needs Accessibility; without it they are hidden instead, like ⌥⌘H).
    private func clearDesktop() {
        guard AXIsProcessTrusted() else { NSApp.hideOtherApplications(nil); return }
        let me = ProcessInfo.processInfo.processIdentifier
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != me && !$0.isHidden }
            .map(\.processIdentifier)
        DispatchQueue.global(qos: .userInitiated).async { // talking to other apps can take a moment each
            for pid in apps {
                let app = AXUIElementCreateApplication(pid)
                AXUIElementSetMessagingTimeout(app, 0.5) // a hung app must not hold the others up
                var value: CFTypeRef?
                guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
                      let windows = value as? [AXUIElement] else { continue }
                for window in windows { // one after another: dozens of genie animations at once stutter the whole Mac
                    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                    usleep(45_000)
                }
            }
        }
    }

    /// The easter egg: Santa was knocked into the snow and is now the user's character.
    private func celebrateSanta() {
        let view = SantaUnlockedView(
            onOpenStudio: { [weak self] in
                self?.celebration?.close()
                self?.open(.christmas)
            },
            onClose: { [weak self] in self?.celebration?.close() })
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 460, height: 430),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.contentViewController = NSHostingController(rootView: view)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.level = .floating
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        window.center()
        celebration = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private var showcaseScheduled = false

    /// One Dock click sends several window events; settle them into a single update on the next turn.
    private func scheduleShowcase() {
        guard !showcaseScheduled else { return }
        showcaseScheduled = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.showcaseScheduled = false
                self?.updateShowcase()
            }
        }
    }

    /// While CozyMacWeather is in front, lift the weather just below the backmost of our visible windows.
    private func updateShowcase() {
        let ours = [dashboard, upgrade].compactMap { $0 }.filter { $0.isVisible && !$0.isMiniaturized }
        let backmost = NSApp.orderedWindows.last { ours.contains($0) }
        overlays.showcase(below: NSApp.isActive ? backmost : nil)
    }

    private func focus(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// Menu bar icon and ⌃⌥⌘W: hide our windows (a studio draft is kept) or bring the right one back.
    func toggleDashboard() {
        let visible = [dashboard].compactMap { $0 }.filter(\.isVisible)
        if NSApp.isActive, !visible.isEmpty {
            visible.forEach { $0.orderOut(nil) }
            updateShowcase()
        } else {
            showMainWindow()
        }
    }

    /// The Unlimited offer shown at every launch on the free tier.
    func showUpgrade() {
        let window = upgrade ?? {
            let view = UpgradeView(
                onUnlock: { LicenseManager.shared.openCheckout() },
                onFamily: { LicenseManager.shared.openCheckout(family: true) },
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

    /// ⌃⌥⌘L toggles pause, ⌃⌥⌘W toggles the dashboard, ⌃⌥⌘T opens Theme Studio. Carbon hotkeys work without Accessibility permission.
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
                    } else if id.id == 3 {
                        (NSApp.delegate as? AppDelegate)?.openStudio()
                    } else {
                        (NSApp.delegate as? AppDelegate)?.toggleDashboard()
                    }
                }
            }
            return noErr
        }, 1, &spec, nil, nil)

        for (number, key) in [(UInt32(1), kVK_ANSI_L), (2, kVK_ANSI_W), (3, kVK_ANSI_T)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), UInt32(controlKey | optionKey | cmdKey),
                                EventHotKeyID(signature: OSType(0x434D_5745), id: number), // 'CMWE'
                                GetApplicationEventTarget(), 0, &ref)
            hotKeys.append(ref)
        }
    }
}
