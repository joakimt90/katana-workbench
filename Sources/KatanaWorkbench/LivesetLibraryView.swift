import SwiftUI
import AppKit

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

    private enum ToneLayout: String {
        case list, grid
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
    let saveToSlot: (ImportedLiveset, Int) -> Void

    @State private var mode: LibraryMode = .livesets
    @State private var query = ""
    @State private var categoryFilter: ToneCategory?
    @State private var tagFilter: String?
    @State private var sourceFilter: String?
    @AppStorage("allTonesLayout") private var layout: ToneLayout = .list
    @State private var suggestionsBannerDismissed = false
    @State private var singlesExpanded = false
    @State private var editor: Editor?
    @State private var collectionToRemove: ToneCollection?
    @State private var toneToHide: Tone?
    @State private var livesetToHide: ImportedLiveset?
    @State private var showsManager = false
    @State private var cursor: String?
    @State private var toneAuditReport: ToneFileAuditReport?
    @State private var tonesToHide = Set<String>()
    @State private var confirmsHideFailed = false
    @FocusState private var searchFocused: Bool

    private var allTones: [Tone] {
        library.sortedTones().compactMap { reference in library.source(for: reference).map { Tone(item: $0, index: reference.index) } }
    }
    private var failedToneIDs: Set<String> {
        guard let toneAuditReport else { return [] }
        return ToneFileAudit.failedToneIDs(report: toneAuditReport,
            patch1Records: library.patch1AuditRecords, fullToneRecords: library.fullToneAuditRecords)
    }
    private var failedToneIDsToHide: Set<String> {
        failedToneIDs.subtracting(library.hiddenToneIDs).subtracting(library.shownFailedToneIDs)
    }
    private var tonesInAllTones: [Tone] {
        let excluded = failedToneIDs.subtracting(library.shownFailedToneIDs)
        return allTones.filter { !excluded.contains($0.id) }
    }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var groupedTones: [ToneCategory: [Tone]] {
        Dictionary(grouping: tonesInAllTones.filter(matchesTone)) { library.category(for: $0.item, index: $0.index) }
    }
    private var sourceLivesets: [ImportedLiveset] {
        let ids = Set(tonesInAllTones.filter { tone in
            categoryFilter == nil || library.category(for: tone.item, index: tone.index) == categoryFilter
        }.map(\.item.id))
        return library.sortedLivesets().filter { ids.contains($0.id) }
    }
    private var shownCategories: [ToneCategory] { categoryFilter.map { [$0] } ?? ToneCategory.primaryCases + [.metal, .ambient] }
    private var visibleToneCount: Int {
        shownCategories.reduce(0) { $0 + (groupedTones[$1]?.count ?? 0) }
    }
    private var tonesNeedingClassificationReview: Int {
        allTones.filter { tone in
            !library.hasExplicitCategory(for: tone.item, index: tone.index) ||
            library.suggestedCategories[tone.id] != nil
        }.count
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            landing
                .opacity(route == nil ? 1 : 0)
                .allowsHitTesting(route == nil)
                .accessibilityHidden(route != nil)
            if route == nil {
                Button("Find") { searchFocused = true }.keyboardShortcut("f").hidden()
            }
            switch route {
            case .liveset(let id):
                if let item = library.sortedLivesets().first(where: { $0.id == id }) {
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
        .onChange(of: route) { _, _ in cursor = nil }
        .background(ToneKeyMonitor(action: handleKey))
        .onAppear { refreshToneAudit() }
        .onChange(of: library.livesets) { _, _ in refreshToneAudit() }
        .onChange(of: library.failedImports) { _, _ in refreshToneAudit() }
        .onChange(of: library.patch1AuditRecords) { _, _ in refreshToneAudit() }
        .onChange(of: library.fullToneAuditRecords) { _, _ in refreshToneAudit() }
        .sheet(item: $editor) { editor in
            EditLibraryEntry(
                draft: editor, allTones: allTones, sourceName: library.displayName(for:),
                save: { draft in
                    if let item = draft.item { return library.rename(item, to: draft.name) }
                    return library.saveCollection(id: draft.collectionID ?? draft.id, name: draft.name, tones: draft.tones)
                }
            )
        }
        .sheet(isPresented: $showsManager) { LibraryManagementSheet(library: library) }
        .confirmationDialog("Hide “\(toneToHide?.name ?? "")” from the library?", isPresented: Binding(
            get: { toneToHide != nil }, set: { if !$0 { toneToHide = nil } }
        ), titleVisibility: .visible) {
            Button("Hide tone", role: .destructive) {
                if let toneToHide { _ = library.setToneHidden(toneToHide.id, hidden: true) }
                toneToHide = nil
            }
            Button("Cancel", role: .cancel) { toneToHide = nil }
        } message: {
            Text("The original .tsl and app copy stay intact. Restore this tone from Manage library.")
        }
        .confirmationDialog("Hide “\(livesetToHide.map { library.displayName(for: $0) } ?? "")” from the library?", isPresented: Binding(
            get: { livesetToHide != nil }, set: { if !$0 { livesetToHide = nil } }
        ), titleVisibility: .visible) {
            Button("Hide liveset", role: .destructive) {
                if let livesetToHide, library.setLivesetHidden(livesetToHide.id, hidden: true) { route = nil }
                livesetToHide = nil
            }
            Button("Cancel", role: .cancel) { livesetToHide = nil }
        } message: {
            Text("Its tones disappear from Workbench, but the original .tsl and app copy stay intact. Restore it from Manage library.")
        }
        .confirmationDialog("Hide \(tonesToHide.count) failed tone\(tonesToHide.count == 1 ? "" : "s") from the library?", isPresented: $confirmsHideFailed, titleVisibility: .visible) {
            Button("Hide failed tones", role: .destructive) {
                _ = library.setTonesHidden(tonesToHide, hidden: true)
                tonesToHide = []
            }
            Button("Cancel", role: .cancel) { tonesToHide = [] }
        } message: {
            Text("These tones will be hidden from Livesets, All tones, and Favorites. Original .tsl files and audit results stay intact. Restore them from Manage library.")
        }
    }

    private var landing: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    libraryHeading
                    Spacer(minLength: 8)
                    libraryCount
                    importMenu
                    Button("New collection…") { editor = Editor() }
                        .disabled(allTones.isEmpty)
                    Button("Manage library…") { showsManager = true }
                }
                HStack {
                    libraryHeading
                    Spacer(minLength: 8)
                    libraryCount
                    Menu("Library actions") {
                        importMenuItems
                        Divider()
                        Button("New collection…") { editor = Editor() }
                            .disabled(allTones.isEmpty)
                        Button("Manage library…") { showsManager = true }
                    }
                }
            }
            HStack(spacing: 12) {
                Picker("Library view", selection: $mode) {
                    ForEach(LibraryMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search livesets and tones", text: $query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .accessibilityLabel("Search livesets and tones")
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Clear search")
                    }
                }
                .padding(9)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                Text("↑↓ move · Return loads · Space favorites").font(.caption).foregroundStyle(.secondary)
            }
            if mode == .tones {
                allTonesView
            } else {
                groupedLibrary
            }
        }
    }

    /// Baked titles are for About and splash at 200pt+, never a 28px header (review of the v1.25 screenshots).
    private var libraryHeading: some View {
        HStack(spacing: 7) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .scaledToFit()
                .frame(width: 22, height: 22)
            Text("KatanaWorkbench").font(.headline)
            Text(Release.ticker).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var libraryCount: some View {
        Text("\(library.sortedLivesets().count) \(library.sortedLivesets().count == 1 ? "liveset" : "livesets") · " +
             (mode == .tones
              ? ((!term.isEmpty || categoryFilter != nil || sourceFilter != nil)
                 ? "\(visibleToneCount) of \(toneCount(tonesInAllTones.count))"
                 : toneCount(tonesInAllTones.count))
              : toneCount(allTones.count)))
            .foregroundStyle(.secondary)
            .fixedSize()
    }

    private var importMenu: some View {
        Menu("Import") { importMenuItems }
            .fixedSize()
    }

    @ViewBuilder
    private var importMenuItems: some View {
        Button("Import from Tone_files") { library.importToneFolder() }
        Button("Import downloads") { library.importDownloads() }
        Button("Choose .tsl files…") { library.showImportPanel() }
    }

    private var allTonesView: some View {
        let grouped = groupedTones
        let categories = shownCategories
        let count = categories.reduce(0) { $0 + (grouped[$1]?.count ?? 0) }

        return VStack(alignment: .leading, spacing: 8) {
            if !failedToneIDsToHide.isEmpty {
                HStack(spacing: 10) {
                    Label("\(failedToneIDsToHide.count) failed tone\(failedToneIDsToHide.count == 1 ? "" : "s") excluded from All tones", systemImage: "exclamationmark.triangle.fill")
                        .font(.callout.weight(.medium))
                    Spacer(minLength: 4)
                    Button("Hide failed from library…") {
                        tonesToHide = failedToneIDsToHide
                        confirmsHideFailed = true
                    }
                    .controlSize(.small)
                    .help("Hide failed tones from Livesets and Favorites too; restore them from Manage library")
                }
                .padding(9)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            if mode == .tones && tonesNeedingClassificationReview > 0 && !suggestionsBannerDismissed {
                HStack(spacing: 8) {
                    Label("\(tonesNeedingClassificationReview) category suggestions to review · use each tone’s category menu to accept or change", systemImage: "tag")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        suggestionsBannerDismissed = true
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Hide suggestions until the next launch")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
            }
            HStack(spacing: 10) {
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        categoryPill("All", category: nil)
                        ForEach(ToneCategory.primaryCases) { category in
                            categoryPill(category.title, category: category)
                        }
                    }
                    .padding(2)
                }
                .scrollIndicators(.hidden)
                .frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button("All tags") { tagFilter = nil }
                    Divider()
                    ForEach(ToneTag.allCases, id: \.self) { tag in
                        Button(tag.rawValue) { tagFilter = tagFilter == tag.rawValue ? nil : tag.rawValue }
                    }
                } label: {
                    Image(systemName: tagFilter == nil ? "number" : "number.circle.fill")
                }
                .controlSize(.small)
                .menuIndicator(.hidden)
                .frame(width: 28)
                .accessibilityLabel(tagFilter.map { "Tag filter: \($0)" } ?? "Filter by tags")
                .help(tagFilter.map { "Filter by tag: \($0)" } ?? "Filter by optional tags")
                Menu {
                    Button("All sources") { sourceFilter = nil }
                    if !sourceLivesets.isEmpty { Divider() }
                    ForEach(sourceLivesets) { item in
                        Button(library.displayName(for: item)) { sourceFilter = item.id }
                    }
                } label: {
                    Label {
                        Text(sourceFilter.flatMap { id in
                        sourceLivesets.first(where: { $0.id == id }).map { library.displayName(for: $0) }
                        } ?? "All sources")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 135, alignment: .leading)
                    } icon: {
                        Image(systemName: "books.vertical")
                    }
                }
                .controlSize(.small)
                .frame(width: 190, alignment: .leading)
                .help("Filter tones by source liveset")
                Picker("Tone layout", selection: $layout) {
                    Image(systemName: "list.bullet").accessibilityLabel("List").tag(ToneLayout.list)
                    Image(systemName: "square.grid.2x2").accessibilityLabel("Grid").tag(ToneLayout.grid)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 70)
            }

            if count == 0 {
                ContentUnavailableView("No matching tones", systemImage: "magnifyingglass",
                                       description: Text("Try a different category or search term."))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2, pinnedViews: [.sectionHeaders]) {
                            ForEach(categories) { category in
                                if let tones = grouped[category], !tones.isEmpty {
                                    Section {
                                        if layout == .grid {
                                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 245), spacing: 8)], spacing: 8) {
                                                ForEach(tones) { tone in toneTile(tone, category: category) }
                                            }
                                            .padding(.bottom, 8)
                                        } else {
                                            ForEach(tones) { tone in toneRow(tone).id(tone.id) }
                                        }
                                    } header: {
                                        HStack(spacing: 8) {
                                            Capsule().fill(category.tint).frame(width: 3, height: 13)
                                                .accessibilityHidden(true)
                                            Text(category.title).font(.headline)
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
                    .onChange(of: cursor) { _, id in if let id { proxy.scrollTo(id) } }
                }
                .id(categoryFilter)
            }
        }
    }

    private func categoryPill(_ title: String, category: ToneCategory?) -> some View {
        let selected = categoryFilter == category
        let tint = category.map(\.tint) ?? Color.brandOrange
        return Button {
            categoryFilter = category
            sourceFilter = nil
        } label: {
            Text(title)
                .font(.caption.weight(selected ? .semibold : .medium))
                .lineLimit(1)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(tint.opacity(selected ? 0.25 : 0.08), in: Capsule())
                .overlay { Capsule().strokeBorder(selected ? tint : .clear, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var groupedLibrary: some View {
        let collections = library.collections.filter { collection in
            term.isEmpty || collection.name.localizedCaseInsensitiveContains(term) || resolved(collection).contains(where: matchesTone)
        }
        let items = library.sortedLivesets().filter { term.isEmpty || tones($0).contains(where: matchesTone) }
        let sets = items.filter { $0.toneNames.count != 1 }
        let singles = items.filter { $0.toneNames.count == 1 }
        return Group {
            if collections.isEmpty && items.isEmpty {
                ContentUnavailableView(
                    library.sortedLivesets().isEmpty ? "No visible livesets" : "No matching livesets",
                    systemImage: "books.vertical",
                    description: Text(library.sortedLivesets().isEmpty ? "Use Import to add .tsl files, or restore hidden items in Manage library." : "Try a tone name or source filename.")
                )
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        if !collections.isEmpty {
                            sectionTitle("Collections")
                            ForEach(collections) { collection in
                                libraryRow(collection.name, count: resolved(collection).count, icon: "square.stack",
                                           tint: .gray, target: .collection(collection.id))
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
            libraryRow(library.displayName(for: item), count: tones(item).count, icon: "waveform",
                       tint: .brandOrange, target: .liveset(item.id), origin: item.origin)
                .help(item.filename)
            let favorite = library.favoriteIDs.contains("liveset:" + item.id)
            Button { library.toggleFavorite("liveset:" + item.id) } label: {
                Image(systemName: favorite ? "heart.fill" : "heart").foregroundStyle(favorite ? Color.brandOrange : Color.primary.opacity(0.82))
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("\(favorite ? "Remove" : "Add") \(library.displayName(for: item)) \(favorite ? "from" : "to") favorites")
        }
    }

    private func libraryRow(_ name: String, count: Int, icon: String, tint: Color, target: Route, origin: ToneOrigin? = nil) -> some View {
        Button { route = target } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .frame(width: 27, height: 27)
                    .foregroundStyle(tint)
                    .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                    .accessibilityHidden(true)
                Text(name).fontWeight(.medium)
                if let origin { OriginBadge(origin: origin) }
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
        return VStack(alignment: .leading, spacing: 12) {
            backButton
            HStack {
                Text(title).font(.largeTitle.bold())
                Spacer()
                if let item {
                    Button("Rename…") { editor = Editor(item: item, name: library.displayName(for: item)) }
                    Menu("Liveset actions") {
                        Button("Export original .tsl…") { library.showExportPanel(for: item) }
                        Button("Prepare for Tone Studio…") { prepareHandoff(item, nil) }
                        Divider()
                        Button("Hide liveset from library…", role: .destructive) { livesetToHide = item }
                    }
                    .fixedSize()
                }
                if let collection {
                    Button("Edit collection…") {
                        editor = Editor(collectionID: collection.id, name: collection.name, tones: collection.tones)
                    }
                    Menu {
                        Button("Remove collection…", role: .destructive) { collectionToRemove = collection }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .fixedSize()
                    .accessibilityLabel("Collection actions")
                }
            }
            Text("\(toneCount(tones.count)) · \(item?.device ?? "Collection")" + (item?.origin.map { " · " + $0.badge } ?? "")).foregroundStyle(.secondary)
            Text("Tones").font(.headline)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(tones) { tone in toneRow(tone, showSource: collection != nil).id(tone.id) }
                    }
                }
                .onChange(of: cursor) { _, id in if let id { proxy.scrollTo(id) } }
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
        .confirmationDialog("Remove “\(collectionToRemove?.name ?? "")”?", isPresented: Binding(
            get: { collectionToRemove != nil }, set: { if !$0 { collectionToRemove = nil } }
        ), titleVisibility: .visible) {
            Button("Remove collection", role: .destructive) {
                if let collectionToRemove, library.removeCollection(id: collectionToRemove.id) { route = nil }
                collectionToRemove = nil
            }
            Button("Cancel", role: .cancel) { collectionToRemove = nil }
        } message: {
            Text("The collection disappears from Workbench. Its tones stay in their livesets and in Favorites.")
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

    /// Every tone row offers the same actions, wherever the row is shown.
    private func toneRow(_ tone: Tone, showSource: Bool = false) -> some View {
        let active = !connection.checking && connection.loadedToneID == tone.id
        return HStack(spacing: 8) {
            toneLabel(tone, showSource: showSource, inline: true)
            Spacer()
            if active {
                Label("On amp", systemImage: "speaker.wave.2").font(.caption).foregroundStyle(Color.brandOrange)
            }
            toneActions(tone)
            ToneFavoriteButton(library: library, item: tone.item, index: tone.index)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(Color.brandOrange.opacity(active ? 0.12 : cursor == tone.id ? 0.10 : 0.035), in: RoundedRectangle(cornerRadius: 6))
        .overlay(alignment: .leading) {
            if cursor == tone.id { Capsule().fill(Color.brandOrange).frame(width: 3).padding(.vertical, 3) }
        }
    }

    private func toneActions(_ tone: Tone) -> some View {
        Group {
            Menu {
                let current = library.category(for: tone.item, index: tone.index)
                if let suggestion = library.suggestedCategories[tone.id] ?? current.legacySuggestion {
                    Button("Accept suggestion: \(suggestion.title) + \((library.suggestedTags[tone.id] ?? (current == .metal ? ["Metal"] : ["Ambient"])).joined(separator: ", "))") {
                        _ = library.confirmClassification(for: tone.reference)
                    }
                    Divider()
                } else if !library.hasExplicitCategory(for: tone.item, index: tone.index) {
                    Button("Accept suggestion: \(current.title)") {
                        _ = library.confirmClassification(for: tone.reference)
                    }
                    Divider()
                }
                ForEach(ToneCategory.primaryCases) { category in
                    Button {
                        library.setCategories([tone.reference: category])
                    } label: {
                        if current == category { Label(category.title, systemImage: "checkmark") }
                        else { Text(category.title) }
                    }
                }
            } label: {
                Label("Change category", systemImage: "tag").labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Change category for \(tone.name)")
            .help("Change tone category")

            Menu {
                let currentTags = Set(library.tags(for: tone.item, index: tone.index).map { $0.lowercased() })
                ForEach(ToneTag.allCases, id: \.self) { tag in
                    let tagName = tag.rawValue
                    Button {
                        var updated = library.tags(for: tone.item, index: tone.index)
                        if currentTags.contains(tagName.lowercased()) {
                            updated.removeAll { $0.caseInsensitiveCompare(tagName) == .orderedSame }
                        } else {
                            updated.append(tagName)
                        }
                        _ = library.setTags(updated, for: tone.reference)
                    } label: {
                        if currentTags.contains(tagName.lowercased()) { Label(tagName, systemImage: "checkmark") }
                        else { Text(tagName) }
                    }
                }
            } label: {
                Label("Edit tags", systemImage: "number").labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Edit tags for \(tone.name)")
            .help("Add or remove descriptive tags")

            Menu {
                Button("Save to amp slot…") { saveToSlot(tone.item, tone.index) }
                    .disabled(connection.slotGate != .ready)
                    .help(connection.currentName == nil ? "Connect amp to enable" : connection.slotGate.line)
                Divider()
                Button("Hide tone from library…", role: .destructive) { toneToHide = tone }
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More actions for \(tone.name)")
            .help("Save to an amp slot or hide this tone")

                Button { loadTone(tone.item, tone.index) } label: {
                    Label("Load", systemImage: "speaker.wave.2.fill")
                }
                .buttonStyle(.borderedProminent)
                .disabled(!connection.canLoad)
                .help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Load \(tone.name) on the amp")
                .accessibilityLabel("Load \(tone.name) on amp")
                .controlSize(.regular)
        }
        .controlSize(.small)
    }

    private func toneTile(_ tone: Tone, category: ToneCategory) -> some View {
        let active = !connection.checking && connection.loadedToneID == tone.id
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                toneLabel(tone, showSource: false, emphasizedTitle: true)
                Spacer(minLength: 4)
                ToneFavoriteButton(library: library, item: tone.item, index: tone.index)
            }
            HStack(spacing: 5) {
                toneActions(tone)
                Spacer(minLength: 0)
                if active {
                    Label("On amp", systemImage: "speaker.wave.2")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(Color.brandOrange)
                        .help("On amp")
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 62, alignment: .topLeading)
        .background(category.tint.opacity(active ? 0.20 : 0.09), in: RoundedRectangle(cornerRadius: 7))
    }

    private func toneLabel(_ tone: Tone, showSource: Bool, inline: Bool = false, emphasizedTitle: Bool = false) -> some View {
        let defaultSource = library.displayName(for: tone.item)
        let filenameSource = (tone.item.filename as NSString).deletingPathExtension
        let source = !term.isEmpty && !tone.name.localizedCaseInsensitiveContains(term) &&
            tone.item.filename.localizedCaseInsensitiveContains(term) ? filenameSource : defaultSource
        let showName = showSource && source != tone.name
        let layout = inline ? AnyLayout(HStackLayout(spacing: 9)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
        return layout {
            Text(tone.name)
                .font(emphasizedTitle ? .system(size: 15, weight: .semibold) : .body.weight(.medium))
                .lineLimit(1)
                .layoutPriority(1)
            if let origin = tone.item.origin {
                OriginBadge(origin: origin, note: tone.item.originNote(at: tone.index))
            }
            ForEach(Array(library.tags(for: tone.item, index: tone.index).prefix(2)), id: \.self) { tag in
                Text(tag).font(.caption2).foregroundStyle(.secondary)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(.quaternary, in: Capsule())
            }
            if showName {
                Text(source).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .help("\(tone.name)\nSource: \(defaultSource)\nFile: \(tone.item.filename)")
        .accessibilityLabel("\(tone.name), from \(defaultSource)")
    }

    private func tones(_ item: ImportedLiveset) -> [Tone] {
        item.toneNames.indices.filter { !library.isHidden(item, index: $0) }.map { Tone(item: item, index: $0) }
    }

    private func resolved(_ collection: ToneCollection) -> [Tone] {
        collection.tones.compactMap { reference in
            library.source(for: reference).map { Tone(item: $0, index: reference.index) }
        }
    }

    private func matchesTone(_ tone: Tone) -> Bool {
        let category = library.category(for: tone.item, index: tone.index)
        let sourceMatches = sourceFilter == nil || tone.item.id == sourceFilter
        let tags = library.tags(for: tone.item, index: tone.index)
        let tagMatches = tagFilter == nil || tags.contains { $0.caseInsensitiveCompare(tagFilter!) == .orderedSame }
        let termMatches = term.isEmpty || ([tone.name, tone.item.filename, library.displayName(for: tone.item), category.title, category.rawValue] + tags)
            .contains { $0.localizedCaseInsensitiveContains(term) }
        return sourceMatches && tagMatches && termMatches
    }

    private func toneCount(_ count: Int) -> String { "\(count) \(count == 1 ? "tone" : "tones")" }

    private func refreshToneAudit() {
        toneAuditReport = ToneFileAudit.scan(livesets: library.livesets, failedImports: library.failedImports,
            bytesFor: { library.originalURL(for: $0).flatMap { try? Data(contentsOf: $0) } },
            displayName: library.displayName(for:))
    }

    /// Rows in the order they are shown; the cursor moves over these.
    private var keyRows: [Tone] {
        switch route {
        case .liveset(let id): library.sortedLivesets().first(where: { $0.id == id }).map { tones($0) } ?? []
        case .collection(let id): library.collections.first(where: { $0.id == id }).map { resolved($0) } ?? []
        case nil: layout == .list ? shownCategories.flatMap { groupedTones[$0] ?? [] } : []
        }
    }

    /// Arrow keys move the cursor, Return loads the tone under it, Space favorites it.
    /// The library acts only when it has the keyboard: see `ToneKeys.Scope`.
    private func handleKey(_ event: NSEvent, scope: ToneKeys.Scope) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control]).isEmpty, scope.arrows else { return false }
        let rows = keyRows
        let key = event.charactersIgnoringModifiers ?? ""
        if key == ToneKeys.down || key == ToneKeys.up {
            guard !rows.isEmpty else { return false }
            cursor = ToneKeys.moved(current: cursor, over: rows.map(\.id), downward: key == ToneKeys.down)
            return true
        }
        guard scope.returnAndSpace, ToneKeys.action(for: key) != nil,
              let id = ToneKeys.target(current: cursor, over: rows.map(\.id)),
              let row = rows.first(where: { $0.id == id }) else { return false }
        switch ToneKeys.action(for: key) {
        case .load: loadTone(row.item, row.index)
        case .favorite: library.toggleFavorite(row.id)
        case nil: break
        }
        return true
    }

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
                    if draft.tones.contains(where: { ref in !allTones.contains(where: { $0.reference == ref }) }) {
                        Text("Hidden tones stay in this collection. Restore them in Manage library to view or remove them.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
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

private struct LibraryManagementSheet: View {
    private enum Page: String, CaseIterable, Identifiable {
        case hidden = "Hidden items"
        case errors = "File errors"
        var id: Self { self }
    }

    private struct HiddenTone: Identifiable {
        let item: ImportedLiveset
        let index: Int
        var id: String { item.toneID(at: index) }
    }

    @ObservedObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = .hidden

    private var hiddenLivesets: [ImportedLiveset] {
        library.livesets.filter { library.hiddenLivesetIDs.contains($0.id) }
            .sorted { library.displayName(for: $0).localizedCaseInsensitiveCompare(library.displayName(for: $1)) == .orderedAscending }
    }

    private var hiddenTones: [HiddenTone] {
        library.livesets.flatMap { item in
            item.toneNames.indices.filter { library.hiddenToneIDs.contains(item.toneID(at: $0)) }
                .map { HiddenTone(item: item, index: $0) }
        }
        .sorted { $0.item.toneNames[$0.index].localizedCaseInsensitiveCompare($1.item.toneNames[$1.index]) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Manage library").font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            Picker("Manage library", selection: $page) {
                ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 260)
            if page == .hidden { hiddenPage } else { errorsPage }
            Text("Hiding never deletes the original .tsl file or Workbench's imported copy.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 680, height: 490)
    }

    private var hiddenPage: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if hiddenLivesets.isEmpty && hiddenTones.isEmpty {
                    ContentUnavailableView("Nothing hidden", systemImage: "eye",
                        description: Text("Hidden livesets and tones will appear here for restoration."))
                }
                if !hiddenLivesets.isEmpty {
                    Text("Livesets").font(.headline)
                    ForEach(hiddenLivesets) { item in
                        managementRow(library.displayName(for: item), detail: item.filename, action: "Restore") {
                            _ = library.setLivesetHidden(item.id, hidden: false)
                        }
                    }
                }
                if !hiddenTones.isEmpty {
                    Text("Tones").font(.headline).padding(.top, 8)
                    ForEach(hiddenTones) { tone in
                        managementRow(tone.item.toneNames[tone.index],
                                      detail: library.displayName(for: tone.item) +
                                          (library.hiddenLivesetIDs.contains(tone.item.id) ? " · liveset also hidden" : ""),
                                      action: "Restore") {
                            _ = library.setToneHidden(tone.id, hidden: false)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var errorsPage: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Failed .tsl imports are listed here with their errors.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Scan Tone_files") { library.importToneFolder() }
                }
                let active = library.failedImports.filter { !$0.hidden }
                let hidden = library.failedImports.filter(\.hidden)
                if active.isEmpty && hidden.isEmpty {
                    ContentUnavailableView("No file errors", systemImage: "checkmark.circle",
                        description: Text("Files that fail to import will appear here with the reason."))
                }
                if !active.isEmpty {
                    Text("Needs attention · \(active.count)").font(.headline)
                    ForEach(active) { failure in errorRow(failure) }
                }
                if !hidden.isEmpty {
                    Text("Hidden errors · \(hidden.count)").font(.headline).padding(.top, 8)
                    ForEach(hidden) { failure in errorRow(failure) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func errorRow(_ failure: FailedImport) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(failure.filename).fontWeight(.medium).lineLimit(1)
                Text(failure.message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                Text(failure.attemptedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
            .help(failure.id + "\n" + failure.message)
            Spacer(minLength: 8)
            if !failure.hidden {
                Button("Retry") { library.retryFailedImport(failure.id) }
            }
            Button(failure.hidden ? "Show" : "Hide") {
                _ = library.setFailedImportHidden(failure.id, hidden: !failure.hidden)
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }

    private func managementRow(_ title: String, detail: String, action: String,
                               perform: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.medium)
                Text(detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button(action, action: perform)
        }
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// Keyboard shortcuts for the tone lists, kept apart from the view so they can be tested.
enum ToneKeys {
    enum Action { case load, favorite }

    /// Who has the keyboard at the moment a key goes down.
    struct Scope: Equatable {
        let typing: Bool
        let controlFocused: Bool
        let pointerInside: Bool
        let nothingFocused: Bool

        /// Arrows act when nothing is typed and the pointer rests on the library, or no control has focus.
        var arrows: Bool { !typing && (pointerInside || nothingFocused) }
        /// Return and Space also stay away from a focused button, which uses the same keys.
        var returnAndSpace: Bool { arrows && !controlFocused }
    }
    /// The characters AppKit reports for the down and up arrow keys.
    static let down = "\u{F701}"
    static let up = "\u{F702}"

    /// Where the cursor lands after an arrow key. It starts on the first tone and stops at the ends.
    static func moved(current: String?, over ids: [String], downward: Bool) -> String? {
        guard !ids.isEmpty else { return nil }
        let index = current.flatMap { ids.firstIndex(of: $0) }
        return ids[index.map { downward ? min($0 + 1, ids.count - 1) : max($0 - 1, 0) } ?? 0]
    }

    /// What a key does to the tone under the cursor; nil when the key is not a shortcut.
    static func action(for characters: String?) -> Action? {
        switch characters {
        case "\r", "\u{3}": .load
        case " ": .favorite
        default: nil
        }
    }

    /// The tone Return or Space acts on: only a cursor that sits on a row that is still shown.
    static func target(current: String?, over ids: [String]) -> String? {
        current.flatMap { ids.contains($0) ? $0 : nil }
    }
}

/// Watches keys for the library's own window and reports who has the keyboard.
private struct ToneKeyMonitor: NSViewRepresentable {
    let action: (NSEvent, ToneKeys.Scope) -> Bool
    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ nsView: Watcher, context: Context) { nsView.action = action }

    final class Watcher: NSView {
        var action: ((NSEvent, ToneKeys.Scope) -> Bool)?
        private var monitor: Any?
        override func viewDidMoveToWindow() {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }
                let responder = window.firstResponder
                let responderName = responder.map { String(describing: type(of: $0)) } ?? ""
                let onScreen = window.convertToScreen(convert(bounds, to: nil))
                let scope = ToneKeys.Scope(
                    typing: responder is NSTextView,
                    controlFocused: responder is NSControl,
                    pointerInside: onScreen.contains(NSEvent.mouseLocation),
                    nothingFocused: responder is NSWindow || responder === window.contentView || responderName.hasPrefix("NSHostingView"))
                return self.action?(event, scope) == true ? nil : event
            }
        }
        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }
}

extension ToneCategory {
    /// Owner-approved rule-safe palette (6 Dec 2026): no red, orange or blue-family hues.
    var tint: Color {
        switch self {
        case .metal: Color(hex: 0x58595B)
        case .distortion: Color(hex: 0xFF2D55)
        case .overdrive: Color(hex: 0xFFCC00)
        case .fuzz: Color(hex: 0xAF52DE)
        case .clean: Color(hex: 0x28CD41)
        case .ambient: Color(hex: 0x8E8E93)
        case .delay: Color(hex: 0x7D53C6)
        case .reverb: Color(hex: 0xA2845E)
        case .modulation: Color(hex: 0xA7C94F)
        case .synth: Color(hex: 0xC7A0F5)
        case .octave: Color(hex: 0xFF9EBD)
        case .uncategorized: .secondary
        }
    }
}

struct OriginBadge: View {
    let origin: ToneOrigin
    var note: String? = nil
    private var isDraft: Bool {
        if case .draft = origin { return true }
        return false
    }

    var body: some View {
        Text(origin.badge)
            .font(.caption2.weight(.medium))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(.quaternary.opacity(0.5), in: Capsule())
            .overlay { Capsule().strokeBorder(.secondary, style: StrokeStyle(lineWidth: 1, dash: isDraft ? [3, 2] : [])) }
            .foregroundStyle(.secondary)
            .help([origin.note, note].compactMap { $0 }.joined(separator: "\n"))
            .accessibilityLabel(origin.badge)
    }
}
