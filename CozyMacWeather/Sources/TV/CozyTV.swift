import AppKit
import ScreenCaptureKit
import Security
import SwiftUI

/// Cozy TV: the Dashboard's "Make it TV" turns a theme's scene into a 4K video that loops seamlessly, saved in
/// Movies › Cozy TV, to copy onto a USB flash drive and play on a TV. Video only: nothing on the TV can be edited.
@MainActor
final class CozyTV {
    static let shared = CozyTV()

    /// Seconds of the loop, of the fade that hides its seam, and how many times the file plays it.
    static let loopSeconds = 120.0
    static let fadeSeconds = 4.0
    static let repeats = 5
    /// While a video without surprises is recorded: Zeus, Cupid, Santa… stay away.
    nonisolated(unsafe) static var quiet = false

    static var folder: URL {
        FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask)[0].appendingPathComponent("Cozy TV", isDirectory: true)
    }
    /// The Dashboard's "Cozy TV": the videos in Finder.
    static func openFolder() {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(folder)
    }

    /// Set by the app: the theme's surprise right now (Zeus, Cupid, the egg hunt, midnight…), and its tidy-up after.
    var surprise: (Theme) -> Void = { _ in }
    var surpriseDone: (Theme) -> Void = { _ in }
    /// Back to the Dashboard (its Cozy TV page), where the video was asked for.
    var back: (Theme) -> Void = { _ in }

    let progress = TVProgress()
    private var panel: NSPanel?
    private var recorder: TVRecorder?
    private var cancelled = false
    private(set) var isBusy = false

    #if DEBUG
    /// Dev aid (`--tv-check <file>`): what macOS says about Screen Recording for this app, written to a file.
    static func check(to path: String) {
        Task {
            var lines = ["preflight=\(CGPreflightScreenCaptureAccess())", "build=\(buildStamp())",
                         "askedFor=\(UserDefaults.standard.string(forKey: "tvPermissionAskedForBuild") ?? "-")"]
            do {
                let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                lines.append("content: displays=\(c.displays.count) windows=\(c.windows.count)")
            } catch {
                lines.append("content error: \(error)")
            }
            try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        }
    }
    #endif

    // MARK: Flow

    /// "Make it TV": first the question about surprises (themes that have one), then the video.
    func start(_ theme: Theme) {
        guard !isBusy else { return }
        guard let surprise = theme.tvSurprise else { WorldEditor.shared.finish(save: true); make(theme, surprises: false); return }
        show(TVCard(icon: "tv", title: "Make it TV", text: "Your scene becomes a 4K video that loops forever — for your TV, from a USB flash drive.") {
            VStack(alignment: .leading, spacing: 6) {
                Text("Put surprises in the video?").font(.headline)
                Text(surprise).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Cancel") { self.close(); self.back(theme) }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Without Surprises") { WorldEditor.shared.finish(save: true); self.make(theme, surprises: false) }
                Button("With Surprises") { WorldEditor.shared.finish(save: true); self.make(theme, surprises: true) }
                    .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        })
    }

    private func make(_ theme: Theme, surprises: Bool) {
        isBusy = true
        cancelled = false
        progress.stage = "Getting ready…"; progress.fraction = 0
        showProgress(theme)
        Task { await record(theme, surprises: surprises) }
    }

    private func record(_ theme: Theme, surprises: Bool) async {
        let temp = FileManager.default.temporaryDirectory
        let raw = temp.appendingPathComponent("cozytv-recording.mov"), loop = temp.appendingPathComponent("cozytv-loop.mp4")
        defer {
            try? FileManager.default.removeItem(at: raw); try? FileManager.default.removeItem(at: loop)
            CozyTV.quiet = false
            isBusy = false
            recorder = nil
        }
        // What to film: this display, with only the wallpaper, the desktop widgets and our own full-screen layers.
        guard Self.mayRecord() else { needPermission(theme); return }
        let content: SCShareableContent
        do {
            content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        } catch {
            if CGPreflightScreenCaptureAccess() { failed(theme, "Filming couldn't start: \(error.localizedDescription)") }
            else { needPermission(theme) }
            return
        }
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let screenID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        guard let display = content.displays.first(where: { $0.displayID == screenID }) ?? content.displays.first else {
            failed(theme, "No display to record."); return
        }
        let me = ProcessInfo.processInfo.processIdentifier
        let windows = content.windows.filter { w in
            guard w.isOnScreen, w.frame.intersects(display.frame), let app = w.owningApplication else { return false }
            if app.processID == me { // the weather, the scene, the characters, the frame: they cover the whole display
                return w.frame.width >= display.frame.width - 1 && w.frame.height >= display.frame.height - 1
            }
            if app.bundleIdentifier == "com.apple.dock" { return (w.title ?? "").hasPrefix("Wallpaper") }
            if app.bundleIdentifier == "com.apple.notificationcenterui" { return w.windowLayer < 0 } // desktop widgets
            return false
        }
        // A TV is 16:9: the display's bottom part (where the scene stands), or its middle on a very wide display.
        let W = display.frame.width, H = display.frame.height
        let crop = W / H > 16.0 / 9 ? CGRect(x: (W - H * 16 / 9) / 2, y: 0, width: H * 16 / 9, height: H)
                                     : CGRect(x: 0, y: H - W * 9 / 16, width: W, height: W * 9 / 16)

        CozyTV.quiet = !surprises
        let seconds = Self.loopSeconds + Self.fadeSeconds
        let recorder = TVRecorder(url: raw, seconds: seconds)
        self.recorder = recorder
        let progress = progress
        progress.stage = "Filming your scene…"
        recorder.onProgress = { f in DispatchQueue.main.async { progress.fraction = f * 0.7 } }
        if surprises { // in the middle of the loop, well away from its seam
            DispatchQueue.main.asyncAfter(deadline: .now() + (theme == .newYear ? 2 : 12)) { [weak self] in
                guard let self, self.isBusy, !self.cancelled else { return }
                self.surprise(theme)
            }
        }
        let error: Error? = await withCheckedContinuation { done in
            Task {
                do {
                    try await recorder.start(display: display, windows: windows, sourceRect: crop) { done.resume(returning: $0) }
                } catch {
                    done.resume(returning: error)
                }
            }
        }
        if surprises { surpriseDone(theme) }
        CozyTV.quiet = false
        if cancelled { return }
        if let error { failed(theme, error.localizedDescription); return }

        progress.stage = "Making it loop…"
        do {
            try await TVLooper.makeLoop(from: raw, to: loop, fade: Self.fadeSeconds) { f in
                DispatchQueue.main.async { progress.fraction = 0.7 + f * 0.28 }
            }
            if cancelled { return }
            progress.stage = "Saving…"
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .short, timeStyle: .short)
                .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: ".")
            let file = Self.folder.appendingPathComponent("\(theme.title) — Cozy TV \(stamp).mp4")
            try await TVLooper.repeatLoop(loop, times: Self.repeats, to: file)
            if cancelled { try? FileManager.default.removeItem(at: file); return }
            progress.fraction = 1
            ready(theme, file: file)
        } catch {
            failed(theme, error.localizedDescription)
        }
    }

    private func cancel(_ theme: Theme) {
        cancelled = true
        recorder?.cancel()
        CozyTV.quiet = false
        close()
        back(theme)
    }

    // MARK: Cards

    private func showProgress(_ theme: Theme) {
        show(TVCard(icon: "tv", title: "Making your Cozy TV", text: "Takes about 3 minutes. Only the scene is filmed — your windows, the Dock and the pointer aren't in it.") {
            TVProgressView(progress: self.progress)
            HStack {
                Spacer()
                Button("Cancel") { self.cancel(theme) }.keyboardShortcut(.cancelAction)
            }
        }, atBottom: true)
    }

    private func ready(_ theme: Theme, file: URL) {
        Sound.play(.sparkle, volume: 0.6)
        show(TVCard(icon: "sparkles.tv", title: "Theme is ready to make your TV cozy",
                    text: "“\(file.lastPathComponent)” is in Movies › Cozy TV. Copy it to a USB flash drive, plug it into your TV and play it — on repeat, it never ends.") {
            HStack {
                Button("Back to Dashboard") { self.close(); self.back(theme) }
                Spacer()
                Button("Open Videos Folder") {
                    self.close()
                    NSWorkspace.shared.activateFileViewerSelecting([file])
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        })
    }

    private func failed(_ theme: Theme, _ reason: String) {
        show(TVCard(icon: "exclamationmark.triangle", title: "The video couldn't be made", text: reason) {
            HStack {
                Spacer()
                Button("Back to Dashboard") { self.close(); self.back(theme) }.keyboardShortcut(.defaultAction)
            }
        })
    }

    /// Screen Recording for this very build. macOS ties the permission to the exact build of an app that isn't signed
    /// with a developer certificate: after an update (or a new developer build) the switch in System Settings still
    /// shows on, but it belongs to the old build and this one is refused. So once per build, a missing permission
    /// clears that stale entry and macOS asks afresh, listing this build — the user turns it on once more.
    private static func mayRecord() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        let build = buildStamp(), key = "tvPermissionAskedForBuild"
        if UserDefaults.standard.string(forKey: key) != build {
            UserDefaults.standard.set(build, forKey: key)
            if let id = Bundle.main.bundleIdentifier {
                let reset = Process()
                reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
                reset.arguments = ["reset", "ScreenCapture", id] // only our own entry
                reset.standardOutput = FileHandle.nullDevice; reset.standardError = FileHandle.nullDevice
                if (try? reset.run()) != nil { reset.waitUntilExit() }
            }
            _ = CGRequestScreenCaptureAccess() // macOS's own prompt; this build appears in the list
        }
        return false
    }

    /// What tells this build from the others: its code's signature hash (else its version and date).
    private static func buildStamp() -> String {
        var code: SecCode?, info: CFDictionary?
        if SecCodeCopySelf([], &code) == errSecSuccess, let code,
           SecCodeCopySigningInformation(unsafeBitCast(code, to: SecStaticCode.self), [], &info) == errSecSuccess,
           let hash = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data {
            return hash.map { String(format: "%02x", $0) }.joined()
        }
        let exe = Bundle.main.executableURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        return "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? "")-\(exe?.timeIntervalSince1970 ?? 0)"
    }

    private func needPermission(_ theme: Theme) {
        show(TVCard(icon: "rectangle.dashed.badge.record", title: "Allow screen recording",
                    text: "To film your scene, \(AppIdentity.name) needs Screen & System Audio Recording. In System Settings, turn it on for \(AppIdentity.name) (after an update it has to be turned on once more, even if it looks on already: switch it off and on), let macOS reopen the app, then click Make it TV again.") {
            HStack {
                Button("Back to Dashboard") { self.close(); self.back(theme) }
                Spacer()
                Button("Open System Settings") {
                    self.close()
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                    self.back(theme)
                }
                .keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        })
    }

    private func show<V: View>(_ card: V, atBottom: Bool = false) {
        close()
        let panel = TVPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1) // like Theme Studio's palette
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingController(rootView: card)
        host.sizingOptions = [.preferredContentSize]
        panel.contentViewController = host
        let size = host.view.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let origin = atBottom ? CGPoint(x: screen.midX - size.width / 2, y: screen.minY + 24)
                              : CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        panel.setFrame(CGRect(origin: origin, size: size), display: false)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        self.panel = panel
    }

    private func close() {
        panel?.close()
        panel = nil
    }
}

