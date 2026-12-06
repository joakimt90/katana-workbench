import SwiftUI

struct AmpControlsView: View {
    @ObservedObject var connection: AmpConnection
    var compact = false
    var showConnection: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 14) {
            if compact {
                HStack {
                    Text("Amp controls").font(.headline)
                    Spacer()
                    Text(connection.currentName ?? "Disconnected")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            } else {
                Text("Amp controls").font(.title2.bold())
                Text(connection.issue?.line ?? connection.status).font(.headline)
                Text(connection.detail).font(.callout).foregroundStyle(.secondary)
            }
            if connection.currentName == nil {
                Label("Connect amp to enable", systemImage: "cable.connector")
                    .font(compact ? .callout : .body)
                    .foregroundStyle(.secondary)
                if compact, let showConnection {
                    Button("Open Connection", action: showConnection)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            } else if let controls = connection.controls {
                if !compact {
                    Label("Each slider writes to the amp as soon as you let go", systemImage: "exclamationmark.triangle")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Warning: each slider writes to the amp as soon as you let go")
                } else {
                    Text("Sliders write when released · effects switch immediately")
                        .font(.caption).foregroundStyle(.secondary)
                }
                VStack(spacing: compact ? 5 : 8) {
                    ForEach(Array(zip(["Gain", "Bass", "Middle", "Treble", "Presence", "Channel volume"], [18, 20, 21, 22, 23, 24])), id: \.0) { label, offset in
                        ControlRow(title: label, value: Int(controls[offset]), busy: connection.checking,
                                   tint: offset == 18 ? .orange : offset == 24 ? .teal : .accentColor,
                                   compact: compact) {
                            connection.setControl(offset: offset, value: $0)
                        }
                    }
                }
                .padding(compact ? 8 : 12)
                .frame(maxWidth: compact ? .infinity : 540)
                .background(.teal.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                if !connection.effects.isEmpty {
                    Text("Effects").font(compact ? .caption.weight(.semibold) : .headline)
                    if compact {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 5) {
                            effectToggles
                        }
                    } else {
                        HStack(spacing: 8) { effectToggles }
                    }
                }
                if !compact {
                    Text("Changes apply to the current temporary tone, not to the saved channels. Effect switches write at once. Detailed effect parameters are not available here.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if connection.currentName != nil {
                HStack {
                    Text("Read the amp to load its controls.").font(.callout).foregroundStyle(.secondary)
                    Button("Read amp") { connection.check(reportErrors: false) }
                        .controlSize(.small)
                        .disabled(connection.checking)
                }
            }
        }
        .frame(width: compact ? 320 : nil, alignment: .leading)
        .padding(compact ? 12 : 0)
    }

    @ViewBuilder
    private var effectToggles: some View {
        ForEach(AmpConnection.effectOffsets, id: \.0) { name, _ in
            let enabled = connection.effects[name] ?? false
            Toggle(name, isOn: Binding(get: { enabled }, set: { connection.setEffect(name, enabled: $0) }))
                .toggleStyle(.button)
                .buttonStyle(.bordered)
                .tint(enabled ? .teal : .secondary)
                .controlSize(.small)
                .accessibilityValue(enabled ? "On" : "Off")
                .disabled(connection.checking)
        }
    }
}

private struct ControlRow: View {
    let title: String
    let value: Int
    let busy: Bool
    let tint: Color
    var compact = false
    let apply: (Int) -> Void
    @State private var draft: Double = 0
    var body: some View {
        HStack(spacing: compact ? 5 : 8) {
            Text(title).frame(width: compact ? 83 : 110, alignment: .leading)
            Slider(value: $draft, in: 0...100, onEditingChanged: { editing in
                if !editing { apply(Int(draft.rounded())) }
            })
                .controlSize(.small)
                .tint(tint)
                .accessibilityLabel(title)
            Text("\(Int(draft.rounded()))").monospacedDigit().frame(width: 28, alignment: .trailing)
        }
        .disabled(busy)
        .onAppear { draft = Double(value) }
        .onChange(of: value) { _, value in draft = Double(value) }
    }
}
