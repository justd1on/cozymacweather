import AppKit
import ApplicationServices

struct TrackedWindow {
    let id: CGWindowID
    /// AppKit global coordinates (origin at the bottom-left of the primary display, y up).
    var frame: CGRect
    /// Top-edge velocity in points per second, measured between polls.
    var velocity: CGVector = .zero
    /// A desktop widget rather than an app window.
    var isWidget = false
}

/// Shared, throttled cache of on-screen window geometry and the Dock frame.
/// Reads only window *metadata* — never pixels — so no Screen Recording permission is ever requested.
@MainActor
final class WindowTracker {
    static let shared = WindowTracker()

    /// Normal app windows front to back, then desktop widgets (which sit behind every window).
    private(set) var windows: [TrackedWindow] = []
    private(set) var dockFrame: CGRect?
    private(set) var dockIsExact = false
    /// Bumped on every poll so consumers can cheaply detect fresh data.
    private(set) var generation = 0
    private(set) var lastSpaceChange: CFTimeInterval = 0
    /// Called after every poll (used for full-screen detection).
    var onUpdate: (() -> Void)?

    var isActive = false {
        didSet { if isActive != oldValue { isActive ? poll() : timer?.invalidate() } }
    }

    private var timer: Timer?
    private var lastPoll: CFTimeInterval = 0
    private var lastDockUpdate: CFTimeInterval = 0
    private var fastUntil: CFTimeInterval = 0

    private init() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                let tracker = WindowTracker.shared
                tracker.lastSpaceChange = CACurrentMediaTime()
                if tracker.isActive { tracker.poll() }
            }
        }
    }

    private func poll() {
        timer?.invalidate()
        let now = CACurrentMediaTime()
        let dt = max(now - lastPoll, 0.016)
        lastPoll = now

        let previous = Dictionary(windows.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        var moved = false
        windows = Self.fetchWindows()
        for i in windows.indices {
            guard let old = previous[windows[i].id] else { continue }
            let frame = windows[i].frame
            windows[i].velocity = CGVector(dx: (frame.minX - old.minX) / dt, dy: (frame.maxY - old.maxY) / dt)
            if frame != old { moved = true }
        }

        if now - lastDockUpdate > 2 {
            lastDockUpdate = now
            if let exact = Self.accessibilityDockFrame() {
                (dockFrame, dockIsExact) = (exact, true)
            } else {
                (dockFrame, dockIsExact) = (Self.estimatedDockFrame(), false)
            }
        }

        generation += 1
        onUpdate?()
        // Poll quickly while something is being dragged so carried snow follows the window smoothly.
        if moved { fastUntil = now + 1 }
        timer = Timer.scheduledTimer(withTimeInterval: now < fastUntil ? 0.05 : 0.5, repeats: false) { _ in
            MainActor.assumeIsolated { WindowTracker.shared.poll() }
        }
    }

    static func fetchWindows() -> [TrackedWindow] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
              let primaryHeight = NSScreen.screens.first?.frame.height else { return [] }
        let me = ProcessInfo.processInfo.processIdentifier
        let widgetHost = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
            .first?.processIdentifier

        var windows: [TrackedWindow] = [], widgets: [TrackedWindow] = []
        for info in list {
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let owner = info[kCGWindowOwnerPID as String] as? pid_t
            guard owner != me, (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = info[kCGWindowNumber as String] as? CGWindowID,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { continue }
            if layer == 0, rect.width >= 80, rect.height >= 40 {
                // Regular app windows; this skips the menu bar, Dock, wallpaper and our own overlays.
                windows.append(TrackedWindow(id: id, frame: flip(rect, primaryHeight: primaryHeight)))
            } else if layer < 0, owner == widgetHost, rect.width >= 60, rect.height >= 60 {
                // Desktop widgets live in Notification Center's process, on a layer just above the wallpaper.
                widgets.append(TrackedWindow(id: id, frame: flip(rect, primaryHeight: primaryHeight), isWidget: true))
            }
        }
        return windows + widgets
    }

    /// CoreGraphics global rects have a top-left origin with y down; AppKit's is bottom-left with y up.
    static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    // MARK: Dock

    /// Exact frame of the Dock's icon list, available only when the user granted Accessibility access.
    private static func accessibilityDockFrame() -> CGRect? {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first,
              let primaryHeight = NSScreen.screens.first?.frame.height else { return nil }

        let app = AXUIElementCreateApplication(dock.processIdentifier)
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXChildrenAttribute as CFString, &children) == .success,
              let list = (children as? [AXUIElement])?.first else { return nil }

        var positionRef: CFTypeRef?, sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(list, kAXPositionAttribute as CFString, &positionRef) == .success,
              AXUIElementCopyAttributeValue(list, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let positionRef, let sizeRef,
              CFGetTypeID(positionRef) == AXValueGetTypeID(), CFGetTypeID(sizeRef) == AXValueGetTypeID() else { return nil }

        var origin = CGPoint.zero, size = CGSize.zero
        AXValueGetValue(positionRef as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeRef as! AXValue, .cgSize, &size)
        return flip(CGRect(origin: origin, size: size), primaryHeight: primaryHeight)
    }

    /// Mathematical fallback: Dock height from the screen's reserved area, width from the Dock's own preferences.
    private static func estimatedDockFrame() -> CGRect? {
        let prefs = UserDefaults(suiteName: "com.apple.dock")
        guard prefs?.string(forKey: "orientation") ?? "bottom" == "bottom",
              let screen = NSScreen.screens.first(where: { $0.visibleFrame.minY - $0.frame.minY > 10 }) else {
            return nil // auto-hidden or side-mounted Dock: snow simply lands on the screen bottom
        }
        let height = screen.visibleFrame.minY - screen.frame.minY
        let tile = max(height - 18, 16)
        let items = (prefs?.array(forKey: "persistent-apps")?.count ?? 10)
            + (prefs?.array(forKey: "persistent-others")?.count ?? 1)
            + 2 // Finder + Trash
            + (prefs?.object(forKey: "show-recents") as? Bool ?? true ? 3 : 0)
        let width = min(CGFloat(items) * (tile + 4) + 24, screen.frame.width)
        return CGRect(x: screen.frame.midX - width / 2, y: screen.frame.minY, width: width, height: height)
    }
}
