import ApplicationServices
import SwiftUI

@MainActor @Observable
final class DashboardState {
    static let shared = DashboardState()
    var showSettings = false
    var showCoupons = false
    var tab: Tab = .themes
    enum Tab: String, CaseIterable { case themes = "Themes", presets = "Presets", cozyTV = "Cozy TV" }
}

/// The start screen: every theme as a little window. Picking one puts it on the desktop and opens Theme Studio.
struct DashboardView: View {
    var onOpen: (Theme) -> Void = { _ in }
    var onOpenPreset: (Preset) -> Void = { _ in }
    var onUpgrade: () -> Void = {}
    /// Cozy TV's "Make it TV": that theme's scene becomes a video.
    var onMakeTV: (Theme) -> Void = { _ in }
    private let presets = PresetStore.shared

    /// The wallpapers' look: the painted ones are part of Unlimited (asking for them without it opens the offer).
    private var backgrounds: Binding<WallpaperStyle> {
        Binding(get: { settings.effectiveWallpaperStyle },
                set: { style in
                    if style == .theme, !license.isPro { onUpgrade() } else { settings.wallpaperStyle = style }
                })
    }

    @Bindable private var state = DashboardState.shared
    private let settings = WeatherSettings.shared
    private let license = LicenseManager.shared

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            // The cards scroll away beneath the header, cleanly cut at the line.
            cards
        }
        .sheet(isPresented: $state.showSettings) { settingsSheet }
        .sheet(isPresented: $state.showCoupons) { CouponsView { state.showCoupons = false } }
    }

    private var header: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(AppIdentity.name).font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("Choose a theme for your desktop").foregroundStyle(.secondary)
                }
                Spacer()
                if !NewYearGifts.shared.collected.isEmpty {
                    Button { state.showCoupons = true } label: {
                        Label("Coupons (\(NewYearGifts.shared.collected.count))", systemImage: "gift.fill")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Color(red: 0.3, green: 0.15, blue: 0.02))
                            .padding(.horizontal, 14).frame(height: 30)
                            .background(CouponDetails.gold, in: Capsule())
                            .shadow(color: .orange.opacity(0.45), radius: 8, y: 2)
                    }
                    .buttonStyle(.plain)
                    .help("The coupons from your New Year presents")
                }
                if license.isPro { Badge(text: "UNLIMITED", color: .orange) }
                if settings.hasTheme {
                    Button {
                        settings.theme = nil // off: the desktop and the user's own wallpaper come back
                        settings.isPaused = false
                    } label: {
                        Label("Turn Off Theme", systemImage: "power")
                    }
                    .help("Turn the theme off and get your own wallpaper back")
                }
                Button {
                    settings.isPaused.toggle()
                } label: {
                    Image(systemName: settings.isPaused ? "play.fill" : "pause.fill").frame(width: 18)
                }
                .help(settings.isPaused ? "Resume the weather (⌃⌥⌘L)" : "Pause the weather (⌃⌥⌘L)")
                Button {
                    state.showSettings = true
                } label: {
                    Image(systemName: "gearshape").frame(width: 18)
                }
                .help("Settings")
            }
            .controlSize(.large)
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 8)

            menu
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .zIndex(1)
    }

    /// The pages, as a menu like the website's: plain words in a row, the open one in bold and underlined.
    private var menu: some View {
        HStack(spacing: 28) {
            ForEach(DashboardState.Tab.allCases, id: \.self) { tab in
                let open = state.tab == tab
                Button { state.tab = tab } label: {
                    VStack(spacing: 7) {
                        Text(tab == .presets && !presets.presets.isEmpty ? "Presets (\(presets.presets.count))" : tab.rawValue)
                            .font(.system(size: 15, weight: open ? .semibold : .regular))
                            .foregroundStyle(open ? .primary : .secondary)
                        Capsule().fill(open ? Color.accentColor : .clear).frame(height: 3).frame(maxWidth: .infinity)
                    }
                    .fixedSize()
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 28)
        .padding(.top, 10)
    }

    /// The Themes page's backgrounds: the cartoon (Animated) ones or the painted 4K ones.
    private var backgroundsPicker: some View {
        HStack(spacing: 10) {
            Text("Backgrounds").foregroundStyle(.secondary)
            Picker("Backgrounds", selection: backgrounds) {
                Text("Animated").tag(WallpaperStyle.animated)
                if license.isPro { Text("4K").tag(WallpaperStyle.theme) }
                else { Label("4K", systemImage: "lock.fill").tag(WallpaperStyle.theme) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 190)
            .help(license.isPro ? "Cartoon wallpapers, or the painted 4K ones" : "The painted 4K wallpapers come with CozyMacWeather Unlimited")
            Spacer()
        }
        .controlSize(.large)
    }

    private var cards: some View {
        ScrollViewReader { reader in
            themesScroll
            #if DEBUG
                .onAppear { if CommandLine.arguments.contains("--scrolled") { DispatchQueue.main.async { reader.scrollTo(Theme.stPatrick, anchor: .center) } } }
            #endif
        }
    }

    private var themesScroll: some View {
            ScrollView {
                if state.tab == .themes {
                    VStack(alignment: .leading, spacing: 22) {
                        backgroundsPicker
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 24)], spacing: 26) {
                            ForEach(Theme.allCases) { theme in
                                ThemeCard(theme: theme,
                                          active: settings.effectiveTheme == theme,
                                          unlocked: theme.isFree || license.isPro) { onOpen(theme) }
                            }
                        }
                    }
                    .padding(28)
                } else if state.tab == .cozyTV {
                    CozyTVPage(onMake: onMakeTV)
                } else if presets.presets.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "square.stack.3d.up").font(.system(size: 40)).foregroundStyle(.secondary)
                        Text("No presets yet").font(.title3.bold())
                        Text("Build a scene in Theme Studio, then click “New Preset…” to keep it here.")
                            .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 24)], spacing: 26) {
                        ForEach(presets.presets) { preset in
                            PresetCard(preset: preset, unlocked: Theme(rawValue: preset.theme).map { $0.isFree || license.isPro } ?? false) {
                                onOpenPreset(preset)
                            }
                        }
                    }
                    .padding(28)
                }
            }
            .clipped()
    }

    private var settingsSheet: some View {
            VStack(spacing: 0) {
                SettingsView()
                Divider()
                HStack {
                    Spacer()
                    Button("Done") { state.showSettings = false }.keyboardShortcut(.defaultAction)
                }
                .padding(12)
            }
            .frame(width: 520, height: 620)
    }
}

