import ApplicationServices
import SwiftUI

struct MenuBarView: View {
    @Bindable private var settings = WeatherSettings.shared
    private let license = LicenseManager.shared
    @State private var accessibilityTrusted = AXIsProcessTrusted()
    @State private var upsell: String?
    @State private var showKeyField = false
    @State private var keyInput = ""
    @State private var keyRejected = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(WeatherMode.allCases) { mode in
                    let locked = mode.isPro && !license.isPro
                    ModeTile(mode: mode, selected: settings.effectiveMode == mode, locked: locked) {
                        if locked {
                            upsell = "\(mode.title) is part of CozyMacWeather Pro."
                        } else {
                            settings.mode = mode
                            upsell = nil
                        }
                    }
                }
            }

            if let upsell, !license.isPro {
                Label(upsell, systemImage: "sparkles").font(.caption).foregroundStyle(.orange)
            }

            Picker("Layer", selection: $settings.layer) {
                ForEach(OverlayLayer.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            toys

            LabeledSlider(title: "Intensity", systemImage: "dial.medium", value: $settings.intensity, range: 0...1)
            LabeledSlider(title: "Wind", systemImage: "wind", value: $settings.wind, range: -1...1)

            VStack(spacing: 6) {
                SwitchRow(title: "Snow piles up on windows & Dock", systemImage: "square.stack.3d.up.fill", isOn: $settings.accumulation)
                SwitchRow(title: "Drifts slowly melt", systemImage: "drop.fill", isOn: $settings.melting)
                    .disabled(!settings.accumulation)
                SwitchRow(title: "Christmas frame", systemImage: "gift.fill", isOn: $settings.christmasFrame)
                SwitchRow(title: "Max performance (60/120 FPS)", systemImage: "speedometer", isOn: $settings.maxPerformance)
            }

            if settings.isLowPower {
                Label("Low Power Mode: 20 FPS, half the particles", systemImage: "battery.25percent")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if !accessibilityTrusted {
                Button {
                    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                } label: {
                    Label("Exact Dock detection (Accessibility)…", systemImage: "dock.rectangle").font(.caption)
                }
                .buttonStyle(.link)
            }

            if !license.isPro { unlock }

            Divider()
            footer
        }
        .padding(16)
        .frame(width: 330)
        .onAppear { accessibilityTrusted = AXIsProcessTrusted() }
    }

    private var header: some View {
        HStack {
            Label("CozyMacWeather", systemImage: "cloud.snow.fill").font(.headline)
            if license.isPro {
                Text("PRO")
                    .font(.system(size: 9, weight: .bold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.orange.gradient, in: Capsule())
                    .foregroundStyle(.white)
            }
            Spacer()
            Button {
                settings.isPaused.toggle()
            } label: {
                Image(systemName: settings.isPaused ? "play.fill" : "pause.fill")
            }
            .buttonStyle(.borderless)
            .help(settings.isPaused ? "Resume" : "Pause")
        }
    }

    private var toys: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text("Desktop Toys").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if !license.isPro { Image(systemName: "lock.fill").font(.system(size: 9)).foregroundStyle(.secondary) }
            }
            HStack(spacing: 6) {
                toyButton("Tree", "tree.fill", .tree)
                toyButton("Cable Car", "cablecar.fill", .cableCar)
                toyButton("Snowplow", "truck.pickup.side.fill", .snowplow)
                toyButton("Cloud", "cloud.snow.fill") { DesktopToysEngine.beginDrawingCloud() }
            }
            .disabled(!license.isPro)
            Text(license.isPro
                 ? "Cloud: drag out a snow cloud, scroll over it to change the snowfall, click it for options. Drag along the bottom drift to roll a snowball, stack three for a snowman."
                 : "Pro: snowballs & snowmen, a snowplow, Christmas trees and the notch cable car.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func toyButton(_ title: String, _ systemImage: String, _ request: ToyRequest) -> some View {
        toyButton(title, systemImage) { DesktopToysEngine.request(request) }
    }

    private func toyButton(_ title: String, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage).font(.system(size: 15))
                Text(title).font(.system(size: 10, weight: .medium))
            }
            .frame(maxWidth: .infinity, minHeight: 40)
        }
        .buttonStyle(.bordered)
    }

    private var unlock: some View {
        VStack(spacing: 8) {
            Button {
                license.openCheckout()
            } label: {
                Label("Unlock All Effects — $10", systemImage: "lock.open.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            if showKeyField {
                HStack {
                    TextField("CMW1-…", text: $keyInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(activate)
                    Button("Activate", action: activate).disabled(keyInput.isEmpty)
                }
                .controlSize(.small)
                if keyRejected {
                    Text("That key isn't valid — paste it exactly as shown after checkout.")
                        .font(.caption2).foregroundStyle(.red)
                }
            } else {
                Button("Already purchased? Enter your license key") { showKeyField = true }
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
        Text("⌃⌥⌘W opens this window · ⌃⌥⌘L pauses the weather").font(.caption).foregroundStyle(.secondary)
        HStack {
            #if DEBUG
            Toggle("Pro (debug)", isOn: Binding(get: { license.isPro }, set: { license.debugOverride = $0 }))
                .toggleStyle(.switch)
                .controlSize(.mini)
                .font(.caption2)
                .foregroundStyle(.orange)
            #endif
            Spacer()
            if license.licenseKey != nil {
                Button("Deactivate") { license.deactivate() }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help("Remove the license from this Mac")
            }
            Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
        }
        }
    }

    private func activate() {
        keyRejected = !license.activate(key: keyInput)
        if !keyRejected {
            keyInput = ""
            showKeyField = false
            upsell = nil
        }
    }
}

private struct ModeTile: View {
    let mode: WeatherMode
    let selected: Bool
    let locked: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: mode.symbol).font(.system(size: 17))
                Text(mode.title).font(.system(size: 10, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .opacity(locked ? 0.55 : 1)
            .background(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                if locked {
                    Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(.secondary).padding(4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(locked ? "\(mode.title) — Pro" : mode.title)
    }
}

private struct SwitchRow: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage).font(.callout)
            Spacer()
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

private struct LabeledSlider: View {
    let title: String
    let systemImage: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage).font(.callout).frame(width: 96, alignment: .leading)
            Slider(value: $value, in: range).controlSize(.small)
        }
    }
}
