import SwiftUI

struct LivesetLibraryView: View {
    enum Route: Equatable {
        case liveset(String)
        case collection(UUID)
    }

    private enum LibraryMode: String, CaseIterable, Identifiable {
        case livesets = "Livesets"
        case tones = "All tones"
        var id: Self { self }
    }

    private struct Tone: Identifiable {
        let item: ImportedLiveset
        let index: Int
        var name: String { item.toneNames[index] }
        var id: String { item.toneID(at: index) }
        var reference: ToneReference { ToneReference(livesetID: item.id, index: index) }
    }

    private struct Editor: Identifiable {
        let id = UUID()
        var collectionID: UUID?
        var item: ImportedLiveset?
        var name = ""
        var tones: [ToneReference] = []
    }

    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    @Binding var route: Route?
    let loadTone: (ImportedLiveset, Int) -> Void
    let prepareHandoff: (ImportedLiveset, String?) -> Void

    @State private var mode: LibraryMode = .livesets
    @State private var query = ""
    @State private var singlesExpanded = false
    @State private var selectedTone: ToneReference?
    @State private var editor: Editor?

    private var allTones: [Tone] { library.livesets.flatMap(tones) }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            landing
                .opacity(route == nil ? 1 : 0)
                .allowsHitTesting(route == nil)
                .accessibilityHidden(route != nil)
            switch route {
            case .liveset(let id):
                if let item = library.livesets.first(where: { $0.id == id }) {
                    detail(title: library.displayName(for: item), tones: tones(item), item: item)
                } else {
                    unavailableDetail
                }
            case .collection(let id):
                if let collection = library.collections.first(where: { $0.id == id }) {
                    detail(title: collection.name, tones: resolved(collection), collection: collection)
                } else {
                    unavailableDetail
                }
            case nil:
                EmptyView()
            }
        }
        .onChange(of: route) { _, _ in selectedTone = nil }
        .sheet(item: $editor) { editor in
            EditLibraryEntry(
                draft: editor, allTones: allTones, sourceName: library.displayName(for:),
                save: { draft in
                    if let item = draft.item { return library.rename(item, to: draft.name) }
                    return library.saveCollection(id: draft.collectionID ?? draft.id, name: draft.name, tones: draft.tones)
                }
            )
        }
    }

    private var landing: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Livesets").font(.largeTitle.bold())
                Spacer()
                Text(toneCount(allTones.count)).foregroundStyle(.secondary)
                Menu("Import") {
                    Button("Import from Tone_files") { library.importToneFolder() }
                    Button("Import downloads") { library.importDownloads() }
                    Button("Choose .tsl files…") { library.showImportPanel() }
                }
                .fixedSize()
                Button("New collection…") { editor = Editor() }
                    .disabled(allTones.isEmpty)
            }
            HStack(spacing: 12) {
                Picker("Library view", selection: $mode) {
                    ForEach(LibraryMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
                TextField("Search livesets and tones", text: $query)
                    .textFieldStyle(.roundedBorder)
            }
            if mode == .tones {
                let matches = allTones.filter(matchesTone)
                if matches.isEmpty {
                    ContentUnavailableView("No matching tones", systemImage: "magnifyingglass")
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 5, pinnedViews: [.sectionHeaders]) {
                            let grouped = Dictionary(grouping: matches) { library.category(for: $0.item, index: $0.index) }
                            ForEach(ToneCategory.allCases) { category in
                                if let tones = grouped[category], !tones.isEmpty {
                                    Section {
                                        ForEach(tones) { tone in toneRow(tone, directLoad: true) }
                                    } header: {
                                        HStack {
                                            Text(category.rawValue).font(.headline)
                                            Text(toneCount(tones.count)).font(.caption).foregroundStyle(.secondary)
                                            Spacer()
                                        }
                                        .padding(.vertical, 6)
                                        .background(.regularMaterial)
                                        .accessibilityAddTraits(.isHeader)
                                    }
                                }
                            }
                        }
                    }
                }
            } else {
                groupedLibrary
            }
        }
    }

    private var groupedLibrary: some View {
        let collections = library.collections.filter { collection in
            term.isEmpty || collection.name.localizedCaseInsensitiveContains(term) || resolved(collection).contains(where: matchesTone)
        }
        let items = library.livesets.filter { term.isEmpty || tones($0).contains(where: matchesTone) }
        let sets = items.filter { $0.toneNames.count != 1 }
        let singles = items.filter { $0.toneNames.count == 1 }
        return Group {
            if collections.isEmpty && items.isEmpty {
                ContentUnavailableView(
                    library.livesets.isEmpty ? "No imported livesets" : "No matching livesets",
                    systemImage: "books.vertical",
                    description: Text(library.livesets.isEmpty ? "Use Import to add Katana MkII .tsl files." : "Try a tone name or source filename.")
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if !collections.isEmpty {
                            sectionTitle("Collections")
                            ForEach(collections) { collection in
                                libraryRow(collection.name, count: resolved(collection).count, icon: "square.stack",
                                           tint: .purple, target: .collection(collection.id))
                            }
                        }
                        if !sets.isEmpty {
                            sectionTitle("Imported livesets")
                            ForEach(sets) { item in livesetRow(item) }
                        }
                        if !singles.isEmpty {
                            DisclosureGroup("Single-tone files (\(singles.count))", isExpanded: Binding(
                                get: { singlesExpanded || !term.isEmpty }, set: { singlesExpanded = $0 }
                            )) {
                                ForEach(singles) { item in livesetRow(item) }
                            }
                            .padding(.top, 6)
                        }
                    }
                }
            }
        }
    }

    private func sectionTitle(_ name: String) -> some View {
        Text(name).font(.headline).foregroundStyle(.secondary).padding(.top, 7)
    }

    private func livesetRow(_ item: ImportedLiveset) -> some View {
        HStack(spacing: 8) {
            libraryRow(library.displayName(for: item), count: item.toneNames.count, icon: "waveform",
                       tint: .accentColor, target: .liveset(item.id))
                .help(item.filename)
            let favorite = library.favoriteIDs.contains("liveset:" + item.id)
            Button { library.toggleFavorite("liveset:" + item.id) } label: {
                Image(systemName: favorite ? "heart.fill" : "heart").foregroundStyle(favorite ? Color.red : .secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(favorite ? "Remove liveset from favorites" : "Add liveset to favorites")
        }
    }

    private func libraryRow(_ name: String, count: Int, icon: String, tint: Color, target: Route) -> some View {
        Button { route = target } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .frame(width: 27, height: 27)
                    .foregroundStyle(tint)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                Text(name).fontWeight(.medium)
                Spacer()
                Text(toneCount(count)).foregroundStyle(.secondary)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func detail(title: String, tones: [Tone], item: ImportedLiveset? = nil,
                        collection: ToneCollection? = nil) -> some View {
        let chosen = tones.first { $0.reference == selectedTone }
        return VStack(alignment: .leading, spacing: 12) {
            backButton
            HStack {
                Text(title).font(.largeTitle.bold())
                Spacer()
                if let item {
                    Button("Rename…") { editor = Editor(item: item, name: library.displayName(for: item)) }
                    Menu("Original file") {
                        Button("Export original .tsl…") { library.showExportPanel(for: item) }
                        Button("Prepare for Tone Studio…") { prepareHandoff(item, chosen?.name) }
                    }
                }
                if let collection {
                    Button("Edit collection…") {
                        editor = Editor(collectionID: collection.id, name: collection.name, tones: collection.tones)
                    }
                    Menu {
                        Button("Remove collection", role: .destructive) {
                            if library.removeCollection(id: collection.id) { route = nil }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .accessibilityLabel("Collection actions")
                }
            }
            Text("\(toneCount(tones.count)) · \(item?.device ?? "Collection")").foregroundStyle(.secondary)
            HStack {
                Text("Tones").font(.headline)
                Spacer()
                Button(connection.checking ? "Working…" : "Load selected on amp") {
                    if let chosen { loadTone(chosen.item, chosen.index) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(chosen == nil || connection.checking)
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(tones) { tone in toneRow(tone, directLoad: false, showSource: collection != nil) }
                }
            }
            if let item {
                Text(item.filename).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            } else {
                DisclosureGroup("Source files") {
                    ForEach(Array(Set(tones.map { $0.item.filename })).sorted(), id: \.self) { Text($0) }
                }
                .font(.caption)
            }
        }
    }

    private var backButton: some View {
        Button { route = nil } label: { Label("Back to Livesets", systemImage: "chevron.left") }
            .buttonStyle(.borderless)
    }

    private var unavailableDetail: some View {
        VStack(alignment: .leading) {
            backButton
            Text("This library entry is unavailable.")
        }
    }

    private func toneRow(_ tone: Tone, directLoad: Bool, showSource: Bool = true) -> some View {
        let active = !connection.checking && connection.loadedToneID == tone.id
        let selected = !directLoad && selectedTone == tone.reference
        return HStack(spacing: 8) {
            if directLoad {
                toneLabel(tone, showSource: showSource)
                Spacer()
            } else {
                Button { selectedTone = tone.reference } label: {
                    HStack { toneLabel(tone, showSource: showSource); Spacer() }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            if active {
                Label("On amp", systemImage: "speaker.wave.2").font(.caption).foregroundStyle(Color.accentColor)
            }
            if directLoad {
                Menu {
                    let current = library.category(for: tone.item, index: tone.index)
                    ForEach(ToneCategory.allCases) { category in
                        Button {
                            library.setCategories([tone.reference: category])
                        } label: {
                            if current == category { Label(category.rawValue, systemImage: "checkmark") }
                            else { Text(category.rawValue) }
                        }
                    }
                } label: {
                    Label("Change category", systemImage: "tag")
                        .labelStyle(.iconOnly)
                }
                .fixedSize()
                .accessibilityLabel("Change category for \(tone.name)")
                .help("Change category")
                Button("Load on amp") { loadTone(tone.item, tone.index) }
                    .disabled(connection.checking)
                    .accessibilityLabel("Load \(tone.name) on amp")
            }
            ToneFavoriteButton(library: library, item: tone.item, index: tone.index)
        }
        .padding(7)
        .background(Color.accentColor.opacity(selected ? 0.17 : 0.04), in: RoundedRectangle(cornerRadius: 7))
    }

    private func toneLabel(_ tone: Tone, showSource: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tone.name).fontWeight(.medium)
            if showSource {
                Text(library.displayName(for: tone.item)).font(.caption).foregroundStyle(.secondary)
                    .help(tone.item.filename)
            }
        }
    }

    private func tones(_ item: ImportedLiveset) -> [Tone] {
        item.toneNames.indices.map { Tone(item: item, index: $0) }
    }

    private func resolved(_ collection: ToneCollection) -> [Tone] {
        collection.tones.compactMap { reference in
            library.source(for: reference).map { Tone(item: $0, index: reference.index) }
        }
    }

    private func matchesTone(_ tone: Tone) -> Bool {
        term.isEmpty || [tone.name, tone.item.filename, library.displayName(for: tone.item),
                         library.category(for: tone.item, index: tone.index).rawValue]
            .contains { $0.localizedCaseInsensitiveContains(term) }
    }

    private func toneCount(_ count: Int) -> String { "\(count) \(count == 1 ? "tone" : "tones")" }

    private struct EditLibraryEntry: View {
        @State var draft: Editor
        let allTones: [Tone]
        let sourceName: (ImportedLiveset) -> String
        let save: (Editor) -> Bool
        @Environment(\.dismiss) private var dismiss
        @State private var filter = ""
        @State private var onlySelected = false

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(draft.item != nil ? "Rename liveset" : draft.collectionID == nil ? "New collection" : "Edit collection")
                    .font(.title2.bold())
                TextField("Display name", text: $draft.name)
                if let item = draft.item {
                    Text(item.filename).font(.caption).foregroundStyle(.secondary)
                    Text("Clear the display name to use the default.").font(.caption)
                } else {
                    HStack {
                        TextField("Find tones to add", text: $filter)
                        Toggle("Selected only", isOn: $onlySelected)
                    }
                    List(visibleTones) { tone in
                        HStack {
                            Toggle(isOn: Binding(get: { draft.tones.contains(tone.reference) }, set: { checked in
                                if checked { draft.tones.append(tone.reference) }
                                else { draft.tones.removeAll { $0 == tone.reference } }
                            })) {
                                VStack(alignment: .leading) {
                                    Text(tone.name)
                                    Text(sourceName(tone.item)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            if onlySelected, let index = draft.tones.firstIndex(of: tone.reference) {
                                Button("Move up", systemImage: "arrow.up") { draft.tones.swapAt(index, index - 1) }
                                    .labelStyle(.iconOnly).disabled(index == 0)
                                Button("Move down", systemImage: "arrow.down") { draft.tones.swapAt(index, index + 1) }
                                    .labelStyle(.iconOnly).disabled(index + 1 == draft.tones.count)
                            }
                        }
                        .buttonStyle(.borderless)
                    }
                    .frame(minHeight: 270)
                    Text("\(draft.tones.count) selected").font(.caption).foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                    Button("Save") { if save(draft) { dismiss() } }
                        .keyboardShortcut(.defaultAction)
                        .disabled(draft.item == nil && (draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.tones.isEmpty))
                }
            }
            .padding(20)
            .frame(width: 510)
        }

        private var visibleTones: [Tone] {
            let ordered = onlySelected ? draft.tones.compactMap { ref in allTones.first { $0.reference == ref } } : allTones
            return ordered.filter { tone in
                filter.isEmpty || [tone.name, sourceName(tone.item), tone.item.filename]
                    .contains { $0.localizedCaseInsensitiveContains(filter) }
            }
        }
    }
}
