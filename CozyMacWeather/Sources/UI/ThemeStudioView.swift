import ApplicationServices
import SwiftUI

enum StudioPage: Hashable {
    case theme(Theme)
    case settings
}

/// Which page Theme Studio shows; other windows (the upgrade prompt) can jump to a page.
@MainActor @Observable
final class StudioNavigation {
    static let shared = StudioNavigation()
    var page: StudioPage = .theme(WeatherSettings.shared.theme)
}

/// The app's main window: every theme in the sidebar, the chosen theme's page on the right.
struct ThemeStudioView: View {
    @Bindable private var navigation = StudioNavigation.shared
    private let settings = WeatherSettings.shared
    private let license = LicenseManager.shared

    var body: some View {
        NavigationSplitView {
            List(selection: Binding($navigation.page)) {
                Section("Themes") {
                    ForEach(Theme.allCases) { theme in
                        ThemeRow(theme: theme, active: settings.effectiveTheme == theme, unlocked: theme.isFree || license.isPro)
                            .tag(StudioPage.theme(theme))
                    }
                }
                Section {
                    Label("Settings", systemImage: "gearshape").tag(StudioPage.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 280)
            .safeAreaInset(edge: .bottom) { sidebarFooter }
        } detail: {
            switch navigation.page {
            case .theme(let theme): ThemePage(theme: theme).id(theme)
            case .settings: SettingsPage()
            }
        }
    }

    private var sidebarFooter: some View {
        HStack {
            Button {
                WeatherSettings.shared.isPaused.toggle()
            } label: {
                Label(settings.isPaused ? "Resume" : "Pause", systemImage: settings.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderless)
            .help("⌃⌥⌘L")
            Spacer()
            if license.isPro { Badge(text: "UNLIMITED", color: .orange) }
        }
        .padding(12)
    }
}

private struct ThemeRow: View {
    let theme: Theme
    let active: Bool
    let unlocked: Bool

    var body: some View {
        HStack(spacing: 9) {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(LinearGradient(colors: theme.colors, startPoint: .top, endPoint: .bottom))
                .frame(width: 22, height: 22)
                .overlay(Image(systemName: theme.symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white))
            Text(theme.title)
            Spacer()
            if active {
                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.tint)
            } else if !theme.isAvailable {
                Text("SOON").font(.system(size: 9, weight: .heavy)).foregroundStyle(.secondary)
            } else if theme.isFree {
                Text("FREE").font(.system(size: 9, weight: .heavy)).foregroundStyle(.green)
            } else if !unlocked {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Theme page

private struct ThemePage: View {
    let theme: Theme
    @Bindable private var settings = WeatherSettings.shared
    private let license = LicenseManager.shared

    private var locked: Bool { !theme.isFree && !license.isPro }
    private var active: Bool { settings.effectiveTheme == theme }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                banner
                if !theme.isAvailable {
                    comingSoon
                    if !license.isPro { UnlockPanel(message: "Unlimited members get every new theme automatically.") }
                } else {
                    if locked { UnlockPanel(message: "\(theme.title) is part of CozyMacWeather Unlimited.") }
                    if !active && !locked {
                        Label("Use this theme to adjust it.", systemImage: "info.circle").font(.callout).foregroundStyle(.secondary)
                    }
                    controls
                        .disabled(!active)
                        .opacity(active ? 1 : 0.45)
                }
            }
            .padding(24)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle(theme.title)
    }

    private var banner: some View {
        ZStack(alignment: .bottomLeading) {
            ThemeArt(scene: theme.scene)
            LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .center, endPoint: .bottom)
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    if theme.isFree {
                        Badge(text: "FREE", color: .green)
                    } else if theme.isAvailable {
                        Badge(text: "UNLIMITED", color: .orange)
                    } else {
                        Badge(text: "COMING SOON", color: .gray)
                    }
                    Text(theme.title).font(.system(size: 30, weight: .bold, design: .rounded))
                    Text(theme.tagline).font(.callout).opacity(0.9)
                        .frame(maxWidth: 380, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 16)
                if theme.isAvailable && !locked {
                    if active {
                        Label("Active", systemImage: "checkmark.circle.fill")
                            .font(.callout.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(.ultraThinMaterial, in: Capsule())
                    } else {
                        Button("Use This Theme") { settings.theme = theme }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                } else {
                    Image(systemName: "lock.fill")
                        .font(.title3)
                        .padding(10)
                        .background(.ultraThinMaterial, in: Circle())
                }
            }
            .foregroundStyle(.white)
            .padding(20)
        }
        .frame(height: 220)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    /// Placeholder for themes that don't exist yet.
    private var comingSoon: some View {
        VStack(spacing: 10) {
            Image(systemName: "paintbrush.pointed").font(.system(size: 30)).foregroundStyle(.secondary)
            Text("This theme is still being designed").font(.title3.weight(.semibold))
            Text("Its settings will appear here once it's ready.").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 200)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(.quaternary, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
    }

    @ViewBuilder private var controls: some View {
        switch theme {
        case .rain:
            GroupBox("Rain") {
                VStack(spacing: 10) {
                    LabeledSlider(title: "Intensity", systemImage: "dial.medium", value: $settings.intensity, range: 0...1)
                    LabeledSlider(title: "Wind", systemImage: "wind", value: $settings.wind, range: -1...1)
                    SwitchRow(title: "Water runs down your windows", systemImage: "drop.fill", isOn: $settings.accumulation)
                }
                .padding(8)
            }
        case .christmas:
            GroupBox("Snowfall") {
                VStack(spacing: 10) {
                    LabeledSlider(title: "Intensity", systemImage: "dial.medium", value: $settings.intensity, range: 0...1)
                    LabeledSlider(title: "Wind", systemImage: "wind", value: $settings.wind, range: -1...1)
                    SwitchRow(title: "Snow piles up on windows & Dock", systemImage: "square.stack.3d.up.fill", isOn: $settings.accumulation)
                    SwitchRow(title: "Drifts slowly melt", systemImage: "thermometer.sun", isOn: $settings.melting)
                        .disabled(!settings.accumulation)
                    SwitchRow(title: "Christmas frame around the screen", systemImage: "gift.fill", isOn: $settings.christmasFrame)
                }
                .padding(8)
            }
            GroupBox("Desktop Toys") {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        toyButton("Tree", "tree.fill") { DesktopToysEngine.request(.tree) }
                        toyButton("Cable Car", "cablecar.fill") { DesktopToysEngine.request(.cableCar) }
                        toyButton("Snowplow", "truck.pickup.side.fill") { DesktopToysEngine.request(.snowplow) }
                        toyButton("Cloud", "cloud.snow.fill") { DesktopToysEngine.beginDrawingCloud() }
                    }
                    Text("Cloud: drag out a snow cloud, scroll over it to change the snowfall, click it for options. "
                         + "Drag along a snow drift to roll a snowball; stack three for a snowman.")
                        .font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
            }
        default:
            EmptyView()
        }
    }

    private func toyButton(_ title: String, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage).font(.system(size: 17))
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .buttonStyle(.bordered)
    }
}

// MARK: - Settings

private struct SettingsPage: View {
    @Bindable private var settings = WeatherSettings.shared
    private let license = LicenseManager.shared
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    @State private var keyInput = ""
    @State private var keyRejected = false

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
                LabeledContent("Open Theme Studio", value: "⌃⌥⌘W")
                LabeledContent("Pause the weather", value: "⌃⌥⌘L")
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
        .navigationTitle("Settings")
        .onAppear { accessibilityTrusted = AXIsProcessTrusted() }
    }

    private func activate() {
        keyRejected = !license.activate(key: keyInput)
        if !keyRejected { keyInput = "" }
    }
}
