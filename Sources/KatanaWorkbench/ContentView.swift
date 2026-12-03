import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var library: LibraryStore
    @State private var selection: String? = "shelf:all"
    @State private var searchText = ""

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
                Section("Sound library") {
                    Label("All sounds", systemImage: "square.grid.2x2")
                        .tag("shelf:all")
                    Label("Metal", systemImage: "bolt")
                        .tag("shelf:metal")
                    Label("Fuzz", systemImage: "waveform.path")
                        .tag("shelf:fuzz")
                    Label("Distortion", systemImage: "waveform")
                        .tag("shelf:distortion")
                    Label("Favorites", systemImage: "heart")
                        .tag("shelf:favorites")
                }
                Section("My livesets") {
                    if library.livesets.isEmpty {
                        Button("Import a liveset…") { library.showImportPanel() }
                            .buttonStyle(.borderless)
                    } else {
                        ForEach(library.livesets) { item in
                            Label(item.filename, systemImage: "waveform")
                                .tag("import:\(item.id)")
                        }
                    }
                }
                Section("BOSS Tone Central") {
                    ForEach(CatalogSet.official) { item in
                        Label(item.title, systemImage: "music.note.list")
                            .tag("catalog:\(item.id)")
                    }
                }
                Section("Amp") {
                    Label("Slots & FS-6", systemImage: "switch.2")
                        .tag("amp:setup")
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
            Group {
                if selection == "amp:setup" {
                    ampSetup
                } else if let selection, selection.hasPrefix("shelf:") {
                    SoundShelfView(library: library, shelf: String(selection.dropFirst(6)), searchText: $searchText)
                } else if let item = selectedImport {
                    importedDetail(item)
                } else if let item = selectedCatalog {
                    catalogDetail(item)
                } else {
                    SoundShelfView(library: library, shelf: "all", searchText: $searchText)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: selection) { _, newSelection in
            if newSelection?.hasPrefix("shelf:") != true && newSelection?.hasPrefix("import:") != true {
                searchText = ""
            }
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

    private func importedDetail(_ item: ImportedLiveset) -> some View {
        let tones = item.toneNames.enumerated().filter { searchText.isEmpty || $0.element.localizedCaseInsensitiveContains(searchText) }
        return VStack(alignment: .leading, spacing: 14) {
            Text(item.filename).font(.largeTitle.bold())
            Text("\(item.toneNames.count) tones · \(item.device)")
                .foregroundStyle(.secondary)
            if !item.device.localizedCaseInsensitiveContains("KATANA") || !item.device.localizedCaseInsensitiveContains("MkII") {
                Label("Check compatibility with Katana MkII before loading", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            Button("Export original .tsl…") { library.showExportPanel(for: item) }
            TextField("Find tones in this liveset", text: $searchText)
                .textFieldStyle(.roundedBorder)
            Divider()
            Text("Sounds").font(.title2.bold())
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(tones, id: \.offset) { index, name in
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

    private var ampSetup: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Amp slots & FS-6").font(.largeTitle.bold())
            Text("Your local sound library can hold many livesets. The Katana-50 MkII holds four saved tones at once; BOSS Tone Studio transfers them to these slots.")
                .foregroundStyle(.secondary)
            slotGuide
            Text("Amp transfer over USB is still unverified on this Mac because BOSS Tone Studio reports WRONG DEVICE.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}
