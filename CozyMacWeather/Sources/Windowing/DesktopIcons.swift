import AppKit
import ApplicationServices

// The files and folders on the desktop, read from Finder through Accessibility: where each icon is, so lamps
// can hang from folders and icons can frost over. Polled off the main thread, and only while something needs it.

struct DesktopIcon: Equatable {
    let name: String
    let frame: CGRect      // the whole item (picture and name), AppKit global coordinates (origin bottom-left)
    let picture: CGRect    // just the picture
    let isFolder: Bool     // a folder (or an app bundle): lamps hang from these
}

@MainActor
final class DesktopIcons {
    static let shared = DesktopIcons()

    private(set) var icons: [DesktopIcon] = []
    private(set) var generation = 0
    /// Whether Accessibility is allowed (without it, the desktop's icons can't be seen).
    var available: Bool { AXIsProcessTrusted() }

    private var users = 0
    private var timer: Timer?
    private let queue = DispatchQueue(label: "CozyMacWeather.desktopIcons", qos: .utility)
    private var polling = false

    /// Starts watching the icons (counted: each `start` needs a `stop`).
    func start() {
        users += 1
        guard timer == nil else { return }
        poll()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        users = max(users - 1, 0)
        if users == 0 { timer?.invalidate(); timer = nil }
    }

    private func poll() {
        guard !polling, available,
              let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return }
        polling = true
        let pid = finder.processIdentifier
        let screenHeight = NSScreen.screens.first?.frame.maxY ?? 0 // AX is top-left based on the main display
        queue.async { [weak self] in
            let found = Self.read(pid: pid, flipHeight: screenHeight)
            DispatchQueue.main.async {
                guard let self else { return }
                self.polling = false
                if found != self.icons { self.icons = found; self.generation += 1 }
            }
        }
    }

    /// Finder → its desktop (a scroll area) → the icons (images with a name). Runs off the main thread.
    nonisolated private static func read(pid: pid_t, flipHeight: CGFloat) -> [DesktopIcon] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var out: [DesktopIcon] = []
        for area in children(app) where role(area) == kAXScrollAreaRole as String {
            // The desktop is the scroll area that isn't inside a window.
            for list in children(area) {
                for item in children(list) {
                    guard let frame = frame(item) else { continue }
                    let name = string(item, kAXTitleAttribute) ?? string(item, kAXFilenameAttribute) ?? string(item, kAXDescriptionAttribute) ?? ""
                    guard !name.isEmpty else { continue }
                    // Finder reports the picture; its name is written in up to two lines under it.
                    let picture = CGRect(x: frame.minX, y: flipHeight - frame.maxY, width: frame.width, height: frame.height)
                    let whole = CGRect(x: picture.minX - 12, y: picture.minY - 30, width: picture.width + 24, height: picture.height + 30)
                    // Finder's file reference URL ends in a slash for a folder (no file access needed to tell).
                    var url: CFTypeRef?
                    AXUIElementCopyAttributeValue(item, kAXURLAttribute as CFString, &url)
                    let isFolder = (url as? URL)?.absoluteString.hasSuffix("/") ?? false
                    out.append(DesktopIcon(name: name, frame: whole, picture: picture, isFolder: isFolder))
                }
            }
        }
        return out
    }

    nonisolated private static func children(_ e: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    nonisolated private static func role(_ e: AXUIElement) -> String? { string(e, kAXRoleAttribute) }

    nonisolated private static func string(_ e: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    nonisolated private static func frame(_ e: AXUIElement) -> CGRect? {
        var p: CFTypeRef?, s: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, kAXPositionAttribute as CFString, &p) == .success,
              AXUIElementCopyAttributeValue(e, kAXSizeAttribute as CFString, &s) == .success,
              let pv = p, let sv = s else { return nil }
        var point = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &point)
        AXValueGetValue(sv as! AXValue, .cgSize, &size)
        return CGRect(origin: point, size: size)
    }

    #if DEBUG
    /// Dev aid (`--list-desktop-icons`): prints Finder's accessibility tree a few levels deep, then the icons found.
    func dump() {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else {
            print("no Finder"); return
        }
        print("trusted:", available)
        let app = AXUIElementCreateApplication(finder.processIdentifier)
        func walk(_ e: AXUIElement, _ depth: Int) {
            guard depth < 4 else { return }
            let r = Self.role(e) ?? "?", t = Self.string(e, kAXTitleAttribute) ?? "", d = Self.string(e, kAXDescriptionAttribute) ?? ""
            let sub = Self.string(e, kAXSubroleAttribute) ?? ""
            print(String(repeating: "  ", count: depth) + "\(r) \(sub) '\(t)' '\(d)' \(Self.frame(e).map { "\($0)" } ?? "")")
            for c in Self.children(e).prefix(12) { walk(c, depth + 1) }
        }
        walk(app, 0)
        let found = Self.read(pid: finder.processIdentifier, flipHeight: NSScreen.screens.first?.frame.maxY ?? 0)
        for icon in found { print("icon", icon.name, icon.isFolder ? "folder" : "file", icon.frame, "picture", icon.picture) }
    }
    #endif
}
