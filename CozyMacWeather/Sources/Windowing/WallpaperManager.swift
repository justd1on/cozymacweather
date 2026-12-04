import AppKit

/// Sets each theme's wallpaper on every display and remembers the user's own wallpaper so it can be restored.
@MainActor
enum WallpaperManager {
    private static let originalsKey = "originalWallpapers"

    /// Wallpapers are copied here before use, so the desktop never points into the app bundle.
    private static var folder: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather/Wallpapers", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func url(for theme: Theme, style: WallpaperStyle? = nil) -> URL? {
        theme.wallpaper(style ?? WeatherSettings.shared.effectiveWallpaperStyle).flatMap { AppResource.url("Wallpapers/\($0)") }
    }

    /// Sets the theme's wallpaper on all displays (the current Space of each, as macOS allows).
    static func apply(_ theme: Theme) {
        guard WeatherSettings.shared.changesWallpaper, let source = url(for: theme) else { return }
        let target = folder.appendingPathComponent(source.deletingLastPathComponent().lastPathComponent + "-" + source.lastPathComponent)
        let fm = FileManager.default
        let sourceSize = (try? fm.attributesOfItem(atPath: source.path)[.size] as? Int) ?? -1
        let targetSize = (try? fm.attributesOfItem(atPath: target.path)[.size] as? Int) ?? -2
        if sourceSize != targetSize { // copy only when missing or changed
            try? fm.removeItem(at: target)
            guard (try? fm.copyItem(at: source, to: target)) != nil else { return }
        }
        appliedHere = true
        for screen in NSScreen.screens {
            // Already showing it: setting it again makes the desktop flash and costs a moment.
            if NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL == target.standardizedFileURL { continue }
            rememberOriginal(of: screen)
            try? NSWorkspace.shared.setDesktopImageURL(target, for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true,
            ])
        }
    }

    static var hasOriginal: Bool { !originals.isEmpty }

    // MARK: Never leave the theme's wallpaper behind

    private static var signalSources: [DispatchSourceSignal] = []
    /// This run put a theme's wallpaper up. (A theme wallpaper it never set may be the other version's.)
    private static var appliedHere = false

    /// Ending: the user's wallpaper comes back — unless the theme's up there is the other version's, still running.
    static func restoreOnExit() {
        guard WeatherSettings.shared.changesWallpaper, appliedHere || !AppIdentity.otherRunning else { return }
        restoreOriginal()
    }
    private static var guardian: Process?

    /// However the app ends, the user gets their own wallpaper back:
    /// - quit normally: `applicationWillTerminate`;
    /// - Ctrl+C in Terminal, `kill`, logging out: the signal is caught, the wallpaper restored, then the app exits;
    /// - force-quit, `kill -9`, a crash: a tiny invisible helper (this same program, `--wallpaper-guard <pid>`)
    ///   notices the app is gone and restores it.
    static func protectOnExit() {
        for sig in [SIGINT, SIGTERM, SIGHUP, SIGQUIT] where signalSources.isEmpty {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler {
                MainActor.assumeIsolated {
                    restoreOnExit()
                    FolderThemer.restoreNow()
                }
                exit(0)
            }
            source.resume()
            signalSources.append(source)
        }
        startGuardian()
    }

    /// Tells the other version (customers' ↔ developer's), if it runs, that the user's wallpaper is back: one playing a
    /// theme puts the theme's up again.
    static func announceRelease() {
        DistributedNotificationCenter.default().postNotificationName(AppIdentity.wallpaperReleased, object: Bundle.main.bundleIdentifier,
                                                                     userInfo: nil, deliverImmediately: true)
    }

    /// The other version gave the user's wallpaper back: ours goes up again if a theme plays here.
    static func listenForRelease() {
        DistributedNotificationCenter.default().addObserver(forName: AppIdentity.wallpaperReleased, object: nil, queue: .main) { note in
            guard (note.object as? String) != Bundle.main.bundleIdentifier else { return }
            MainActor.assumeIsolated {
                let s = WeatherSettings.shared
                if let theme = s.effectiveTheme, !s.isPaused { apply(theme) }
            }
        }
    }

    private static func startGuardian() {
        guard guardian == nil, WeatherSettings.shared.changesWallpaper, let exe = Bundle.main.executableURL else { return }
        let p = Process()
        p.executableURL = exe
        p.arguments = ["--wallpaper-guard", String(ProcessInfo.processInfo.processIdentifier)]
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
        guardian = p
    }

    /// The helper's whole life: wait for the app to end, then put the user's wallpaper back if a theme's is still up.
    static func runGuardian(watching pid: pid_t) -> Never {
        for sig in [SIGINT, SIGTERM, SIGHUP, SIGQUIT] { signal(sig, SIG_IGN) } // Ctrl+C reaches us too: outlive the app
        while kill(pid, 0) == 0 || errno == EPERM { usleep(500_000) }
        if NSScreen.screens.contains(where: showsTheme(on:)), !AppIdentity.otherRunning { restoreOriginal() } // (else: maybe its)
        if !AppIdentity.otherRunning { FolderWorker.restoreAll() } // the Desktop's folders too (else: maybe the other's)
        exit(0)
    }

    private static var pictureSizes: [String: CGSize] = [:]

    /// Where the theme's moon is on a display of `size` points (origin bottom-left), as macOS shows the picture:
    /// filling the screen, centred, the overflow cut off. Nil when the theme has no moon or its wallpaper isn't up.
    static func moon(for theme: Theme, on size: CGSize) -> (center: CGPoint, radius: CGFloat)? {
        #if DEBUG // dev aid: `--assume-wallpaper` places the moon as if the wallpaper were up (without changing it)
        let up = WeatherSettings.shared.changesWallpaper || CommandLine.arguments.contains("--assume-wallpaper")
        #else
        let up = WeatherSettings.shared.changesWallpaper
        #endif
        let style = WeatherSettings.shared.effectiveWallpaperStyle
        guard let moon = theme.moon(style), up, let url = url(for: theme, style: style) else { return nil }
        let picture = pictureSizes[url.path] ?? {
            let rep = NSImageRep(contentsOf: url)
            let s = CGSize(width: rep?.pixelsWide ?? 16, height: rep?.pixelsHigh ?? 9)
            pictureSizes[url.path] = s
            return s
        }()
        let k = max(size.width / picture.width, size.height / picture.height)
        let shown = CGSize(width: picture.width * k, height: picture.height * k)
        let left = (size.width - shown.width) / 2, top = (size.height - shown.height) / 2
        return (CGPoint(x: left + moon.x * shown.width, y: size.height - (top + moon.y * shown.height)), moon.radius * shown.height)
    }

    /// Whether this display currently shows one of the themes' wallpapers.
    static func showsTheme(on screen: NSScreen) -> Bool {
        NSWorkspace.shared.desktopImageURL(for: screen)?.standardizedFileURL.path.hasPrefix(folder.standardizedFileURL.path) ?? false
    }

    /// Puts back the wallpaper the user had before a theme changed it, on every display that still shows a theme's
    /// (from our backup copy if the user has since moved or deleted the original file). The record is kept: macOS
    /// changes the wallpaper of the current Space only, so another Space may still need it later.
    static func restoreOriginal() {
        let backups = AppIdentity.shared.dictionary(forKey: backupsKey) as? [String: String] ?? [:]
        for screen in NSScreen.screens where showsTheme(on: screen) {
            let name = screen.localizedName
            // (A picture in a privacy-protected folder is trusted as is: checking it would make macOS ask for access.)
            let path = [originals[name], backups[name]].compactMap({ $0 })
                .first(where: { isPrivacyProtected($0) || FileManager.default.fileExists(atPath: $0) })
                ?? fallback // the user's picture is gone: at least not the theme's
            guard let path else { continue }
            try? NSWorkspace.shared.setDesktopImageURL(URL(fileURLWithPath: path), for: screen, options: [
                .imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue, .allowClipping: true,
            ])
        }
        announceRelease() // the other version, if it plays a theme, puts its wallpaper back up
    }

    /// macOS's own default picture, for when the user's original can't be found.
    private static var fallback: String? {
        ["/System/Library/CoreServices/DefaultDesktop.heic", "/System/Library/Desktop Pictures/Sonoma.heic"]
            .first { FileManager.default.fileExists(atPath: $0) }
    }

    private static let backupsKey = "originalWallpaperBackups"

    private static var originals: [String: String] {
        AppIdentity.shared.dictionary(forKey: originalsKey) as? [String: String] ?? [:]
    }

    /// Remembers the wallpaper the user has now (whenever it isn't a theme's: it may have changed since last time).
    private static func rememberOriginal(of screen: NSScreen) {
        var saved = originals
        guard let current = NSWorkspace.shared.desktopImageURL(for: screen), !showsTheme(on: screen) else { return }
        let protected = isPrivacyProtected(current.path)
        if saved[screen.localizedName] == current.path, protected || FileManager.default.fileExists(atPath: current.path) { return }
        saved[screen.localizedName] = current.path
        AppIdentity.shared.set(saved, forKey: originalsKey)

        // Keep a copy of the user's own picture (Apple's built-in wallpapers stay where they are). Not of one in
        // Downloads, Desktop, Documents, iCloud Drive or on another disk: reading it would make macOS ask the user
        // to give CozyMacWeather access to that folder. Its path alone is enough to put it back.
        guard !protected, !current.path.hasPrefix("/System/"), !current.hasDirectoryPath else { return }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("CozyMacWeather/OriginalWallpaper", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent("\(abs(screen.localizedName.hashValue))-\(current.lastPathComponent)")
        try? FileManager.default.removeItem(at: copy)
        if (try? FileManager.default.copyItem(at: current, to: copy)) != nil {
            var backups = AppIdentity.shared.dictionary(forKey: backupsKey) as? [String: String] ?? [:]
            backups[screen.localizedName] = copy.path
            AppIdentity.shared.set(backups, forKey: backupsKey)
        }
    }

    /// Folders macOS guards with a privacy prompt ("would like to access files in your Downloads folder").
    private static func isPrivacyProtected(_ path: String) -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let guarded = ["Desktop", "Documents", "Downloads", "Library/Mobile Documents", "Library/CloudStorage",
                       "Pictures/Photos Library.photoslibrary"].map { home + "/" + $0 + "/" }
        return guarded.contains { path.hasPrefix($0) } || path.hasPrefix("/Volumes/")
    }

    // MARK: Thumbnails

    /// Decodes the dashboard and Studio previews in the background at launch, so opening a window never waits
    /// for a 3840×2400 JPEG.
    static func prewarmThumbnails(style: WallpaperStyle? = nil) {
        let style = style ?? WeatherSettings.shared.effectiveWallpaperStyle
        let jobs = Theme.allCases.compactMap { theme in url(for: theme, style: style).map { (theme, $0) } }
        DispatchQueue.global(qos: .utility).async {
            for (theme, url) in jobs {
                for size in [900] { // the cards (bigger previews are made when asked for)
                    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                          let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                              kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: size,
                          ] as CFDictionary) else { continue }
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated {
                            let key = "\(style.rawValue)-\(theme.rawValue)-\(size)"
                            if thumbnails[key] == nil { thumbnails[key] = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height)) }
                        }
                    }
                }
            }
        }
    }

    private static var thumbnails: [String: NSImage] = [:]

    /// Downscaled wallpaper for previews (decoding the full image for every card would waste memory).
    static func thumbnail(for theme: Theme, maxPixels: Int = 1600, style: WallpaperStyle? = nil) -> NSImage? {
        let style = style ?? WeatherSettings.shared.effectiveWallpaperStyle
        let key = "\(style.rawValue)-\(theme.rawValue)-\(maxPixels)"
        if let cached = thumbnails[key] { return cached }
        guard let url = url(for: theme, style: style), let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: maxPixels,
              ] as CFDictionary) else { return nil }
        let thumbnail = NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
        thumbnails[key] = thumbnail
        return thumbnail
    }
}
