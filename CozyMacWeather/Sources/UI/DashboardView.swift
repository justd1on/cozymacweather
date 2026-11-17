import ApplicationServices
import SwiftUI

@MainActor @Observable
final class DashboardState {
    static let shared = DashboardState()
    var showSettings = false
}

/// The start screen: every theme as a little window. Picking one puts it on the desktop and opens Theme Studio.
struct DashboardView: View {
    var onOpen: (Theme) -> Void = { _ in }

    @Bindable private var state = DashboardState.shared
    private let settings = WeatherSettings.shared
    private let license = LicenseManager.shared

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("CozyMacWeather").font(.system(size: 26, weight: .bold, design: .rounded))
                    Text("Choose a theme for your desktop").foregroundStyle(.secondary)
                }
                Spacer()
                if license.isPro { Badge(text: "UNLIMITED", color: .orange) }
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

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 320), spacing: 24)], spacing: 26) {
                    ForEach(Theme.allCases) { theme in
                        ThemeCard(theme: theme,
                                  active: settings.effectiveTheme == theme,
                                  unlocked: theme.isFree || license.isPro) { onOpen(theme) }
                    }
                }
                .padding(28)
            }
        }
        .sheet(isPresented: $state.showSettings) {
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
                ThemePreview(theme: theme)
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

    var body: some View {
        ZStack {
            if let wallpaper = WallpaperManager.thumbnail(for: theme, maxPixels: maxPixels) {
                Image(nsImage: wallpaper).resizable().aspectRatio(contentMode: .fill)
            } else {
                ThemeArt(scene: theme.scene, time: time)
            }
            if let effect = theme.effectScene { ThemeArt(scene: effect, time: time) }
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @Bindable private var settings = WeatherSettings.shared
    private let license = LicenseManager.shared
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    @State private var keyInput = ""
    @State private var keyRejected = false
    @State private var hasOriginalWallpaper = WallpaperManager.hasOriginal

    var body: some View {
        Form {
            Section("Overlay") {
                Picker("Weather layer", selection: $settings.layer) {
                    ForEach(OverlayLayer.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Max performance (60/120 FPS)", isOn: $settings.maxPerformance)
                if settings.isLowPower {
                    Label("Low Power Mode is on: 20 FPS and half the particles.", systemImage: "battery.25percent")
                        .foregroundStyle(.secondary)
                }
            }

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

            Section("Dock detection") {
                if accessibilityTrusted {
                    Label("Exact Dock position (Accessibility allowed)", systemImage: "checkmark.circle.fill")
                } else {
                    LabeledContent("Exact Dock position") {
                        Button("Allow Accessibility…") {
                            AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                        }
                    }
                }
            }

            Section("Keyboard shortcuts") {
                LabeledContent("Show or hide CozyMacWeather", value: "⌃⌥⌘W")
                LabeledContent("Pause the weather", value: "⌃⌥⌘L")
                LabeledContent("Save in Theme Studio", value: "⌘S or ⌃S")
            }

            Section("License") {
                if license.isPro {
                    LabeledContent("Status") { Badge(text: "UNLIMITED", color: .orange) }
                    if license.licenseKey != nil {
                        Button("Remove License from This Mac", role: .destructive) { license.deactivate() }
                    }
                } else {
                    LabeledContent("Status", value: "Free — Rain theme")
                    UnlockPanel(message: "Unlock every theme, desktop toy and future theme.")
                    HStack {
                        TextField("License key", text: $keyInput, prompt: Text("CMW1-…"))
                            .onSubmit(activate)
                        Button("Activate", action: activate).disabled(keyInput.isEmpty)
                    }
                    if keyRejected {
                        Text("That key isn't valid — paste it exactly as shown after checkout.").foregroundStyle(.red)
                    }
                }
                #if DEBUG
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
        keyRejected = !license.activate(key: keyInput)
        if !keyRejected { keyInput = "" }
    }
}
