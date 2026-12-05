import SwiftUI

struct AmpControlsView: View {
    @ObservedObject var connection: AmpConnection
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Amp controls").font(.title2.bold())
            Text(connection.issue?.line ?? connection.status).font(.headline)
            Text(connection.detail).font(.callout).foregroundStyle(.secondary)
            if let controls = connection.controls {
                Label("Each slider writes to the amp as soon as you let go", systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Warning: each slider writes to the amp as soon as you let go")
                VStack(spacing: 8) {
                    ForEach(Array(zip(["Gain", "Bass", "Middle", "Treble", "Presence", "Channel volume"], [18, 20, 21, 22, 23, 24])), id: \.0) { label, offset in
                        ControlRow(title: label, value: Int(controls[offset]), busy: connection.checking,
                                   tint: offset == 18 ? .orange : offset == 24 ? .teal : .accentColor) {
                            connection.setControl(offset: offset, value: $0)
                        }
                    }
                }
                .padding(12)
                .frame(maxWidth: 540)
                .background(.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
            }
            if !connection.effects.isEmpty {
                Text("Effects").font(.headline)
                HStack(spacing: 8) {
                    ForEach(AmpConnection.effectOffsets, id: \.0) { name, _ in
                        let enabled = connection.effects[name] ?? false
                        Toggle(name, isOn: Binding(get: { enabled }, set: { connection.setEffect(name, enabled: $0) }))
                            .toggleStyle(.button)
                            .buttonStyle(.bordered)
                            .tint(enabled ? .teal : .secondary)
                            .accessibilityValue(enabled ? "On" : "Off")
                    }
                }
                .controlSize(.small)
                .disabled(connection.checking)
            }
            Text("Changes apply to the current temporary tone, not to the saved channels. Effect switches write at once. Detailed effect parameters are not available here.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ControlRow: View {
    let title: String
    let value: Int
    let busy: Bool
    let tint: Color
    let apply: (Int) -> Void
    @State private var draft: Double = 0
    var body: some View {
        HStack {
            Text(title).frame(width:110,alignment:.leading)
            Slider(value: $draft, in: 0...100, onEditingChanged: { editing in
                if !editing { apply(Int(draft.rounded())) }
            })
                .controlSize(.small)
                .tint(tint)
                .accessibilityLabel(title)
            Text("\(Int(draft.rounded()))").monospacedDigit().frame(width:32)
        }
        .disabled(busy)
        .onAppear { draft = Double(value) }
        .onChange(of:value) { _,value in draft = Double(value) }
    }
}