/// A saved scene: its picture, name and theme. Right-click to rename or delete it.
struct PresetCard: View {
    let preset: Preset
    let unlocked: Bool
    let action: () -> Void
    @State private var hovering = false
    @State private var renaming = false
    @State private var nameTaken = false
    @State private var newName = ""

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                ZStack {
                    if let data = preset.thumbnail, let image = NSImage(data: data) {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    } else {
                        Color.gray.opacity(0.2)
                    }
                    if !unlocked {
                        Color.black.opacity(0.35)
                        Image(systemName: "lock.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                    }
                }
                .aspectRatio(16 / 10, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.primary.opacity(0.12)))
                .shadow(color: .black.opacity(hovering ? 0.3 : 0.18), radius: hovering ? 14 : 8, y: hovering ? 8 : 4)
                HStack(spacing: 6) {
                    Text(preset.name).font(.headline).lineLimit(1)
                    Spacer()
                    if let theme = Theme(rawValue: preset.theme) {
                        Label(theme.title, systemImage: theme.symbol).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .scaleEffect(hovering ? 1.025 : 1)
        .animation(.spring(duration: 0.25), value: hovering)
        .onHover { hovering = $0 }
        .contextMenu {
            Button("Rename…") { newName = preset.name; renaming = true }
            Button("Delete", role: .destructive) { PresetStore.shared.delete(preset.id) }
        }
        .alert("Rename Preset", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Rename") { if PresetStore.shared.isTaken(newName, except: preset.id) { nameTaken = true } else { PresetStore.shared.rename(preset.id, to: newName) } }
            Button("Cancel", role: .cancel) {}
        }
        .background(EmptyView().alert("That name is taken", isPresented: $nameTaken) {
            Button("Choose Another") { DispatchQueue.main.async { renaming = true } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("You already have a preset called “\(newName.trimmingCharacters(in: .whitespacesAndNewlines))”. Each preset needs its own name.")
        })
    }
}

/// One theme drawn as a small desktop window: title bar, the theme's wallpaper with its weather falling.
struct ThemeCard: View {
    let theme: Theme
    let active: Bool
    let unlocked: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 10) {
                window
                HStack(spacing: 6) {
                    Text(theme.title).font(.headline)
                    Spacer()
                    badge
                }
                .padding(.horizontal, 2)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!theme.isAvailable)
        .scaleEffect(hovering && theme.isAvailable ? 1.025 : 1)
        .animation(.spring(duration: 0.25), value: hovering)
        .onHover { hovering = $0 }
        .help(theme.tagline)
    }

    private var window: some View {
        VStack(spacing: 0) {
            HStack(spacing: 5) {
                ForEach([Color.red, .yellow, .green], id: \.self) { Circle().fill($0.opacity(0.85)).frame(width: 7, height: 7) }
                Spacer()
            }
            .padding(.horizontal, 9)
            .frame(height: 20)
            .background(.bar)

            ZStack {
                ThemePreview(theme: theme, animated: hovering || active) // the active theme and the one under the pointer play
                if theme.isAvailable && !unlocked {
                    Color.black.opacity(0.35)
                    Image(systemName: "lock.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(14)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .aspectRatio(16 / 10, contentMode: .fit)
            .clipped()
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(active ? Color.accentColor : .primary.opacity(0.12), lineWidth: active ? 3 : 1))
        .shadow(color: .black.opacity(hovering ? 0.3 : 0.18), radius: hovering ? 14 : 8, y: hovering ? 8 : 4)
    }

    @ViewBuilder private var badge: some View {
        if active {
            Badge(text: "ACTIVE", color: .accentColor)
        } else if !theme.isAvailable {
            Badge(text: "COMING SOON", color: .gray)
        } else if theme.isFree {
            Badge(text: "FREE", color: .green)
        } else if !unlocked {
            Badge(text: "UNLIMITED", color: .orange)
        }
    }
}

/// The theme's wallpaper with its weather falling over it (or its artwork while it has no wallpaper yet).
struct ThemePreview: View {
    let theme: Theme
    var time: Double?
    var maxPixels = 900
    var animated = true

    var body: some View {
        ZStack {
            if let wallpaper = WallpaperManager.thumbnail(for: theme, maxPixels: maxPixels) {
                // Fills the frame from the middle, cutting off what doesn't fit — as the desktop shows it.
                Color.clear.overlay { Image(nsImage: wallpaper).resizable().aspectRatio(contentMode: .fill) }.clipped()
            } else {
                ThemeArt(scene: theme.scene, time: time, animated: false)
            }
            if let effect = theme.effectScene {
                if animated && time == nil {
                    WeatherEmitter(kind: effect == .rainfall ? .rain : .snow) // animated by the window server
                } else {
                    ThemeArt(scene: effect, time: time, animated: false)
                }
            }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Bindable private var settings = WeatherSettings.shared
    private let license = LicenseManager.shared
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    @State private var keyInput = ""
    @State private var hasOriginalWallpaper = WallpaperManager.hasOriginal

    var body: some View {
        Form {
            Section("Overlay") {
                Picker("Snow falls", selection: $settings.layer) {
                    ForEach(OverlayLayer.allCases) { Text($0.title).tag($0) }
                }
                .help("Each theme remembers its own choice: set it in Theme Studio's settings")
                Toggle("Max performance (up to 120 FPS on ProMotion displays; 60 FPS otherwise)", isOn: $settings.maxPerformance)
                Toggle("Christmas bars behind the menu bar & Dock when a window fills the screen", isOn: $settings.screenBars)
                if settings.isLowPower {
                    Label("Low Power Mode is on: 30 FPS and half the particles.", systemImage: "battery.25percent")
                        .foregroundStyle(.secondary)
                }
            }

            Section("Sound") { SoundControls() }

            Section("Wallpaper") {
                Toggle("Change the wallpaper with the theme", isOn: $settings.changesWallpaper)
                LabeledContent("Your own wallpaper") {
                    Button("Restore") {
                        WallpaperManager.restoreOriginal()
                        hasOriginalWallpaper = false
                    }
                    .disabled(!hasOriginalWallpaper)
                }
            }

            Section {
                if accessibilityTrusted {
                    Label("Accessibility allowed", systemImage: "checkmark.circle.fill")
                } else {
                    LabeledContent("Accessibility") {
                        Button("Allow Accessibility…") {
                            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                        }
                    }
                }
            } footer: {
                Text("Lets CozyMacWeather minimise your windows when you pick a theme (otherwise they are hidden) and find the exact Dock position for snow.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Keyboard shortcuts") {
                LabeledContent("Show or hide CozyMacWeather", value: "⌃⌥⌘W")
                LabeledContent("Pause the weather", value: "⌃⌥⌘L")
                LabeledContent("Open Theme Studio", value: "⌃⌥⌘T")
                LabeledContent("Save in Theme Studio", value: "⌘S or ⌃S")
            }

            Section("Updates") {
                let updates = UpdateChecker.shared
                LabeledContent("Version", value: UpdateChecker.current)
                HStack {
                    Button("Check for Updates") { Task { await updates.check(userAsked: true) } }.disabled(updates.checking)
                    if updates.checking { ProgressView().controlSize(.small) }
                    if let release = updates.available, let url = URL(string: release.url) {
                        Button("Download \(release.version)") { NSWorkspace.shared.open(url) }.buttonStyle(.borderedProminent)
                    }
                }
                if let result = updates.lastResult { Text(result).font(.caption).foregroundStyle(.secondary) }
            }

            Section("License") {
                if license.isPro {
                    LabeledContent("Status") { Badge(text: license.isFamily ? "FAMILY PACK" : "UNLIMITED", color: .orange) }
                    if license.licenseKey != nil {
                        Button("Remove License from This Mac", role: .destructive) { license.deactivate() }
                    }
                } else {
                    LabeledContent("Status", value: "Free — Rain theme")
                    UnlockPanel(message: "Unlock every theme, desktop toy and future theme.")
                    HStack {
                        TextField("License key", text: $keyInput, prompt: Text("Paste your key"))
                            .onSubmit(activate)
                        if license.checking { ProgressView().controlSize(.small) }
                        Button("Activate", action: activate).disabled(keyInput.isEmpty || license.checking)
                    }
                    if let problem = license.problem {
                        Text(problem).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
                    }
                }
                #if DEBUG
                Button("Reset to first launch (debug)") {
                    WallpaperManager.restoreOriginal()
                    settings.theme = nil
                    settings.santaUnlocked = false
                    settings.santaSpot = nil
                }
                Button("Reset Santa easter egg (debug)") {
                    settings.santaUnlocked = false
                    settings.santaSpot = nil
                }
                Toggle("Unlimited (debug)", isOn: Binding(get: { license.isPro }, set: { license.debugOverride = $0 }))
                    .foregroundStyle(.orange)
                #endif
            }

            Section {
                Button("Quit CozyMacWeather") { NSApp.terminate(nil) }
            }
        }
        .formStyle(.grouped)
        .onAppear { accessibilityTrusted = AXIsProcessTrusted() }
    }

    private func activate() {
        if license.activate(key: keyInput) { keyInput = "" }
    }
}

/// The Dashboard's Cozy TV page: a theme's scene as a 4K video that loops forever, for a TV (from a USB flash drive),
/// and the videos made so far (in Movies › Cozy TV).
private struct CozyTVPage: View {
    let onMake: (Theme) -> Void
    @State private var theme: Theme = WeatherSettings.shared.effectiveTheme.flatMap { $0.isAvailable ? $0 : nil } ?? .christmas
    @State private var videos: [(url: URL, date: Date, size: Int)] = []
    private let license = LicenseManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            HStack(alignment: .top, spacing: 28) {
                // The theme on a little TV.
                VStack(spacing: 0) {
                    ThemePreview(theme: theme, maxPixels: 700)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .padding(9)
                        .background(Color.black, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 5)
                    Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 70, height: 14) // the stand
                    Capsule().fill(Color.primary.opacity(0.35)).frame(width: 150, height: 6)
                }
                .frame(width: 360)
                VStack(alignment: .leading, spacing: 14) {
                    Text("Make your TV cozy").font(.system(size: 22, weight: .bold, design: .rounded))
                    Text("Your theme's scene becomes a 4K video that loops forever. Copy it to a USB flash drive, plug it into your TV and play it on repeat.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Text("Theme").foregroundStyle(.secondary)
                        Picker("Theme", selection: $theme) {
                            ForEach(Theme.allCases.filter(\.isAvailable)) { t in
                                if t.isFree || license.isPro { Label(t.title, systemImage: t.symbol).tag(t) }
                                else { Label("\(t.title) (Unlimited)", systemImage: "lock.fill").tag(t) }
                            }
                        }
                        .labelsHidden().frame(width: 230)
                    }
                    Button { onMake(theme) } label: {
                        Label("Make it TV", systemImage: "tv").padding(.horizontal, 8)
                    }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    Text("The scene you built for this theme in Theme Studio is filmed; it takes about 3 minutes. Your windows, the Dock and the pointer aren't in the video.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Divider()
            HStack {
                Text("Your videos").font(.headline)
                Spacer()
                Button { CozyTV.openFolder() } label: { Label("Open Folder", systemImage: "folder") }
            }
            if videos.isEmpty {
                Text("No videos yet. They're saved in Movies › Cozy TV.").foregroundStyle(.secondary)
            } else {
                VStack(spacing: 8) {
                    ForEach(videos, id: \.url) { video in
                        HStack(spacing: 12) {
                            Image(systemName: "film").font(.title3).foregroundStyle(.secondary).frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(video.url.deletingPathExtension().lastPathComponent).lineLimit(1)
                                Text("\(video.date.formatted(date: .abbreviated, time: .shortened)) · \(ByteCountFormatter.string(fromByteCount: Int64(video.size), countStyle: .file))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([video.url]) }
                        }
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
        .padding(28)
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in reload() } // a new video since
    }

    private func reload() {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: CozyTV.folder, includingPropertiesForKeys: keys)) ?? []
        videos = files.filter { $0.pathExtension.lowercased() == "mp4" }.compactMap { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            return (url, v?.contentModificationDate ?? .distantPast, v?.fileSize ?? 0)
        }.sorted { $0.date > $1.date }
    }
}
