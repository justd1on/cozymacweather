import SwiftUI

/// Popover shown when a user-drawn cloud is clicked.
struct CloudControlsView: View {
    @State var intensity: Double
    let onChange: (Double) -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Snow cloud", systemImage: "cloud.snow.fill").font(.headline)
            HStack {
                Image(systemName: "cloud").foregroundStyle(.secondary)
                Slider(value: $intensity, in: 0.05...1)
                Image(systemName: "cloud.snow.fill").foregroundStyle(.secondary)
            }
            .onChange(of: intensity) { _, value in onChange(value) }
            Text("Tip: scroll over a cloud to change its snowfall, drag it to move it.")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(role: .destructive, action: onRemove) {
                Label("Remove cloud", systemImage: "trash")
            }
            .controlSize(.small)
        }
        .padding(14)
        .frame(width: 250)
    }
}
