import SwiftUI

struct AmpControlsView: View {
    @ObservedObject var connection: AmpConnection
    var body: some View {
        VStack(alignment:.leading,spacing:14) {
            Text("Amp controls").font(.title2.bold())
            Text(connection.status).font(.headline)
            Text(connection.detail).font(.callout).foregroundStyle(.secondary)
            HStack {
                Button("Read amp") { connection.check() }
                Button("Restore previous tone") { connection.restore() }
                    .disabled(connection.restoreURL == nil)
            }
            .disabled(connection.checking)
            Toggle("Keep volume", isOn: $connection.keepVolume)
                .disabled(connection.checking)
            Text("Preserves channel volume on preset loads. Different models, gain and effects can still sound louder or quieter. Restore uses the backup’s volume.")
                .font(.caption).foregroundStyle(.secondary)
            if let controls = connection.controls {
                ForEach(Array(zip(["Gain","Bass","Middle","Treble","Presence","Channel volume"],[18,20,21,22,23,24])),id:\.0) { label,offset in
                    ControlRow(title:label,value:Int(controls[offset]),busy:connection.checking) { connection.setControl(offset:offset,value:$0) }
                }
            }
            if !connection.effects.isEmpty {
                Divider()
                Text("Effects").font(.headline)
                ForEach(AmpConnection.effectOffsets, id: \.0) { name,_ in
                    Toggle(name,isOn:Binding(get:{ connection.effects[name] ?? false },set:{ connection.setEffect(name,enabled:$0) }))
                        .disabled(connection.checking)
                }
            }
            Text("Changes apply to the current temporary tone. Saved-channel writing and detailed effect parameters are not implemented yet.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ControlRow: View {
    let title: String
    let value: Int
    let busy: Bool
    let apply: (Int) -> Void
    @State private var draft: Double = 0
    var body: some View {
        HStack {
            Text(title).frame(width:110,alignment:.leading)
            Slider(value:$draft,in:0...100,step:1,onEditingChanged:{ editing in if !editing { apply(Int(draft)) } })
                .accessibilityLabel(title)
            Text("\(Int(draft))").monospacedDigit().frame(width:32)
        }
        .disabled(busy)
        .onAppear { draft = Double(value) }
        .onChange(of:value) { _,value in draft = Double(value) }
    }
}
