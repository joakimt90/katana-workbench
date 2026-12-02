import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var library: LibraryStore
    @State private var selection: String?

    private var selectedImport: ImportedLiveset? {
        guard let selection, selection.hasPrefix("import:") else { return nil }
        return library.livesets.first { "import:\($0.id)" == selection }
    }

    private var selectedCatalog: CatalogSet? {
        guard let selection, selection.hasPrefix("catalog:") else { return nil }
        return CatalogSet.official.first { "catalog:\($0.id)" == selection }
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("My livesets") {
                    ForEach(library.livesets) { item in
                        Label(item.filename, systemImage: "waveform")
                            .tag("import:\(item.id)")
                    }
                }
                Section("Explore official sounds") {
                    ForEach(CatalogSet.official) { item in
                        Label(item.title, systemImage: "music.note.list")
                            .tag("catalog:\(item.id)")
                    }
                }
            }
            .navigationTitle("Katana Workbench")
            .navigationSplitViewColumnWidth(min: 235, ideal: 265)
            .toolbar {
                Button { library.showImportPanel() } label: {
                    Label("Import .tsl", systemImage: "square.and.arrow.down")
                }
                .help("Import a BOSS Tone Studio liveset")
            }
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if let item = selectedImport {
                    importedDetail(item)
                } else if let item = selectedCatalog {
                    catalogDetail(item)
                } else {
                    welcome
                }
                Spacer(minLength: 12)
                slotGuide
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .alert("Library issue", isPresented: Binding(
            get: { library.errorMessage != nil },
            set: { if !$0 { library.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { library.errorMessage = nil }
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Your sounds, in one place").font(.largeTitle.bold())
            Text("Import BOSS Tone Studio .tsl livesets to browse their tones and keep an exact copy. Explore the official MkII collections on the left for more sounds.")
                .foregroundStyle(.secondary)
            Button("Import .tsl liveset…") { library.showImportPanel() }
                .buttonStyle(.borderedProminent)
            Text("Amp transfer requires a working BOSS Tone Studio connection. This version does not write to the amp over USB.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private func importedDetail(_ item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(item.filename).font(.largeTitle.bold())
            Text("\(item.toneNames.count) tones · \(item.device)")
                .foregroundStyle(.secondary)
            if !item.device.localizedCaseInsensitiveContains("KATANA") || !item.device.localizedCaseInsensitiveContains("MkII") {
                Label("Check compatibility with Katana MkII before loading", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Button("Export original .tsl…") { library.showExportPanel(for: item) }
            Divider()
            Text("Sounds").font(.title2.bold())
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(item.toneNames.enumerated()), id: \.offset) { index, name in
                        HStack(spacing: 12) {
                            Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                            Text(name)
                            Spacer()
                        }
                        .padding(10)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
        }
    }

    private func catalogDetail(_ item: CatalogSet) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(item.title).font(.largeTitle.bold())
            Text(item.detail).foregroundStyle(.secondary)
            Text("Official BOSS Tone Central collection for Katana MkII. Open it to hear examples and see the listed tones. BOSS Tone Studio handles downloads; after its connection works, export the liveset as .tsl and import it here.")
            Button("Open at BOSS Tone Central") { NSWorkspace.shared.open(item.url) }
                .buttonStyle(.borderedProminent)
            Text("These links are a sound catalogue. The preset files are not bundled in this app.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }

    private var slotGuide: some View {
        VStack(alignment: .leading, spacing: 10) {
            Divider()
            Text("On the amp: 4 saved slots").font(.headline)
            HStack(spacing: 8) {
                ForEach(["A · CH1", "A · CH2", "B · CH1", "B · CH2"], id: \.self) { slot in
                    Text(slot)
                        .frame(maxWidth: .infinity)
                        .padding(9)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                }
            }
            Text("FS-6: use a stereo TRS cable from A+B to the amp. Switch A selects Bank A/B; switch B selects CH1/CH2. Your mono cable in A carries only one switch. These functions are fixed on Katana-50 MkII.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}
