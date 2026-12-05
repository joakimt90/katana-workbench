import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var library: LibraryStore
    @State private var selection: String? = "shelf:all"
    @State private var searchText = ""
    private struct PreparedLiveset: Identifiable {
        let id = UUID()
        let item: ImportedLiveset
        let url: URL
        let tone: String?
    }
    @State private var handoff: PreparedLiveset?
    @State private var selectedTone: Int?
    @ObservedObject var connection: AmpConnection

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
                    Label("Connect & test", systemImage: "cable.connector")
                        .tag("amp:connect")
                    Label("Amp controls", systemImage: "slider.horizontal.3")
                        .tag("amp:controls")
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
                if selection == "amp:connect" {
                    ConnectionSetupView(connection: connection,
                        metalTest: library.livesets.first { $0.toneNames.contains("5150") },
                        loadTest: { item in
                            if let index = item.toneNames.firstIndex(of: "5150") { loadTone(item, index: index) }
                        }, showControls: { selection = "amp:controls" })
                } else if selection == "amp:controls" {
                    ScrollView { AmpControlsView(connection: connection) }
                } else if selection == "amp:setup" {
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
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NowPlayingBar(connection: connection, showSetup: { selection = "amp:connect" })
        }
        .task { connection.startMonitoring() }
        .sheet(item: $handoff) { item in
            toneStudioHandoff(item)
        }
        .onChange(of: selection) { _, newSelection in
            selectedTone = nil
            searchText = ""
        }
        .sheet(isPresented: Binding(
            get: { library.downloadImportReport != nil },
            set: { if !$0 { library.downloadImportReport = nil } }
        )) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Download import").font(.title2.bold())
                ScrollView {
                    Text(library.downloadImportReport ?? "")
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Done") { library.downloadImportReport = nil }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(24)
            .frame(width: 620, height: 420)
        }
        .alert("Workbench issue", isPresented: Binding(
            get: { library.errorMessage != nil || connection.errorMessage != nil },
            set: { if !$0 { library.errorMessage = nil; connection.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { library.errorMessage = nil; connection.errorMessage = nil }
        } message: {
            Text(connection.errorMessage ?? library.errorMessage ?? "")
        }
    }

    private func shelfView(_ shelf: String) -> some View {
        SoundShelfView(library: library, shelf: shelf, searchText: $searchText,
            showLiveset: { item in searchText = ""; selection = "import:\(item.id)" },
            useInToneStudio: { prepareHandoff($0) }, connection: connection, loadTone: loadTone)
    }

    private func loadTone(_ item: ImportedLiveset, index: Int) {
        do {
            guard let url = library.originalURL(for: item) else { throw KatanaError.message("The original liveset is missing. Reimport the download.") }
            connection.load(try Data(contentsOf:url), tone:index, toneID: item.toneID(at: index))
        } catch { library.errorMessage = error.localizedDescription }
    }

    private func prepareHandoff(_ item: ImportedLiveset, tone: String? = nil) {
        do {
            let url = try library.transferURL(for: item)
            handoff = PreparedLiveset(item: item, url: url, tone: tone)
        } catch {
            library.errorMessage = "Could not prepare the liveset: \(error.localizedDescription)"
        }
    }

    private func openToneStudio() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "jp.co.roland.BOSS-TONE-STUDIO-for-KATANA-MkII"), NSWorkspace.shared.open(url) else {
            handoff = nil
            library.errorMessage = "BOSS Tone Studio for KATANA MkII could not be opened."
            return
        }
    }

    private func toneStudioHandoff(_ prepared: PreparedLiveset) -> some View {
        let item = prepared.item
        let url = prepared.url
        return VStack(alignment: .leading, spacing: 16) {
            Text("Use in BOSS Tone Studio").font(.title2.bold())
            Text(item.filename).font(.headline)
            Text("In Tone Studio, choose Librarian → Import → File. Select this liveset, or paste its file path into the file chooser using ⇧⌘G.")
            if let handoffTone = prepared.tone {
                Text("Select \(handoffTone) in this liveset to audition.").font(.headline)
            }
            if FileManager.default.fileExists(atPath: url.path) {
                Text(url.path).font(.caption.monospaced()).textSelection(.enabled)
                HStack {
                    Button("Copy file path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(url.path, forType: .string)
                    }
                    Button("Show file in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    Button("Open Tone Studio", action: openToneStudio)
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
                Button(connection.checking ? "Working…" : "Load selected on amp") {
                    if let index = selectedTone { loadTone(item, index:index) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selectedTone == nil || connection.checking)
                Button("Prepare for Tone Studio…") {
                    prepareHandoff(item, tone: selectedTone.map { item.toneNames[$0] })
                }
                Button("Export original .tsl…") { library.showExportPanel(for: item) }
                Button("All sounds") { searchText = ""; selection = "shelf:all" }
            }
            TextField("Find tones in this liveset", text: $searchText)
                .textFieldStyle(.roundedBorder)
            Divider()
            Text("Choose a tone").font(.title2.bold())
            Text("Select a tone, then Load selected on amp. The previous temporary tone is backed up; saved channels stay unchanged. Start with MASTER low.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    ForEach(tones, id: \.offset) { index, name in
                        HStack {
                            Button { selectedTone = index } label: {
                                HStack(spacing: 12) {
                                    Text("\(index + 1)").foregroundStyle(.secondary).frame(width: 30, alignment: .trailing)
                                    Text(name)
                                    Spacer()
                                    if !connection.checking && connection.loadedToneID == item.toneID(at: index) {
                                        Label("On amp", systemImage: "speaker.wave.2")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .padding(10)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selectedTone == index ? .isSelected : [])
                            ToneFavoriteButton(library: library, item: item, index: index)
                                .padding(.trailing, 10)
                        }
                        .background(Color.accentColor.opacity(selectedTone == index ? 0.18 : 0.04), in: RoundedRectangle(cornerRadius: 8))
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
            Text("Your local sound library can hold many livesets. The Katana-50 MkII holds four saved tones at once. Workbench loads into temporary memory; writing these saved slots is not implemented yet.")
                .foregroundStyle(.secondary)
            slotGuide
            Button("Connect & test") { selection = "amp:connect" }
            Text("Use Connect & test to read the amp and load a metal tone directly. Tone Studio remains optional for functions Workbench does not yet provide.")
                .font(.callout).foregroundStyle(.secondary)
        }
    }
}


private struct NowPlayingBar: View {
    @ObservedObject var connection: AmpConnection
    let showSetup: () -> Void

    private var connected: Bool { connection.currentName != nil }
    private var tone: String {
        guard let name = connection.currentName else { return "No tone verified" }
        return name.isEmpty ? "Unnamed tone" : name
    }

    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: "speaker.wave.2")
                .foregroundStyle(connected ? Color.accentColor : Color.secondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Now playing · \(tone)")
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .help(tone)
                Text(connection.checking ? "Working with amp…" : connected ? "Katana connected" : connection.status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help("Workbench checks the amp automatically.")
            }
            Spacer(minLength: 8)
            Toggle("Keep volume", isOn: $connection.keepVolume)
                .disabled(connection.checking)
                .help("Preserve channel volume when loading a preset. Gain and effects can still change loudness.")
            Button("Restore previous tone") { connection.restore() }
                .disabled(!connected || connection.restoreURL == nil || connection.checking)
                .help("Restore the previous temporary tone, including its volume.")
            Menu {
                Button("Check amp") { connection.check() }
                    .disabled(connection.checking)
                Button("Connection details", action: showSetup)
            } label: {
                Label("Amp connection", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .fixedSize()
            .help("Amp connection")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}
