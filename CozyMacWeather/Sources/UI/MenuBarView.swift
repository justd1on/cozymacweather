import ApplicationServices
import SwiftUI

struct MenuBarView: View {
    @Bindable private var settings = WeatherSettings.shared
    @State private var accessibilityTrusted = AXIsProcessTrusted()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(WeatherMode.allCases) { mode in
                    ModeTile(mode: mode, selected: settings.mode == mode) { settings.mode = mode }
                }
            }

            Picker("Layer", selection: $settings.layer) {
                ForEach(OverlayLayer.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            toys

            LabeledSlider(title: "Intensity", systemImage: "dial.medium", value: $settings.intensity, range: 0.1...1)
            LabeledSlider(title: "Wind", systemImage: "wind", value: $settings.wind, range: -1...1)

            HStack(spacing: 16) {
                Toggle("Accumulate", isOn: $settings.accumulation)
                Toggle("Melt", isOn: $settings.melting).disabled(!settings.accumulation)
                Toggle("Xmas Frame", isOn: $settings.christmasFrame)
                Spacer(minLength: 0)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Toggle("Max Performance (60/120 FPS)", isOn: $settings.maxPerformance)
                .toggleStyle(.switch)
                .controlSize(.small)

            if !accessibilityTrusted {
                Button {
                    AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
                } label: {
                    Label("Exact Dock detection (Accessibility)…", systemImage: "dock.rectangle")
                        .font(.caption)
                }
                .buttonStyle(.link)
            }

            Divider()

            HStack {
                Text("⌃⌥⌘L pauses anywhere").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.controlSize(.small)
            }
        }
        .padding(16)
        .frame(width: 320)
        .onAppear { accessibilityTrusted = AXIsProcessTrusted() }
    }

    private var toys: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Desktop Toys").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button { DesktopToysEngine.request(.tree) } label: { Label("Tree", systemImage: "tree.fill") }
                Button { DesktopToysEngine.request(.cableCar) } label: { Label("Cable Car", systemImage: "cablecar.fill") }
            }
            .controlSize(.small)
            Text("Drag along the bottom drift to roll a snowball, stack three for a snowman, throw one to knock it down. A snowplow clears deep drifts.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var header: some View {
        HStack {
            Label("CozyMacWeather", systemImage: "cloud.snow.fill")
                .font(.headline)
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
}

private struct ModeTile: View {
    let mode: WeatherMode
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: mode.symbol).font(.system(size: 17))
                Text(mode.title).font(.system(size: 10, weight: .medium)).lineLimit(1)
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.05),
                        in: RoundedRectangle(cornerRadius: 8))
            .overlay(alignment: .topTrailing) {
                if mode.isPro {
                    Image(systemName: "lock.fill").font(.system(size: 8)).foregroundStyle(.secondary).padding(4)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
