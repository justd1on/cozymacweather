import AppKit
import Darwin

/// Folder Themes (Theme Studio, Christmas for now): while the theme plays, every folder on the Desktop wears the
/// folder picture picked in the studio; it gets its normal look back when the theme stops — another theme, a pause,
/// quitting, a crash (the wallpaper guard, or else the next launch). Folders with a custom icon of their own are
/// left alone. Nobody who never picks a folder theme is asked for access to the Desktop.
@MainActor
enum FolderThemer {
    private static var timer: Timer?
    private static let worker = FolderWorker()

    static func start() {
        if !AppIdentity.otherRunning { worker.restoreLeftovers() } // (with the other version running they may be its own)
        sync()
        // New folders, renamed ones, the theme switched or paused: it keeps up every few seconds.
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { _ in MainActor.assumeIsolated { sync() } }
    }

    /// The picture the folders should wear right now (a sprite path), nil for the normal folders.
    private static var wanted: String? {
        let editor = WorldEditor.shared
        if editor.isEditing { return editor.theme == .christmas ? editor.draft.folderTheme : nil } // live while editing
        let s = WeatherSettings.shared
        guard s.effectiveTheme == .christmas, !s.isPaused else { return nil }
        return ThemeStore.shared.config(.christmas).folderTheme
    }

    /// Brings the folders in line with `wanted` (also called straight away when a style is clicked).
    static func sync() {
        let style = wanted
        worker.sync(style: style, picture: style.flatMap { AppResource.url("Sprites/\($0).png") })
    }

    /// Quitting: the normal folders come back before the app is gone — those this app dressed, or any left over
    /// when the other version isn't running (it may have dressed them itself, and shares the record).
    static func restoreNow() { worker.restoreNow(onlyMine: AppIdentity.otherRunning) }
}

/// The file work, off the main thread (making an icon for each folder takes a moment).
final class FolderWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.cozymacweather.folder-themes", qos: .utility)
    private var applied: String?
    private var image: NSImage?
    private static let recordKey = "themedFolders"
    /// Set on each folder we dressed, with the style: tells our icon from the user's own, and survives renaming.
    private static let mark = "com.cozymacweather.folder-theme"

    func sync(style: String?, picture: URL?) { queue.async { self.run(style, picture) } }
    func restoreLeftovers() { queue.async { Self.restoreAll() } }
    func restoreNow(onlyMine: Bool) {
        queue.sync {
            guard applied != nil || !onlyMine else { return } // never dressed anything here: not ours to undo
            Self.restoreAll(); applied = nil
        }
    }

    private func run(_ style: String?, _ picture: URL?) {
        if style != applied {
            Self.restoreAll()
            applied = nil; image = nil
        }
        guard let style, let picture else { return }
        if image == nil { image = NSImage(contentsOf: picture) }
        guard let image else { return }
        applied = style
        var record = Self.record
        for folder in Self.desktopFolders() {
            let mark = Self.marked(folder)
            if mark == style { continue } // already wearing it
            if mark == nil, FileManager.default.fileExists(atPath: folder.appendingPathComponent("Icon\r").path) { continue } // its own icon
            if NSWorkspace.shared.setIcon(image, forFile: folder.path, options: []) {
                Self.setMark(folder, style)
                if !record.contains(folder.path) { record.append(folder.path) }
            }
        }
        Self.record = record
    }

    /// Every folder we dressed gets its normal look back. Also run by the wallpaper guard after a crash.
    static func restoreAll() {
        let record = record
        guard !record.isEmpty else { return } // never dressed anything: don't even look at the Desktop
        var paths = Set(record)
        for folder in desktopFolders() where marked(folder) != nil { paths.insert(folder.path) } // renamed since
        for path in paths where marked(URL(fileURLWithPath: path)) != nil {
            NSWorkspace.shared.setIcon(nil, forFile: path, options: [])
            removexattr(path, mark, XATTR_NOFOLLOW)
        }
        AppIdentity.shared.removeObject(forKey: recordKey)
    }

    private static var record: [String] {
        get { AppIdentity.shared.stringArray(forKey: recordKey) ?? [] }
        set { AppIdentity.shared.set(newValue, forKey: recordKey) }
    }

    /// The folders on the Desktop (not apps or other packages, not hidden ones, not links).
    private static func desktopFolders() -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey]
        guard let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first,
              let items = try? FileManager.default.contentsOfDirectory(at: desktop, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        else { return [] }
        return items.filter { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return v?.isDirectory == true && v?.isPackage != true && v?.isSymbolicLink != true
        }
    }

    private static func marked(_ url: URL) -> String? {
        var buffer = [UInt8](repeating: 0, count: 128)
        let n = getxattr(url.path, mark, &buffer, buffer.count, 0, XATTR_NOFOLLOW)
        return n > 0 ? String(decoding: buffer[0..<n], as: UTF8.self) : nil
    }

    private static func setMark(_ url: URL, _ style: String) {
        let bytes = Array(style.utf8)
        setxattr(url.path, mark, bytes, bytes.count, 0, XATTR_NOFOLLOW)
    }
}
