import SwiftUI

struct ConnectionSetupView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    let metalTest: ImportedLiveset?
    let loadTest: (ImportedLiveset) -> Void
    @State private var showsDetails = false
    @State private var showsToneAudit = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Connection").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 10) {
                    Label(connection.checking ? "Checking Katana…" : connection.currentName == nil ? (connection.issue?.line ?? "Katana not connected") : "Katana connected",
                          systemImage: connection.currentName == nil ? "cable.connector" : "checkmark.circle.fill")
                        .font(.headline)
                        .foregroundStyle(connection.currentName == nil ? Color.secondary : Color.brandOrange)
                    if connection.currentName == nil {
                        if connection.issue == nil || connection.issue == .unplugged {
                            VStack(alignment: .leading, spacing: 8) {
                                setupStep(1, "Switch on the Katana-50 MkII.")
                                setupStep(2, "Connect its USB cable.")
                                setupStep(3, "Try connecting again.")
                            }
                        } else {
                            Text("Follow the message above, then try again.")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(connection.status).foregroundStyle(.secondary)
                    }
                    HStack {
                        Button(connection.currentName == nil ? "Retry connection" : "Read amp") {
                            connection.check(reportErrors: false)
                        }
                        .buttonStyle(.borderedProminent)
                        Button("Amp controls") {
                            withAnimation { proxy.scrollTo("amp-controls", anchor: .top) }
                        }
                        .disabled(connection.currentName == nil)
                        if connection.restoreURL != nil {
                            Button("Restore previous tone") { connection.restore() }
                                .disabled(connection.currentName == nil)
                                .help(connection.currentName == nil ? "Connect amp to enable" : "Restore the previous temporary tone")
                        }
                    }
                    .disabled(connection.checking)
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
                if connection.currentName != nil {
                    Divider()
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Test a metal tone · 5150").font(.title2.bold())
                        if let metalTest {
                            Text("Loads a temporary tone from High Gain Tones. Your four saved channels stay unchanged.")
                            Button(connection.checking ? "Working…" : "Load 5150 on amp") { loadTest(metalTest) }
                                .buttonStyle(.borderedProminent)
                                .disabled(!connection.canLoad)
                                .help(connection.checking ? "Amp is busy" : "Load the 5150 tone on the amp")
                        } else {
                            Text("Import High Gain Tones.tsl to use this shortcut, or select another tone in Livesets.")
                        }
                        Text("Start with MASTER low, play, then raise it comfortably. Loading changes the current sound immediately. Saved channels are untouched; this temporary tone is lost when another channel is selected or the amp is powered off.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Preset audit").font(.title2.bold())
                    Text("Check imported files locally, then optionally read back unique Patch_1 blocks on the amp. No guitar playing is needed.")
                        .foregroundStyle(.secondary)
                    Button("Open tone audit…") { showsToneAudit = true }
                }
                Divider()
                AmpControlsView(connection: connection)
                    .id("amp-controls")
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
        .sheet(isPresented: $showsToneAudit) {
            ToneAuditView(library: library, connection: connection)
        }
    }

    private func setupStep(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text("\(number)")
                .font(.caption.bold())
                .frame(width: 20, height: 20)
                .background(Color.brandOrange.opacity(0.16), in: Circle())
            Text(text).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
