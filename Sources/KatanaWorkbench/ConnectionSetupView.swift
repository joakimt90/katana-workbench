import SwiftUI

struct ConnectionSetupView: View {
    @ObservedObject var connection: AmpConnection
    let metalTest: ImportedLiveset?
    let loadTest: (ImportedLiveset) -> Void
    let showControls: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:16) {
                Text("Connection").font(.largeTitle.bold())
                Text("Connect USB and power on your Katana. Workbench reads and loads tones directly; Tone Studio is optional.")
                    .foregroundStyle(.secondary)
                Text(connection.issue?.line ?? connection.status).font(.headline)
                Text(connection.detail).font(.callout).foregroundStyle(.secondary)
                HStack {
                    Button("Read amp") { connection.check() }
                    Button("Amp controls",action:showControls)
                    Button("Restore previous tone") { connection.restore() }
                        .disabled(connection.restoreURL == nil || connection.currentName == nil)
                }
                .disabled(connection.checking)
                Divider()
                Text("Metal test · 5150").font(.title2.bold())
                if let metalTest {
                    Text("Load the 5150 tone from High Gain Tones. Workbench first backs up the current temporary tone, transfers the preset, then reads it back to verify. A failed transfer triggers a verified restore.")
                    Button(connection.checking ? "Working…" : "Load 5150 on amp") { loadTest(metalTest) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!connection.canLoad)
                        .help(connection.currentName == nil ? "Connect the amp to load" : "Load the 5150 tone on the amp")
                } else {
                    Text("Import High Gain Tones.tsl to use this shortcut, or select another tone in Livesets.")
                }
                Text("Start with MASTER low, play, then raise it comfortably. Loading changes the current sound immediately. Saved channels are untouched; this temporary tone is lost when another channel is selected or the amp is powered off.")
                    .font(.callout).foregroundStyle(.secondary)
                if let url = connection.restoreURL {
                    Text(connection.restoreName.map { name in
                        "Restore brings back \(name) (backup \(connection.restoreDate.map { AmpConnection.backupStamp($0) } ?? "time unknown")). File: \(url.lastPathComponent)"
                    } ?? "Previous tone backup: \(url.lastPathComponent)")
                        .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Divider()
                Text("Scope").font(.headline)
                Text("Direct loading and controls are verified for Katana-50 MkII. Presets for other generations are rejected. Send/Return is disabled during transfer because this model has no effects loop. Saving to the four saved channels (Slots & FS-6) follows the official Tone Studio protocol and is tested against a simulated amp, but has not yet been run on a real amp. Detailed effect parameters and automatic audio recording still need implementation.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth:.infinity,alignment:.leading)
        }
    }
}
