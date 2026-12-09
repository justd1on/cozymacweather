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
    /// Owning app's name and the window's title (titles may be empty without Screen Recording permission).
    var owner = ""
    var title = ""
    /// One of our own windows (the Dashboard, settings…): it hides the world like any window, but nothing lands on it.
    var isOwn = false
}

/// Shared, throttled cache of on-screen window geometry and the Dock frame.
/// Reads only window *metadata* — never pixels — so no Screen Recording permission is ever requested.
@MainActor
final class WindowTracker {
    static let shared = WindowTracker()

    /// Normal app windows front to back, then desktop widgets (which sit behind every window).
    private(set) var windows: [TrackedWindow] = []
    /// Every app window front to back, our own (the Dashboard…) included, without widgets: what hides the world.
    private(set) var stack: [TrackedWindow] = []
    private(set) var dockFrame: CGRect?
    private(set) var dockIsExact = false
    /// Bumped on every poll so consumers can cheaply detect fresh data.
    private(set) var generation = 0
    private(set) var lastSpaceChange: CFTimeInterval = 0
    /// Called after every poll (used for full-screen detection).
    var onUpdate: (() -> Void)?

    var isActive = false {
        didSet {
            guard isActive != oldValue else { return }
            if isActive {
                poll()
                // A drag anywhere (a window by its title bar, most often): read the windows every frame from the
                // first moment, so snow and everything on a window moves with it instead of catching up in jumps.
                // (Mouse events need no permission to watch.)
                dragWatch = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { _ in
                    MainActor.assumeIsolated { WindowTracker.shared.mouseDragging() }
                }
            } else {
                timer?.invalidate()
                if let dragWatch { NSEvent.removeMonitor(dragWatch) }
                dragWatch = nil
            }
        }
    }
    private var dragWatch: Any?

    /// While the mouse drags: fast polling, at once.
    private func mouseDragging() {
        let now = CACurrentMediaTime()
        fastUntil = max(fastUntil, now + 0.5)
        if !polling, now - lastPoll >= Self.fastInterval { poll() }
    }

    /// How often the windows are read while something moves: every frame of a 60 Hz display.
    private static let fastInterval: CFTimeInterval = 1.0 / 60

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

    private var polling = false