#if DEBUG
extension CozyTV {
    /// Dev aid for `--snapshot`: the question and the "ready" card.
    static var snapshotCards: some View {
        VStack(spacing: 20) {
            TVCard(icon: "tv", title: "Make it TV", text: "Your scene becomes a 4K video that loops forever — for your TV, from a USB flash drive.") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Put surprises in the video?").font(.headline)
                    Text(Theme.rain.tvSurprise!).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                HStack { Button("Cancel") {}; Spacer(); Button("Without Surprises") {}; Button("With Surprises") {}.buttonStyle(.borderedProminent) }
            }
            TVCard(icon: "sparkles.tv", title: "Theme is ready to make your TV cozy",
                   text: "“Rain — Cozy TV 03.12.26 3.10.mp4” is in Movies › Cozy TV. Copy it to a USB flash drive, plug it into your TV and play it — on repeat, it never ends.") {
                HStack { Button("Back to Dashboard") {}; Spacer(); Button("Open Videos Folder") {}.buttonStyle(.borderedProminent) }
            }
        }
        .padding(30)
        .background(Color(red: 0.2, green: 0.3, blue: 0.4))
    }
}
#endif

@Observable
final class TVProgress {
    var stage = ""
    var fraction = 0.0
}

private final class TVPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

/// The big Cozy TV window: the same card as Theme Studio's palette and settings (material, rounded, a light rim).
private struct TVCard<Content: View>: View {
    let icon: String
    let title: String
    let text: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.title2).foregroundStyle(.tint)
                Text(title).font(.title2.bold())
            }
            Text(text).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            content()
        }
        .padding(20)
        .frame(width: 480)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.15)))
    }
}

private struct TVProgressView: View {
    let progress: TVProgress
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView(value: progress.fraction)
            Text(progress.stage).font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension Theme {
    /// What "With Surprises" puts in a Cozy TV video (nil: the theme has no surprise, so there's nothing to ask).
    var tvSurprise: String? {
        switch self {
        case .christmas: "Santa lands on a roof and climbs down the chimney."
        case .newYear: "The midnight countdown, “Happy New Year!” and the big fireworks show."
        case .rain: "Zeus comes down on his cloud and throws his thunderbolts, then Poseidon rises on a wave."
        case .easter: "The Easter Bunny hops past and hides eggs."
        case .valentine: "Cupid flies past and shoots his arrows."
        case .halloween: "The witch flies across the moon and a ghost drifts through."
        case .stPatrick: "A rainbow across the sky and the leprechaun jigging past."
        case .summer: "A flock of seagulls glides over."
        default: nil
        }
    }
}
