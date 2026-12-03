import AppKit
import Observation

/// Tells the user when a newer CozyMacWeather is out. The website keeps a small file
/// (`https://www.cozymacweather.com/updates.json`, see web/public/updates.json):
///
///     { "version": "1.1", "url": "https://www.cozymacweather.com/download", "notes": "What's new…" }
///
/// The app reads it a few seconds after launch and then once a day; when `version` is newer than its own it asks
/// whether to download it (Download / Later / Skip This Version). Offline or on a bad file: nothing happens.
@MainActor @Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    struct Release: Decodable { let version: String; let url: String; let notes: String? }

    /// What the last check found (nil: not checked yet or nothing newer).
    private(set) var available: Release?
    private(set) var checking = false
    private(set) var lastResult: String?
    private var timer: Timer?

    static var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0" }

    private static var feed: URL? {
        #if DEBUG // dev aid: `--updates-url <url>` (e.g. a local file) instead of the website
        if let i = CommandLine.arguments.firstIndex(of: "--updates-url"), i + 1 < CommandLine.arguments.count {
            return URL(string: CommandLine.arguments[i + 1])
        }
        #endif
        let s = Bundle.main.object(forInfoDictionaryKey: "CMWUpdatesURL") as? String ?? "https://www.cozymacweather.com/updates.json"
        return URL(string: s)
    }

    private static let skippedKey = "skippedUpdateVersion"
    /// "Later" keeps the automatic offer quiet for a few days (updates come out rarely; no nagging every launch).
    private static let snoozedKey = "updateSnoozedUntil"
    private static let snooze: TimeInterval = 4 * 24 * 3600

    /// Starts the automatic checks: shortly after launch, then every 24 hours.
    func start() {
        guard timer == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in Task { await self?.check(userAsked: false) } }
        let t = Timer(timeInterval: 24 * 3600, repeats: true) { _ in
            Task { @MainActor in await UpdateChecker.shared.check(userAsked: false) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Fetches the feed. `userAsked` (the Settings button): also says "up to date", and ignores a skipped version.
    func check(userAsked: Bool) async {
        guard !checking, let url = Self.feed else { return }
        checking = true
        defer { checking = false }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("CozyMacWeather/\(Self.current)", forHTTPHeaderField: "User-Agent")
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let release = try? JSONDecoder().decode(Release.self, from: data) else {
            if userAsked { lastResult = "Couldn't check for updates. Are you online?" }
            return
        }
        guard Self.isNewer(release.version, than: Self.current) else {
            available = nil
            if userAsked { lastResult = "You're up to date (version \(Self.current))." }
            log("up to date: feed \(release.version), app \(Self.current)")
            return
        }
        available = release
        lastResult = "Version \(release.version) is available."
        if !userAsked, UserDefaults.standard.string(forKey: Self.skippedKey) == release.version {
            log("skipped \(release.version)")
            return
        }
        if !userAsked, UserDefaults.standard.double(forKey: Self.snoozedKey) > Date().timeIntervalSince1970 {
            log("snoozed \(release.version)")
            return
        }
        log("offering \(release.version)")
        offer(release)
    }

    /// "1.10" > "1.9", "1.1" > "1.0.9", "2" > "1.9.9".
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for k in 0..<max(x.count, y.count) {
            let p = k < x.count ? x[k] : 0, q = k < y.count ? y[k] : 0
            if p != q { return p > q }
        }
        return false
    }

    private func offer(_ release: Release) {
        #if DEBUG
        if CommandLine.arguments.contains("--log-updates") { return } // (logged, no dialog)
        #endif
        let alert = NSAlert()
        alert.messageText = "A new version of CozyMacWeather is available"
        var info = "Version \(release.version) is out — you have \(Self.current)."
        if let notes = release.notes, !notes.isEmpty { info += "\n\n\(notes)" }
        info += "\n\nDownload it, then drag the new CozyMacWeather into Applications and choose Replace. Your themes, scenes and license stay."
        alert.informativeText = info
        alert.addButton(withTitle: "Download")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        if let icon = AppResource.image("Sprites/app/AppIcon.png", points: 64) { alert.icon = icon }
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            // Open the download page only if it's a real https link — never let the feed hand us another scheme.
            if let url = URL(string: release.url), url.scheme?.lowercased() == "https" { NSWorkspace.shared.open(url) }
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(release.version, forKey: Self.skippedKey)
        default:
            UserDefaults.standard.set(Date().timeIntervalSince1970 + Self.snooze, forKey: Self.snoozedKey)
        }
    }

    private func log(_ s: String) {
        #if DEBUG
        if CommandLine.arguments.contains("--log-updates") { FileHandle.standardError.write("updates: \(s)\n".data(using: .utf8)!) }
        #endif
    }
}
