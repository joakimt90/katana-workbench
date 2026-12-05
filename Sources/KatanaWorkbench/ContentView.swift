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
    @ObservedObject var connection: AmpConnection

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                sidebarHeading("Sound library")
                sidebarLink("Livesets", systemImage: "books.vertical", tint: .indigo, tag: "shelf:livesets")
                sidebarLink("Discover", systemImage: "sparkle.magnifyingglass", tint: .teal, tag: "shelf:discover")
                sidebarLink("Favorites", systemImage: "heart", tint: .pink, tag: "shelf:favorites")
                sidebarHeading("Amp")
                sidebarLink("Connection", systemImage: "cable.connector", tint: .green, tag: "amp:connect")
                sidebarLink("Amp controls", systemImage: "slider.horizontal.3", tint: .orange, tag: "amp:controls")
                sidebarLink("Slots & FS-6", systemImage: "switch.2", tint: .purple, tag: "amp:setup")
            }
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 5) {
                    Button { showsTuner.toggle() } label: {
                        Label("Tuner", systemImage: "tuningfork")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.mint)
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
                    Text(connection.currentName ?? connection.stateLine)
                        .font(.callout.weight(.semibold)).lineLimit(1).help(connection.currentName ?? connection.stateLine)
                    HStack(spacing: 6) {
                        Circle().fill(connection.currentName == nil ? Color.gray : Color.green).frame(width: 7, height: 7)
                        Text(connection.stateLine).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Divider()
                    Text("ON YOUR KATANA").font(.caption.weight(.semibold))
                    ForEach(AmpSlot.displayOrder) { slot in
                        HStack(spacing: 6) {
                            Text(slot.title).foregroundStyle(.secondary)
                            Spacer(minLength: 3)
                            Text(connection.slotNames[slot] ?? "Not read").lineLimit(1).truncationMode(.tail)
                        }
                        .font(.callout)
                    }
                    HStack {
                        if connection.slotNames.isEmpty {
                            Button("Read slots") { connection.readSlots() }
                                .disabled(connection.checking || connection.currentName == nil)
                        }
                        Spacer()
                        Button("Manage slots →") { selection = "amp:setup" }
                    }
                    .buttonStyle(.link)
                    .font(.callout)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.regularMaterial)
            }
            .navigationTitle("Katana Workbench")
            .navigationSplitViewColumnWidth(min: 235, ideal: 265)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    if connection.checking, let label = connection.operationLabel {
                        ProgressView().controlSize(.small)
                        Text(label).font(.caption).lineLimit(1)
                    }
                    Button {
                        connection.restore()
                    } label: {
                        Label(connection.restoreName.map { "Restore \($0)" } ?? "Restore previous tone", systemImage: "arrow.uturn.backward")
                    }
                    .disabled(connection.currentName == nil || connection.restoreURL == nil || connection.checking)
                    .help("Restore previous tone, including volume")
                    Menu {
                        Toggle("Keep volume", isOn: $connection.keepVolume)
                            .disabled(connection.checking)
                        Toggle("Quiet load", isOn: $connection.quietLoad)
                            .disabled(connection.checking)
                        Divider()
                        Button("Check amp") { connection.check() }.disabled(connection.checking)
                        Button("Connection details") { selection = "amp:connect" }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
                ToolbarItem {
                    Button { library.showImportPanel() } label: {
                        Label("Import .tsl", systemImage: "square.and.arrow.down")
                    }
                    .help("Import a BOSS Tone Studio liveset")
                }
                ToolbarItem(placement: .navigation) {
                    Text(Release.ticker).font(.headline).foregroundStyle(.red)
                        .accessibilityLabel("Version \(Release.version)")
                }
            }
        } detail: {
            Group {
                if selection == "amp:connect" {
                    ConnectionSetupView(connection: connection,
                        metalTest: library.sortedLivesets().first { item in
                            item.toneNames.indices.contains { item.toneNames[$0] == "5150" && !library.isHidden(item, index: $0) }
                        },
                        loadTest: { item in
                            if let index = item.toneNames.firstIndex(of: "5150") { loadTone(item, index: index) }
                        }, showControls: { selection = "amp:controls" })
                } else if selection == "amp:controls" {
                    ScrollView { AmpControlsView(connection: connection) }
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
        .background(SidebarToggleHider())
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
        Label { Text(title).font(.body) } icon: { Image(systemName: systemImage).foregroundStyle(tint) }
            .tag(tag)
            .accessibilityLabel(title)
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


    /// Takes the automatic "Hide Sidebar" button out of the window toolbar. This small sidebar is
    /// always needed, and SwiftUI's own `toolbar(removing: .sidebarToggle)` has no effect on this macOS.
    private struct SidebarToggleHider: NSViewRepresentable {
        func makeNSView(context: Context) -> Watcher { Watcher() }
        func updateNSView(_ nsView: Watcher, context: Context) { nsView.applyLater() }

        final class Watcher: NSView {
            private static let toggles: Set<NSToolbarItem.Identifier> = [
                NSToolbarItem.Identifier("NSToolbarToggleSidebarItem"), NSToolbarItem.Identifier("NSToolbarToggleSidebarIdentifier")]
            /// A ceiling, so a toolbar that keeps putting the button back can never start a loop.
            private static let limit = 20
            private var observer: NSObjectProtocol?
            private var removals = 0

            override func viewDidMoveToWindow() {
                if let observer { NotificationCenter.default.removeObserver(observer); self.observer = nil }
                super.viewDidMoveToWindow()
                guard let toolbar = window?.toolbar else { return }
                observer = NotificationCenter.default.addObserver(forName: Notification.Name("NSToolbarDidAddItemNotification"),
                                                                 object: toolbar, queue: .main) { [weak self] _ in self?.applyLater() }
                applyLater()
            }
            func applyLater() { DispatchQueue.main.async { self.apply() } }
            private func apply() {
                guard let toolbar = window?.toolbar, removals < Self.limit else { return }
                for index in stride(from: toolbar.items.count - 1, through: 0, by: -1) {
                    let item = toolbar.items[index]
                    if Self.toggles.contains(item.itemIdentifier) || item.label.lowercased() == "hide sidebar" {
                        toolbar.removeItem(at: index)
                        removals += 1
                    }
                }
            }
            deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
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
