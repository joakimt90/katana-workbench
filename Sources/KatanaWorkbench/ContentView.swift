import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var library: LibraryStore
    @State private var selection: String? = "shelf:all"
    @State private var searchText = ""
    @State private var handoff: ImportedLiveset?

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
                    shelfView(String(selection.dropFirst(6)))
                } else if let item = selectedImport {
                    importedDetail(item)
                } else if let item = selectedCatalog {
                    catalogDetail(item)
                } else {
                    shelfView("all")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .sheet(item: $handoff) { item in
            toneStudioHandoff(item)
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

    private func shelfView(_ shelf: String) -> some View {
        SoundShelfView(library: library, shelf: shelf, searchText: $searchText,
            showLiveset: { item in searchText = ""; selection = "import:\(item.id)" },
            useInToneStudio: { handoff = $0 })
    }

    private func toneStudioHandoff(_ item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Use in BOSS Tone Studio").font(.title2.bold())
            Text(item.filename).font(.headline)
            Text("In Tone Studio, choose Librarian → Import → File. Select this liveset, or paste its file path into the file chooser using ⇧⌘G.")
            if let url = library.originalURL(for: item) {
                Text(url.path).font(.caption.monospaced()).textSelection(.enabled)
                HStack {
                    Button("Copy file path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.path, forType: .string)
                    }
                    Button("Show file in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Button("Open Tone Studio") {
                        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "jp.co.roland.BOSS-TONE-STUDIO-for-KATANA-MkII"),
                              NSWorkspace.shared.open(appURL) else {
                            handoff = nil
                            library.errorMessage = "BOSS Tone Studio for KATANA MkII could not be opened. Install it from BOSS, then try again."
                            return
                        }
                    }
                }
            } else {
                Label("The stored liveset file is missing. Import the original download again.", systemImage: "exclamationmark.triangle")
            }
            Text("This opens the app and locates the file. Importing and loading onto the amp happen in Tone Studio. Its File chooser has not worked in our checks on this Mac.")
                .font(.callout).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Done") { handoff = nil }.keyboardShortcut(.cancelAction) }
        }
        .padding(24)
        .frame(width: 590)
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
            HStack {
                Button("Use in Tone Studio…") { handoff = item }
                    .buttonStyle(.borderedProminent)
                Button("Export original .tsl…") { library.showExportPanel(for: item) }
                Button("All sounds") { searchText = ""; selection = "shelf:all" }
            }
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
