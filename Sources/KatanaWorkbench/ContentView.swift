import SwiftUI
import AppKit

struct ContentView: View {
    @ObservedObject var library: LibraryStore
    @State private var selection: String? = "shelf:livesets"
    @State private var searchText = ""
    private struct PreparedLiveset: Identifiable {
        let id = UUID()
        let item: ImportedLiveset
        let url: URL
        let tone: String?
    }
    @State private var handoff: PreparedLiveset?
    @State private var libraryRoute: LivesetLibraryView.Route?
    @ObservedObject var connection: AmpConnection

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("Sound library") {
                    Label("Livesets", systemImage: "books.vertical")
                        .tag("shelf:livesets")
                    Label("Discover", systemImage: "sparkle.magnifyingglass")
                        .tag("shelf:discover")
                    Label("Favorites", systemImage: "heart")
                        .tag("shelf:favorites")
                }
                Section("Amp") {
                    Label("Connection", systemImage: "cable.connector")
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
                ToolbarItem {
                    Button { library.showImportPanel() } label: {
                        Label("Import .tsl", systemImage: "square.and.arrow.down")
                    }
                    .help("Import a BOSS Tone Studio liveset")
                }
                ToolbarItem(placement: .navigation) {
                    HStack(spacing: 10) {
                        Text("Katana Workbench").font(.headline)
                        Text(Release.ticker).font(.headline).foregroundStyle(.red)
                            .accessibilityLabel("Version \(Release.version)")
                    }
                }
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
                } else if selection == "shelf:discover" || selection == "shelf:favorites" {
                    shelfView(selection == "shelf:discover" ? "discover" : "favorites")
                } else {
                    LivesetLibraryView(library: library, connection: connection, route: $libraryRoute,
                        loadTone: loadTone, prepareHandoff: prepareHandoff)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NowPlayingBar(connection: connection, showSetup: { selection = "amp:connect" })
        }
        .task { connection.startMonitoring() }
        .background(WindowTitleHider())
        .sheet(item: $handoff) { item in
            toneStudioHandoff(item)
        }
        .onChange(of: selection) { _, _ in
            searchText = ""
        }
        .sheet(isPresented: Binding(
            get: { library.folderImportReport != nil },
            set: { if !$0 { library.folderImportReport = nil } }
        )) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Folder import").font(.title2.bold())
                ScrollView {
                    Text(library.folderImportReport ?? "")
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Done") { library.folderImportReport = nil }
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
            showLiveset: { item in libraryRoute = .liveset(item.id); selection = "shelf:livesets" },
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
            Text("Slots & FS-6").font(.largeTitle.bold())
            Text("Your local sound library can hold many livesets. The Katana-50 MkII holds four saved tones at once. Workbench loads into temporary memory; writing these saved slots is not implemented yet.")
                .foregroundStyle(.secondary)
            slotGuide
            Button("Connection") { selection = "amp:connect" }
            Text("Use Connection to read the amp and load a metal tone directly. Tone Studio remains optional for functions Workbench does not yet provide.")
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

    private var restoreTitle: String {
        guard let name = connection.restoreName else { return "Restore previous tone" }
        return "Restore \(name)" + (connection.restoreDate.map { " · \(AmpConnection.backupStamp($0))" } ?? "")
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
                    .accessibilityLabel("Now playing · \(tone)")
                Text(connection.stateLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(connection.stateLine)
                    .accessibilityLabel(connection.stateLine)
            }
            Spacer(minLength: 8)
            Toggle("Keep volume", isOn: $connection.keepVolume)
                .disabled(connection.checking)
                .help("Preserve channel volume when loading a preset. Gain and effects can still change loudness.")
            Button(restoreTitle) { connection.restore() }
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

private struct WindowTitleHider: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { TitleHidingView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

private final class TitleHidingView: NSView {
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        window?.titleVisibility = .hidden
    }
}