    /// Reads the window list on a utility queue (bridging every on-screen window costs real time) and publishes
    /// the result on the main thread.
    private func poll() {
        timer?.invalidate()
        guard !polling else { return }
        polling = true
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        let widgetHost = Self.widgetHostPID()
        let me = ProcessInfo.processInfo.processIdentifier
        let own = Self.ownWindowIDs()
        let wantsDock = CACurrentMediaTime() - lastDockUpdate > 3 // (a resized Dock is picked up within seconds)
        DispatchQueue.global(qos: .utility).async {
            let readAt = CACurrentMediaTime()
            let list = Self.readWindows(primaryHeight: primaryHeight, widgetHost: widgetHost, me: me, own: own)
            let dock = wantsDock ? Self.accessibilityDockFrame(primaryHeight: primaryHeight) : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated { WindowTracker.shared.finishPoll(list, exactDock: dock, refreshedDock: wantsDock, readAt: readAt) }
            }
        }
    }

    /// When the last window list was read (its frames are where the windows were then).
    private var lastRead: CFTimeInterval = 0

    /// A window is being dragged right now (the button is down and windows have been moving).
    var predicting: Bool { NSEvent.pressedMouseButtons & 1 != 0 && CACurrentMediaTime() < fastUntil && lastRead > 0 }

    /// The windows as they will be at `time` (when the frame being made is on screen): while one is dragged it
    /// keeps moving between two readings, so each is carried on along its measured velocity — at most 34 ms
    /// ahead, and only while the button is held (let go, and the window stops: no overshoot).
    func windows(at time: CFTimeInterval) -> [TrackedWindow] {
        guard predicting else { return windows }
        let lead = CGFloat(min(max(time - lastRead, 0), 0.034))
        return windows.map { w in
            guard w.velocity != .zero else { return w }
            var p = w
            p.frame = w.frame.offsetBy(dx: w.velocity.dx * lead, dy: w.velocity.dy * lead)
            return p
        }
    }

    private func finishPoll(_ list: [TrackedWindow], exactDock: CGRect?, refreshedDock: Bool, readAt: CFTimeInterval) {
        polling = false
        #if DEBUG // dev aid: `--no-windows` (promo shots) — a desktop with no app windows or widgets on it
        let list = CommandLine.arguments.contains("--no-windows") ? [] : list
        #endif
        let now = CACurrentMediaTime()
        // Speeds from when the lists were read (not when they arrived here, which jitters).
        let dt = max(readAt - lastRead, 0.008)
        lastPoll = now
        lastRead = readAt
        let previousVelocity = Dictionary(windows.map { ($0.id, $0.velocity) }, uniquingKeysWith: { a, _ in a })

        let previous = Dictionary((windows + stack).map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        var moved = false
        stack = list.filter { !$0.isWidget }
        for w in stack where w.isOwn && previous[w.id] != w.frame { moved = true } // the Dashboard dragged: keep up
        windows = list.filter { !$0.isOwn }
        for i in windows.indices {
            guard let old = previous[windows[i].id] else { continue }
            let frame = windows[i].frame
            guard frame != old else { // the same place twice: read again before the window server moved it, or it stopped
                let before = previousVelocity[windows[i].id] ?? .zero
                windows[i].velocity = dt < 0.03 ? CGVector(dx: before.dx * 0.4, dy: before.dy * 0.4) : .zero
                continue
            }
            moved = true
            let measured = CGVector(dx: (frame.minX - old.minX) / dt, dy: (frame.maxY - old.maxY) / dt)
            // Smoothed a little (readings come unevenly), unless it just started moving after a pause.
            let before = dt < 0.25 ? previousVelocity[windows[i].id] ?? .zero : measured
            windows[i].velocity = CGVector(dx: before.dx * 0.3 + measured.dx * 0.7, dy: before.dy * 0.3 + measured.dy * 0.7)
        }

        if refreshedDock {
            lastDockUpdate = now
            if let exactDock {
                // Accessibility reports the icon list; the Dock's glass plate sits about a tenth of its height lower.
                (dockFrame, dockIsExact) = (exactDock.offsetBy(dx: 0, dy: -(exactDock.height * 0.108).rounded()), true)
            } else {
                (dockFrame, dockIsExact) = (Self.estimatedDockFrame(), false)
            }
        }

        generation += 1
        onUpdate?()
        guard isActive else { return }
        // Poll quickly while something is being dragged so carried snow follows the window smoothly.
        if moved { fastUntil = now + 1 }
        let next = Timer(timeInterval: now < fastUntil ? Self.fastInterval : 0.5, repeats: false) { _ in
            MainActor.assumeIsolated { WindowTracker.shared.poll() }
        }
        RunLoop.main.add(next, forMode: .common) // also while one of our own windows is being dragged
        timer = next
    }

    /// Current windows, read synchronously (Theme Studio's snapshot of the desktop).
    static func fetchWindows() -> [TrackedWindow] {
        readWindows(primaryHeight: NSScreen.screens.first?.frame.height ?? 0, widgetHost: widgetHostPID(),
                    me: ProcessInfo.processInfo.processIdentifier, own: ownWindowIDs()).filter { !$0.isOwn }
    }

    /// Our own ordinary windows on screen (the Dashboard, settings, the upgrade offer) — not the overlays, the
    /// backdrop or Theme Studio's panels, which are all panels.
    private static func ownWindowIDs() -> Set<CGWindowID> {
        Set(NSApp.windows.filter { $0.isVisible && !$0.isMiniaturized && $0.level == .normal && !($0 is NSPanel) }
            .map { CGWindowID($0.windowNumber) })
    }

    nonisolated static func readWindows(primaryHeight: CGFloat, widgetHost: pid_t?, me: pid_t, own: Set<CGWindowID> = []) -> [TrackedWindow] {
        guard primaryHeight > 0,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }

        var windows: [TrackedWindow] = [], widgets: [TrackedWindow] = []
        for info in list {
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            let owner = info[kCGWindowOwnerPID as String] as? pid_t
            guard (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.1,
                  let id = info[kCGWindowNumber as String] as? CGWindowID, owner != me || own.contains(id),
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds) else { continue }
            let app = info[kCGWindowOwnerName as String] as? String ?? "", title = info[kCGWindowName as String] as? String ?? ""
            if layer == 0, rect.width >= 80, rect.height >= 40 {
                // Regular app windows; this skips the menu bar, Dock, wallpaper and our own overlays.
                windows.append(TrackedWindow(id: id, frame: flip(rect, primaryHeight: primaryHeight), owner: app, title: title,
                                             isOwn: owner == me))
            } else if layer < 0, owner == widgetHost, rect.width >= 60, rect.height >= 60 {
                // Desktop widgets live in Notification Center's process, on a layer just above the wallpaper.
                // The widget's window has a transparent 8 pt margin (its shadow) around the visible card.
                widgets.append(TrackedWindow(id: id, frame: flip(rect, primaryHeight: primaryHeight).insetBy(dx: 8, dy: 8), isWidget: true,
                                             owner: app, title: title))
            }
        }
        return windows + widgets
    }

    private static var widgetHost: (pid: pid_t?, checked: CFTimeInterval) = (nil, -100)

    /// Notification Center draws the desktop widgets. Looking a process up is costly, so it's cached for 10 s.
    private static func widgetHostPID() -> pid_t? {
        let now = CACurrentMediaTime()
        if now - widgetHost.checked > 10 {
            widgetHost = (NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
                .first?.processIdentifier, now)
        }
        return widgetHost.pid
    }

    /// CoreGraphics global rects have a top-left origin with y down; AppKit's is bottom-left with y up.
    nonisolated static func flip(_ rect: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
    }

    // MARK: Dock

    /// Exact frame of the Dock's icon list, available only when the user granted Accessibility access.
    nonisolated private static func accessibilityDockFrame(primaryHeight: CGFloat) -> CGRect? {
        guard AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return nil }

        let app = AXUIElementCreateApplication(dock.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.1) // a busy Dock (genie, Mission Control) must not stall anything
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
        // The icon size the user set (Dock size slider); else from the reserved height, about two thirds of it.
        let tile = (prefs?.object(forKey: "tilesize") as? NSNumber).map { CGFloat($0.doubleValue) } ?? max(height - 26, 16)
        let items = (prefs?.array(forKey: "persistent-apps")?.count ?? 10)
            + (prefs?.array(forKey: "persistent-others")?.count ?? 1)
            + 2 // Finder + Trash
            + (prefs?.object(forKey: "show-recents") as? Bool ?? true ? 3 : 0)
        // Measured against the real Dock (Accessibility): each icon takes about 4% more than its size.
        let width = min(CGFloat(items) * tile * 1.04 + 10, screen.frame.width)
        return CGRect(x: screen.frame.midX - width / 2, y: screen.frame.minY, width: width, height: height)
    }
}
