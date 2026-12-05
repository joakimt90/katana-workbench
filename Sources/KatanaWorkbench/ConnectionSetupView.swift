import SwiftUI

struct ConnectionSetupView: View {
    @ObservedObject var connection: AmpConnection
    let metalTest: ImportedLiveset?
    let loadTest: (ImportedLiveset) -> Void
    let showControls: () -> Void
    @State private var showsDetails = false

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Connection").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 10) {
                    Label(connection.checking ? "Checking Katana…" : connection.currentName == nil ? (connection.issue?.line ?? "Katana not connected") : "Katana connected",
                          systemImage: connection.currentName == nil ? "cable.connector" : "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(connection.currentName == nil ? .orange : .green)
                    if connection.currentName == nil {
                        Text(connection.issue == nil || connection.issue == .unplugged
                             ? "1. Switch on the Katana-50 MkII.  2. Connect its USB cable.  3. Try again."
                             : "Follow the message above, then try again.")
                            .foregroundStyle(.secondary)
                    } else {
                        Text(connection.status).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button(connection.currentName == nil ? "Retry connection" : "Read amp") {
                            connection.check(reportErrors: false)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Amp controls", action: showControls).disabled(connection.currentName == nil)
                        Button("Restore previous tone") { connection.restore() }
                            .disabled(connection.restoreURL == nil || connection.currentName == nil)
                    }
                    .disabled(connection.checking)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                Divider()
                Text("Test a metal tone · 5150").font(.title2.bold())
                if let metalTest {
                    Text("Loads a temporary tone from High Gain Tones. Your four saved channels stay unchanged.")
                    Button(connection.checking ? "Working…" : "Load 5150 on amp") { loadTest(metalTest) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!connection.canLoad)
                        .help(connection.currentName == nil ? "Connect the amp to load" : "Load the 5150 tone on the amp")
                } else {
                    Text("Import High Gain Tones.tsl to use this shortcut, or select another tone in Livesets.")
                }
                Text("Start with MASTER low, play, then raise it comfortably. Loading changes the current sound immediately. Saved channels are untouched; this temporary tone is lost when another channel is selected or the amp is powered off.")
                    .font(.callout).foregroundStyle(.secondary)
                Divider()
                DisclosureGroup("Technical details", isExpanded: $showsDetails) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(connection.detail).font(.callout)
                        if let url = connection.restoreURL {
                            Text("Temporary tone backup: \(connection.restoreName ?? "previous tone") · \(connection.restoreDate.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "time unknown")")
                            Text(url.lastPathComponent).textSelection(.enabled)
                        }
                        Text("Direct loading and controls are verified for Katana-50 MkII. Other generations are rejected. Saved-channel writing has been tested with a simulated amp, but not yet on a real amp.")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.top, 6)
                }
            }
            .frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}
