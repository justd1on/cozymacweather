import SwiftUI

struct SwitchRow: View {
    let title: String
    let systemImage: String
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage)
            Spacer()
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch).controlSize(.small)
        }
    }
}

struct LabeledSlider: View {
    let title: String
    let systemImage: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        HStack {
            Label(title, systemImage: systemImage).frame(width: 110, alignment: .leading)
            Slider(value: $value, in: range).controlSize(.small)
        }
    }
}

/// Checkout button with the price terms, shown wherever something is locked.
struct UnlockPanel: View {
    let message: String
    private let license = LicenseManager.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(message, systemImage: "lock.fill").font(.callout.weight(.medium))
            Button {
                license.openCheckout()
            } label: {
                Label("Unlock Unlimited — $5 for your first month", systemImage: "lock.open.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(.orange)
            Text(LicenseManager.priceTerms).font(.caption).foregroundStyle(.secondary)
            Divider().padding(.vertical, 2)
            Button {
                license.openCheckout(family: true)
            } label: {
                Label("Family Pack — one key for up to 5 Macs, $10 for your first month", systemImage: "person.3.fill")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Text(LicenseManager.familyTerms).font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Small capsule label: FREE, UNLIMITED, COMING SOON.
struct Badge: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.system(size: 9, weight: .heavy))
            .tracking(0.6)
            .padding(.horizontal, 6).padding(.vertical, 2.5)
            .background(color.gradient, in: Capsule())
            .foregroundStyle(.white)
    }
}
