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
    @State private var slotRequest: SlotSaveRequest?
    @State private var libraryRoute: LivesetLibraryView.Route?
    @State private var showsTuner = false
    @State private var showsAmpControls = false
    @ObservedObject var connection: AmpConnection

    var body: some View {
        NavigationSplitView {
            List {
                sidebarHeading("Sound library")
                sidebarLink("Livesets", systemImage: "books.vertical", tint: .brandOrange, tag: "shelf:livesets")
                sidebarLink("Discover", systemImage: "sparkle.magnifyingglass", tint: .gray, tag: "shelf:discover")
                sidebarLink("Favorites", systemImage: "heart", tint: .brandOrange, tag: "shelf:favorites")
                sidebarHeading("Amp")
                sidebarLink("Connection", systemImage: "cable.connector", tint: connection.currentName == nil ? Color.gray : Color.brandOrange, tag: "amp:connect")
                sidebarLink("Slots & FS-6", systemImage: "switch.2", tint: .gray, tag: "amp:setup")
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Button { showsAmpControls.toggle() } label: {
                        Label("Amp controls", systemImage: "slider.horizontal.3")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.brandOrange)
                    .help("Quick controls for the current temporary tone. Sliders write when released; effects switch immediately.")
                    .popover(isPresented: $showsAmpControls, arrowEdge: .trailing) {
                        AmpControlsView(connection: connection, compact: true, showConnection: {
                            showsAmpControls = false
                            selection = "amp:connect"
                        })
                    }
                    Button { showsTuner.toggle() } label: {
                        Label("Tuner", systemImage: "tuningfork")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.gray)
                    .popover(isPresented: $showsTuner, arrowEdge: .trailing) {
                        TunerPopover(connection: connection, showConnection: {
                            showsTuner = false
                            selection = "amp:connect"
                        })
                    }
                    .padding(.bottom, 4)
                    Divider()
                    HStack {
                        Text("NOW PLAYING").font(.caption.weight(.semibold))
                    }
                    Text(connection.currentName ?? "No tone verified")
                        .font(.callout.weight(.semibold)).lineLimit(1).help(connection.currentName ?? connection.stateLine)
                    HStack(spacing: 6) {
                        Circle().fill(connection.currentName == nil ? Color.gray : Color.brandOrange).frame(width: 7, height: 7)
                        Text(connection.checking ? "Connecting…" : connection.currentName == nil ? "Disconnected" : "Connected")
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            .help(connection.stateLine)
                    }
                    Divider()
                    Text("ON YOUR KATANA").font(.caption.weight(.semibold))
                    if connection.slotNames.isEmpty {
                        Text("Slots not read").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(AmpSlot.displayOrder) { slot in
                            HStack(spacing: 6) {
                                Text(slot.title).foregroundStyle(.secondary)
                                Spacer(minLength: 3)
                                Text(connection.slotNames[slot] ?? "Not read").lineLimit(1).truncationMode(.tail)
                            }
                            .font(.callout)
                        }
                    }
                    HStack {
                        if connection.slotNames.isEmpty {
                            Button {
                                connection.readSlots()
                            } label: {
                                Text("Read slots").foregroundStyle(Color.brandOrange)
                            }
                            .disabled(connection.checking || connection.currentName == nil)
                            .help(connection.currentName == nil ? "Connect amp to enable" : "Read the four saved channel names")
                        }
                        Spacer()
                        Button {
                            selection = "amp:setup"
                        } label: {
                            Text("Manage slots →").foregroundStyle(Color.brandOrange)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
            }
            .navigationTitle(Release.windowTitle)
            .navigationSplitViewColumnWidth(min: 235, ideal: 265)
            .toolbar {
                ToolbarItemGroup(placement: .confirmationAction) {
                    if connection.checking, let label = connection.operationLabel {
                        ProgressView().controlSize(.small)
                        Text(label).font(.caption).lineLimit(1)
                    }
                    if connection.restoreURL != nil {
                        Button {
                            connection.restore()
                        } label: {
                            Label("Restore previous", systemImage: "arrow.uturn.backward")
                        }
                        .disabled(connection.currentName == nil || connection.checking)
                        .help(connection.currentName == nil ? "Connect amp to enable" : "Restore previous tone, including volume")
                    }
                    Button {
                        connection.keepVolume.toggle()
                    } label: {
                        Label("Keep volume", systemImage: connection.keepVolume ? "speaker.wave.2.fill" : "speaker.slash")
                    }
                        .disabled(connection.checking)
                        .help("Preserve channel volume when loading a preset. Gain and effects can still change loudness.")
                        .accessibilityLabel("Keep volume")
                        .accessibilityValue(connection.keepVolume ? "On" : "Off")
                        .accessibilityAddTraits(connection.keepVolume ? .isSelected : [])
                    Menu {
                        Toggle("Quiet load", isOn: $connection.quietLoad)
                            .disabled(connection.checking)
                        Divider()
                        Button("Check amp") { connection.check() }.disabled(connection.checking)
                        Button("Connection details") { selection = "amp:connect" }
                    } label: { Image(systemName: "ellipsis.circle") }
                        .help("More amp actions: quiet load, check amp, and connection details")
                        .accessibilityLabel("More amp actions")
                }
            }
        } detail: {
            Group {
                if selection == "amp:connect" {
                    ConnectionSetupView(library: library, connection: connection,
                        metalTest: library.sortedLivesets().first { item in
                            item.toneNames.indices.contains { item.toneNames[$0] == "5150" && !library.isHidden(item, index: $0) }
                        },
                        loadTest: { item in
                            if let index = item.toneNames.firstIndex(of: "5150") { loadTone(item, index: index) }
                        })
                } else if selection == "amp:setup" {
                    AmpSlotsView(library: library, connection: connection, save: { slotRequest = $0 })
                } else if selection == "shelf:discover" || selection == "shelf:favorites" {
                    shelfView(selection == "shelf:discover" ? "discover" : "favorites")
                } else {
                    LivesetLibraryView(library: library, connection: connection, route: $libraryRoute,
                        loadTone: loadTone, prepareHandoff: prepareHandoff, saveToSlot: saveToSlot)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .task { connection.startMonitoring() }
        .sheet(item: $handoff) { item in
            toneStudioHandoff(item)
        }
        .sheet(item: $slotRequest) { request in
            SlotSaveSheet(library: library, connection: connection, request: request, blocks: slotBlocks,
                          save: { connection.saveToSlot($0, slot: $1) })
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
            useInToneStudio: { prepareHandoff($0) }, connection: connection, loadTone: loadTone, saveToSlot: saveToSlot)
    }

    private func sidebarHeading(_ title: String) -> some View {
        Text(title)
            .font(.callout.weight(.semibold))
            .foregroundStyle(.secondary)
            .listRowSeparator(.hidden)
            .accessibilityAddTraits(.isHeader)
    }

    private func sidebarLink(_ title: String, systemImage: String, tint: Color, tag: String) -> some View {
        let selected = selection == tag
        return Button {
            selection = tag
        } label: {
            Label {
                Text(title).font(.body).foregroundStyle(selected ? Color.brandOrange : Color.primary)
            } icon: {
                Image(systemName: systemImage).foregroundStyle(tint)
            }
        }
        .buttonStyle(.plain)
        .listRowBackground(selected ? Color.brandOrange.opacity(0.14) : Color.clear)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Opens the save sheet for a library tone. Choosing here sends nothing to the amp.
    private func saveToSlot(_ item: ImportedLiveset, index: Int) {
        slotRequest = SlotSaveRequest(tone: ToneReference(livesetID: item.id, index: index))
    }

    /// The blocks a slot save stores: the original tone, with the same Katana-50 adjustment Load uses.
    private func slotBlocks(_ reference: ToneReference) throws -> [KatanaBlock] {
        guard let item = library.livesets.first(where: { $0.id == reference.livesetID }),
              let url = library.originalURL(for: item) else { throw KatanaError.message("The original liveset is missing. Reimport the download.") }
        return KatanaProtocol.adaptedFor50(try KatanaProtocol.blocks(from: try Data(contentsOf: url), tone: reference.index))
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
}
