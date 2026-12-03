import SwiftUI
import AppKit

struct ConnectionSetupView: View {
    @ObservedObject var connection: AmpConnection
    let metalTest: ImportedLiveset?
    let prepareTest: (ImportedLiveset) -> Void
    let openStudio: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Connect & test").font(.largeTitle.bold())
                Text("1. Check the amp").font(.title3.bold())
                Text(connection.status).font(.headline)
                Text(connection.detail).foregroundStyle(.secondary)
                Button(connection.checking ? "Checking…" : "Check amp") { connection.check() }
                    .disabled(connection.checking)
                if !connection.ports.isEmpty {
                    Text("MIDI ports: \(connection.ports.joined(separator: ", "))")
                        .font(.caption).foregroundStyle(.secondary)
                    Text("Last check only. Check again after disconnecting or changing USB.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Divider()
                Text("2. Connect Tone Studio").font(.title3.bold())
                Text("Open BOSS Tone Studio for KATANA MkII. Choose KATANA for both MIDI IN and MIDI OUT; avoid mixing it with KATANA DAW CTRL. A successful amp check above does not establish the editor connection.")
                Button("Open Tone Studio", action: openStudio)
                Text("If WRONG DEVICE returns with matching ports, stop repeating cable setup: the editor handshake needs diagnosis. On this Mac, the amp answered the identity request while Tone Studio still rejected it.")
                    .font(.callout).foregroundStyle(.secondary)
                Divider()
                Text("3. Audition a metal tone").font(.title3.bold())
                if let metalTest {
                    Text("Test: 5150 · High Gain Tones").font(.headline)
                    Text("Prepare this file, import it in Tone Studio’s Librarian, then select 5150 to audition. Keep MASTER low for the first strum, then raise it comfortably. Do not press WRITE until you have backed up any saved slot you plan to replace.")
                    Button("Prepare 5150 test") { prepareTest(metalTest) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Text("Import the MkII High Gain Tones liveset to use our 5150 test. You can also choose any downloaded tone in My livesets.")
                }
                Text("Acceptance: hear the selected tone through the Katana, then verify it survives a power cycle only after saving it to an agreed, backed-up slot. This test has not passed yet.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
