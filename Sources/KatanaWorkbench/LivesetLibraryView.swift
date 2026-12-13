import SwiftUI
import AppKit
struct LivesetLibraryView: View {
    enum Route: Equatable { case liveset(String); case collection(UUID) }
    private enum LibraryMode: String, CaseIterable, Identifiable { case livesets = "Livesets"; case tones = "All tones"; var id: Self { self } }
    private enum ToneLayout: String { case list, grid }
    private enum TagFilterMode: String, CaseIterable, Identifiable { case any = "Any effect"; case primary = "Primary effect"; var id: Self { self } }
    private struct Tone: Identifiable { let item: ImportedLiveset; let index: Int; let name: String; var id: String { item.toneID(at: index) }; var reference: ToneReference { ToneReference(livesetID: item.id, index: index) } }
    private struct Editor: Identifiable { let id = UUID(); var collectionID: UUID?; var item: ImportedLiveset?; var name = ""; var tones: [ToneReference] = [] }
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    let recentIDs: [String]
    private enum Ordering: String, CaseIterable {
        case category = "Category", name = "Name", added = "Recently added"
        case played = "Recently played", favorites = "Favorites first"
    }
    @State private var ordering: Ordering = .category
    @State private var reviewing = false
    @Binding var route: Route?
    let loadTone: (ImportedLiveset, Int) -> Void
    let prepareHandoff: (ImportedLiveset, String?) -> Void
    let saveToSlot: (ImportedLiveset, Int) -> Void
    @State private var mode: LibraryMode = .tones
    @State private var query = ""
    @State private var categoryFilter: ToneCategory?
    @State private var tagFilters: Set<String> = []
    @State private var tagFilterMode: TagFilterMode = .any
    @State private var showsTagPopover = false
    @State private var tagSearch = ""
    @State private var sourceFilter: String?
    @AppStorage("allTonesLayout") private var layout: ToneLayout = .list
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
    private var allTones: [Tone] { library.sortedTones().compactMap { reference in library.source(for: reference).map { Tone(item: $0, index: reference.index, name: library.toneDisplayName(for: $0, index: reference.index)) } } }
    private var failedToneIDs: Set<String> { guard let toneAuditReport else { return [] }; return ToneFileAudit.failedToneIDs(report: toneAuditReport, patch1Records: library.patch1AuditRecords, fullToneRecords: library.fullToneAuditRecords) }
    private var failedToneIDsToHide: Set<String> { failedToneIDs.subtracting(library.hiddenToneIDs).subtracting(library.shownFailedToneIDs) }
    private var tonesInAllTones: [Tone] { let excluded = failedToneIDs.subtracting(library.shownFailedToneIDs); return allTones.filter { !excluded.contains($0.id) } }
    private var term: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var results: [Tone] {
        let filtered = tonesInAllTones.filter(matchesTone)
        switch ordering {
        case .category:
            let groups = Dictionary(grouping: filtered) { library.category(for: $0.item, index: $0.index) }
            return shownCategories.flatMap { groups[$0] ?? [] }
        case .name: return filtered.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .added: return filtered.sorted { $0.item.importedAt > $1.item.importedAt }
        case .favorites: return filtered.sorted { library.favoriteIDs.contains($0.id) && !library.favoriteIDs.contains($1.id) }
        case .played:
            let ranks = Dictionary(uniqueKeysWithValues: recentIDs.enumerated().map { ($0.element, $0.offset) })
            return filtered.sorted { ranks[$0.id, default: Int.max] < ranks[$1.id, default: Int.max] }
        }
    }
    private var sourceLivesets: [ImportedLiveset] { let ids = Set(tonesInAllTones.filter { tone in categoryFilter == nil || library.category(for: tone.item, index: tone.index) == categoryFilter }.map(\.item.id)); return library.sortedLivesets().filter { ids.contains($0.id) } }
    private var shownCategories: [ToneCategory] { categoryFilter.map { [$0] } ?? ToneCategory.primaryCases + [.metal, .ambient] }
    private var visibleToneCount: Int { results.count }
    private var pending: [Tone] {
        tonesInAllTones.filter { !library.hasExplicitCategory(for: $0.item, index: $0.index) || library.suggestedCategories[$0.id] != nil }
    }
    var body: some View {
        ZStack(alignment: .topLeading) {
            landing.opacity(route == nil ? 1 : 0).allowsHitTesting(route == nil).accessibilityHidden(route != nil)
            if route == nil { Button("Find") { searchFocused = true }.keyboardShortcut("f").hidden() }
            switch route {
            case .liveset(let id): if let item = library.sortedLivesets().first(where: { $0.id == id }) { detail(title: library.displayName(for: item), tones: tones(item), item: item) } else { unavailableDetail }
            case .collection(let id): if let collection = library.collections.first(where: { $0.id == id }) { detail(title: collection.name, tones: resolved(collection), collection: collection) } else { unavailableDetail }
            case nil: EmptyView()
            }
        }
        .onChange(of: route) { _, _ in cursor = nil }
        .background(ToneKeyMonitor(action: handleKey))
        .onAppear { refreshToneAudit() }
        .onChange(of: library.livesets) { _, _ in refreshToneAudit() }
        .onChange(of: library.failedImports) { _, _ in refreshToneAudit() }
        .onChange(of: library.patch1AuditRecords) { _, _ in refreshToneAudit() }
        .onChange(of: library.fullToneAuditRecords) { _, _ in refreshToneAudit() }
        .sheet(item: $editor) { editor in EditLibraryEntry(draft: editor, allTones: allTones, sourceName: library.displayName(for:), save: { draft in if let item = draft.item { return library.rename(item, to: draft.name) }; return library.saveCollection(id: draft.collectionID ?? draft.id, name: draft.name, tones: draft.tones) }) }
        .sheet(isPresented: $showsManager) { LibraryManagementSheet(library: library) }
        .sheet(isPresented: $reviewing) { categoryReview }
        .confirmationDialog("Hide “\(toneToHide?.name ?? "")” from the library?", isPresented: Binding(get: { toneToHide != nil }, set: { if !$0 { toneToHide = nil } }), titleVisibility: .visible) { Button("Hide tone", role: .destructive) { if let toneToHide { _ = library.setToneHidden(toneToHide.id, hidden: true) }; toneToHide = nil }; Button("Cancel", role: .cancel) { toneToHide = nil } } message: { Text("The original .tsl and app copy stay intact. Restore this tone from Manage library.") }
        .confirmationDialog("Hide “\(livesetToHide.map { library.displayName(for: $0) } ?? "")” from the library?", isPresented: Binding(get: { livesetToHide != nil }, set: { if !$0 { livesetToHide = nil } }), titleVisibility: .visible) { Button("Hide liveset", role: .destructive) { if let livesetToHide, library.setLivesetHidden(livesetToHide.id, hidden: true) { route = nil }; livesetToHide = nil }; Button("Cancel", role: .cancel) { livesetToHide = nil } } message: { Text("Its tones disappear from Workbench, but the original .tsl and app copy stay intact. Restore it from Manage library.") }
        .confirmationDialog("Hide \(tonesToHide.count) failed tone\(tonesToHide.count == 1 ? "" : "s") from the library?", isPresented: $confirmsHideFailed, titleVisibility: .visible) { Button("Hide failed tones", role: .destructive) { _ = library.setTonesHidden(tonesToHide, hidden: true); tonesToHide = [] }; Button("Cancel", role: .cancel) { tonesToHide = [] } } message: { Text("These tones will be hidden from Livesets, All tones, and Favorites. Original .tsl files and audit results stay intact. Restore them from Manage library.") }
    }
    private var landing: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tones").font(.largeTitle.bold())
                Spacer(minLength: 8)
                ViewThatFits(in: .horizontal) {
                    HStack { importMenu; Button("New collection…") { editor = Editor() }.disabled(allTones.isEmpty); Button("Manage library…") { showsManager = true } }
                    Menu("Library actions") { importMenuItems; Divider(); Button("New collection…") { editor = Editor() }.disabled(allTones.isEmpty); Button("Manage library…") { showsManager = true } }
                }
            }
            Text("Browse, organize, and prepare your Katana sounds.").font(.callout).foregroundStyle(.secondary)
            libraryCount
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { modePicker; searchField.frame(minWidth: 240); keyHint.fixedSize() }
                HStack(spacing: 12) { modePicker; searchField.frame(minWidth: 240) }
            }
            if mode == .tones { allTonesView } else { groupedLibrary }
        }
    }
    private var modePicker: some View {
        Picker("Library view", selection: $mode) { ForEach(LibraryMode.allCases) { mode in Text(mode.rawValue).tag(mode) } }.pickerStyle(.segmented).labelsHidden().frame(width: 180)
    }
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search livesets and tones", text: $query).textFieldStyle(.plain).focused($searchFocused).accessibilityLabel("Search livesets and tones")
            if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Clear search") }
        }
        .padding(9).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
    private var keyHint: some View { Text("↑↓ move · Return loads · Space favorites").font(.caption).foregroundStyle(.secondary) }
    private var libraryCount: some View {
        HStack(spacing: 7) {
            Image(systemName: "waveform").foregroundStyle(Color.brandOrange)
            Text("\(library.sortedLivesets().count) \(library.sortedLivesets().count == 1 ? "liveset" : "livesets")")
            Text("·").foregroundStyle(.tertiary)
            Text(mode == .tones ? ((!term.isEmpty || categoryFilter != nil || sourceFilter != nil || !tagFilters.isEmpty) ? "\(visibleToneCount) of \(toneCount(tonesInAllTones.count))" : toneCount(tonesInAllTones.count)) : toneCount(allTones.count))
            if mode == .tones && !pending.isEmpty {
                Button("Review categories (\(pending.count))") { reviewing = true }.buttonStyle(.link)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize()
    }
    private var importMenu: some View { Menu("Import") { importMenuItems }.fixedSize().buttonStyle(.bordered).tint(.gray) }
    @ViewBuilder private var importMenuItems: some View { Button("Import from Tone_files") { library.importToneFolder() }; Button("Import downloads") { library.importDownloads() }; Button("Choose .tsl files…") { library.showImportPanel() } }
    private var allTonesView: some View {
        let rows = results
        let count = rows.count
        return VStack(alignment: .leading, spacing: 8) {
            if !failedToneIDsToHide.isEmpty {
                HStack(spacing: 10) { Label("\(failedToneIDsToHide.count) failed tone\(failedToneIDsToHide.count == 1 ? "" : "s") excluded from All tones", systemImage: "exclamationmark.triangle.fill").font(.callout.weight(.medium)); Spacer(minLength: 4); Button("Hide failed from library…") { tonesToHide = failedToneIDsToHide; confirmsHideFailed = true }.controlSize(.small).help("Hide failed tones from Livesets and Favorites too; restore them from Manage library") }.padding(9).background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }
            HStack(spacing: 8) {
                Text("Category").font(.caption).foregroundStyle(.secondary)
                ScrollView(.horizontal) { HStack(spacing: 5) { categoryPill("All", category: nil); ForEach(ToneCategory.primaryCases) { category in categoryPill(category.title, category: category) } }.padding(2) }.scrollIndicators(.hidden).frame(maxWidth: .infinity, alignment: .leading)
                Button { showsTagPopover.toggle() } label: {
                    HStack(spacing: 4) { Image(systemName: "bolt.horizontal"); Text("Effects"); if !tagFilters.isEmpty { Text("\(tagFilters.count)").font(.caption2.weight(.bold)).padding(.horizontal, 5).padding(.vertical, 1).background(Color.brandOrange, in: Capsule()).foregroundStyle(.white) } }
                        .font(.caption.weight(tagFilters.isEmpty ? .medium : .semibold)).lineLimit(1).fixedSize()
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(tagFilters.isEmpty ? Color.primary.opacity(0.06) : Color.brandOrange.opacity(0.16), in: Capsule())
                        .foregroundStyle(tagFilters.isEmpty ? Color.primary : Color.brandOrange)
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).popover(isPresented: $showsTagPopover, arrowEdge: .bottom) { tagsPopover }
                    .accessibilityLabel(tagFilters.isEmpty ? "Filter by effects" : "Filter by effects, \(tagFilters.count) active")
                    .help("Filter tones by effects, searchable")
            }
            HStack(spacing: 8) {
                Menu { Button("All sources") { sourceFilter = nil }; if !sourceLivesets.isEmpty { Divider() }; ForEach(sourceLivesets) { item in Button(library.displayName(for: item)) { sourceFilter = item.id } } } label: { Label { Text(sourceFilter.flatMap { id in sourceLivesets.first(where: { $0.id == id }).map { library.displayName(for: $0) } } ?? "All sources").lineLimit(1).truncationMode(.middle).frame(maxWidth: 155, alignment: .leading) } icon: { Image(systemName: "books.vertical") } }.controlSize(.small).frame(width: 205, alignment: .leading).help("Filter tones by source liveset")
                Picker("Sort", selection: $ordering) {
                    ForEach(Ordering.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.frame(maxWidth: 205).onChange(of: ordering) { _, _ in cursor = nil }
                Spacer(minLength: 0)
                Picker("Tone layout", selection: $layout) { Image(systemName: "list.bullet").accessibilityLabel("List").tag(ToneLayout.list); Image(systemName: "square.grid.2x2").accessibilityLabel("Grid").tag(ToneLayout.grid) }.pickerStyle(.segmented).labelsHidden().frame(width: 70)
            }
            if !tagFilters.isEmpty {
                HStack(spacing: 6) {
                    ForEach(tagFilters.sorted(), id: \.self) { tagName in
                        Button { tagFilters.remove(tagName) } label: {
                            HStack(spacing: 4) { Text(tagName); Image(systemName: "xmark").font(.caption2.weight(.bold)) }
                                .font(.caption).lineLimit(1).fixedSize()
                                .padding(.horizontal, 9).frame(minHeight: 28)
                                .background(Color.brandOrange.opacity(0.16), in: Capsule())
                                .foregroundStyle(Color.brandOrange)
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("Remove tag filter \(tagName)")
                    }
                    Button("Clear all") { tagFilters = [] }.buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(tagFilterMode == .primary ? "Primary · " : "")\(count) \(count == 1 ? "tone" : "tones") match").font(.caption).foregroundStyle(.secondary)
                }
            }
            if count == 0 { ContentUnavailableView("No matching tones", systemImage: "magnifyingglass", description: Text("Try a different category or search term.")) }
            else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4, pinnedViews: [.sectionHeaders]) {
                            if ordering == .category {
                                let grouped = Dictionary(grouping: rows) { library.category(for: $0.item, index: $0.index) }
                                ForEach(shownCategories) { category in
                                    if let tones = grouped[category] {
                                        Section { toneResults(tones) } header: {
                                            HStack {
                                                Capsule().fill(category.tint).frame(width: 3, height: 13)
                                                Text(category.title).font(.headline)
                                                Text(toneCount(tones.count)).font(.caption).foregroundStyle(.secondary)
                                                Spacer()
                                            }.padding(.vertical, 6).background(.regularMaterial).accessibilityAddTraits(.isHeader)
                                        }
                                    }
                                }
                            } else { toneResults(rows) }
                        }
                    }.onChange(of: cursor) { _, id in if let id { proxy.scrollTo(id) } }
                }.id(ordering.rawValue + (categoryFilter?.rawValue ?? ""))
            }
        }
    }
    @ViewBuilder private func toneResults(_ rows: [Tone]) -> some View {
        if layout == .grid {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 245), spacing: 8)], spacing: 8) {
                ForEach(rows) { tone in toneTile(tone, category: library.category(for: tone.item, index: tone.index)) }
            }
        } else {
            ForEach(rows) { tone in toneRow(tone, showSource: true).id(tone.id) }
        }
    }

    private var categoryReview: some View {
        let rows = pending
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Review categories").font(.title2.bold())
                Spacer()
                Text("\(rows.count) remaining")
                Button("Done") { reviewing = false }.keyboardShortcut(.cancelAction)
            }
            Text("Choose a category for each tone. Changes save immediately and keep your effects.").foregroundStyle(.secondary)
            if rows.isEmpty {
                ContentUnavailableView("All categories reviewed", systemImage: "checkmark.circle")
            } else {
                List(rows) { tone in
                    let suggested = library.suggestedCategories[tone.id] ?? library.category(for: tone.item, index: tone.index)
                    HStack {
                        VStack(alignment: .leading) {
                            Text(tone.name).font(.headline)
                            Text(library.displayName(for: tone.item)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Use \(suggested.title)") { _ = library.setCategories([tone.reference: suggested]) }
                        Menu("Choose…") {
                            ForEach(ToneCategory.primaryCases) { category in
                                Button(category.title) { _ = library.setCategories([tone.reference: category]) }
                            }
                        }.fixedSize()
                    }.padding(.vertical, 5)
                }
            }
            if let error = library.errorMessage { Text(error).foregroundStyle(.red) }
        }.padding(20).frame(width: 620, height: 460)
    }

    private func categoryPill(_ title: String, category: ToneCategory?) -> some View {
        // Pills stay neutral. The category palette (pinned by CategoryPaletteTests) lives only in the small section-header bars, not as a rainbow across the filter row.
        let selected = categoryFilter == category
        return Button { categoryFilter = category; sourceFilter = nil } label: { Text(title).font(.caption.weight(selected ? .semibold : .medium)).lineLimit(1).padding(.horizontal, 9).padding(.vertical, 5).background(selected ? Color.brandOrange : Color.primary.opacity(0.06), in: Capsule()).foregroundStyle(selected ? Color.white : Color.primary).contentShape(Rectangle()) }.buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
    }
    // MARK: - Tag filter popover (single taxonomy source: TagTaxonomy)
    private var contextTones: [Tone] { tonesInAllTones.filter(matchesNonTagFilters) }
    private func tagCount(for tagName: String) -> Int { contextTones.filter { tone in library.tags(for: tone.item, index: tone.index).contains { $0.caseInsensitiveCompare(tagName) == .orderedSame } }.count }
    private func tagFilterMatches(_ tone: Tone) -> Bool {
        let selected = Array(tagFilters)
        guard !selected.isEmpty else { return true }
        if tagFilterMode == .primary { return TagTaxonomy.primaryMatches(library.effects(for: tone.item, index: tone.index), selected: selected) }
        return TagTaxonomy.matches(library.tags(for: tone.item, index: tone.index), selected: selected)
    }
    private var visibleTags: [ToneTag] {
        let q = tagSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        return TagTaxonomy.allTags.filter { q.isEmpty || $0.rawValue.localizedCaseInsensitiveContains(q) }
    }
    private var tagsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search effects...", text: $tagSearch).textFieldStyle(.plain).accessibilityLabel("Search effects")
                if !tagSearch.isEmpty { Button { tagSearch = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Clear tag search") }
                Spacer()
                if !tagFilters.isEmpty { Button("Clear all") { tagFilters = [] }.buttonStyle(.plain).foregroundStyle(Color.brandOrange) }
                Button("Done") { showsTagPopover = false }.buttonStyle(.borderedProminent).tint(Color.brandOrange).controlSize(.small)
            }
            Picker("Effect match", selection: $tagFilterMode) { ForEach(TagFilterMode.allCases) { mode in Text(mode.rawValue).tag(mode) } }.pickerStyle(.segmented).labelsHidden()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 6)], spacing: 6) {
                        ForEach(visibleTags, id: \.self) { tag in
                            tagChip(tag.rawValue, count: tagCount(for: tag.rawValue))
                            }
                    }
                    if visibleTags.isEmpty { Text("No effects match “\(tagSearch)”.").font(.callout).foregroundStyle(.secondary) }
                }
            }
            .frame(width: 430, height: 350)
        }.padding(14)
    }
    private func tagChip(_ name: String, count: Int) -> some View {
        let isOn = tagFilters.contains(name)
        return Button { if isOn { tagFilters.remove(name) } else { tagFilters.insert(name) } } label: {
            HStack(spacing: 4) { if isOn { Image(systemName: "checkmark").font(.caption.weight(.bold)) }; Text(name); Text("(\(count))").foregroundStyle(isOn ? Color.white.opacity(0.8) : Color.secondary) }
                .font(.caption).lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(minHeight: 32)
                .background(isOn ? Color.brandOrange : Color.primary.opacity(0.06), in: Capsule())
                .foregroundStyle(isOn ? Color.white : Color.primary)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(name), \(count) \(count == 1 ? "tone" : "tones"), \(isOn ? "selected" : "not selected")")
    }
    private var groupedLibrary: some View {
        let collections = library.collections.filter { collection in term.isEmpty || collection.name.localizedCaseInsensitiveContains(term) || resolved(collection).contains(where: matchesTone) }
        let items = library.sortedLivesets().filter { term.isEmpty || tones($0).contains(where: matchesTone) }
        let sets = items.filter { $0.toneNames.count != 1 }; let singles = items.filter { $0.toneNames.count == 1 }
        return Group {
            if collections.isEmpty && items.isEmpty { ContentUnavailableView(library.sortedLivesets().isEmpty ? "No visible livesets" : "No matching livesets", systemImage: "books.vertical", description: Text(library.sortedLivesets().isEmpty ? "Use Import to add .tsl files, or restore hidden items in Manage library." : "Try a tone name or source filename.")) }
            else { ScrollView { LazyVStack(alignment: .leading, spacing: 6) { if !collections.isEmpty { sectionTitle("Collections"); ForEach(collections) { collection in libraryRow(collection.name, count: resolved(collection).count, icon: "square.stack", tint: .gray, target: .collection(collection.id)) } }; if !sets.isEmpty { sectionTitle("Imported livesets"); ForEach(sets) { item in livesetRow(item) } }; if !singles.isEmpty { DisclosureGroup("Single-tone files (\(singles.count))", isExpanded: Binding(get: { singlesExpanded || !term.isEmpty }, set: { singlesExpanded = $0 })) { ForEach(singles) { item in livesetRow(item) } }.padding(.top, 6) } } } }
        }
    }
    private func sectionTitle(_ name: String) -> some View { Text(name).font(.headline).foregroundStyle(.secondary).padding(.top, 7) }
    private func livesetRow(_ item: ImportedLiveset) -> some View {
        HStack(spacing: 8) {
            libraryRow(library.displayName(for: item), count: tones(item).count, icon: "waveform", tint: .brandOrange, target: .liveset(item.id), origin: item.origin).help(item.filename)
            let favorite = library.favoriteIDs.contains("liveset:" + item.id)
            Button { library.toggleFavorite("liveset:" + item.id) } label: { Image(systemName: favorite ? "heart.fill" : "heart").foregroundStyle(favorite ? Color.brandOrange : Color.primary.opacity(0.82)) }.buttonStyle(.borderless).accessibilityLabel("\(favorite ? "Remove" : "Add") \(library.displayName(for: item)) \(favorite ? "from" : "to") favorites")
        }
    }
    private func libraryRow(_ name: String, count: Int, icon: String, tint: Color, target: Route, origin: ToneOrigin? = nil) -> some View {
        Button { route = target } label: { HStack(spacing: 10) { Image(systemName: icon).frame(width: 28, height: 28).foregroundStyle(tint).background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 7)).accessibilityHidden(true); Text(name).fontWeight(.medium).lineLimit(1); if let origin { OriginBadge(origin: origin) }; Spacer(); Text(toneCount(count)).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary).accessibilityHidden(true) }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
    private func detail(title: String, tones: [Tone], item: ImportedLiveset? = nil, collection: ToneCollection? = nil) -> some View {
        return VStack(alignment: .leading, spacing: 12) {
            backButton
            HStack { Text(title).font(.largeTitle.bold()); Spacer(); if let item { Button("Rename…") { editor = Editor(item: item, name: library.displayName(for: item)) }; Menu("Liveset actions") { Button("Export original .tsl…") { library.showExportPanel(for: item) }; Button("Prepare for Tone Studio…") { prepareHandoff(item, nil) }; Divider(); Button("Hide liveset from library…", role: .destructive) { livesetToHide = item } }.fixedSize().buttonStyle(.bordered).tint(.gray) }; if let collection { Button("Edit collection…") { editor = Editor(collectionID: collection.id, name: collection.name, tones: collection.tones) }; Menu { Button("Remove collection…", role: .destructive) { collectionToRemove = collection } } label: { Image(systemName: "ellipsis.circle") }.fixedSize().buttonStyle(.bordered).tint(.gray).accessibilityLabel("Collection actions") } }
            Text("\(toneCount(tones.count)) · \(item?.device ?? "Collection")" + (item?.origin.map { " · " + $0.badge } ?? "")).foregroundStyle(.secondary)
            if tones.isEmpty {
                ContentUnavailableView("No visible tones", systemImage: "books.vertical", description: Text(collection != nil ? "This collection has no visible tones. Its tones may be hidden, or point to tones no longer in the library. Edit the collection or restore hidden tones in Manage library." : "This liveset has no visible tones. Tones may be hidden — restore them in Manage library — or the file had no tones to import."))
            } else {
                Text("Tones").font(.headline)
                ScrollViewReader { proxy in ScrollView { LazyVStack(spacing: 4) { ForEach(tones) { tone in toneRow(tone, showSource: collection != nil).id(tone.id) } } }.onChange(of: cursor) { _, id in if let id { proxy.scrollTo(id) } } }
            }
            if let item { Text(item.filename).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) } else { DisclosureGroup("Source files") { ForEach(Array(Set(tones.map { $0.item.filename })).sorted(), id: \.self) { Text($0) } }.font(.caption) }
        }
        .confirmationDialog("Remove “\(collectionToRemove?.name ?? "")”?", isPresented: Binding(get: { collectionToRemove != nil }, set: { if !$0 { collectionToRemove = nil } }), titleVisibility: .visible) { Button("Remove collection", role: .destructive) { if let collectionToRemove, library.removeCollection(id: collectionToRemove.id) { route = nil }; collectionToRemove = nil }; Button("Cancel", role: .cancel) { collectionToRemove = nil } } message: { Text("The collection disappears from Workbench. Its tones stay in their livesets and in Favorites.") }
    }
    private var backButton: some View { Button { route = nil } label: { Label("Back to Tones", systemImage: "chevron.left") }.buttonStyle(.borderless) }
    private var unavailableDetail: some View { VStack(alignment: .leading) { backButton; Text("This library entry is unavailable.") } }
    private func toneRow(_ tone: Tone, showSource: Bool = false) -> some View {
        let active = !connection.checking && connection.loadedToneID == tone.id
        return HStack(spacing: 8) { toneLabel(tone, showSource: showSource, inline: true); Spacer(); if active { Label("On amp", systemImage: "speaker.wave.2").font(.caption).foregroundStyle(Color.brandOrange) }; toneActions(tone); ToneFavoriteButton(library: library, item: tone.item, index: tone.index) }.padding(8).background(active ? Color.brandOrange.opacity(0.12) : cursor == tone.id ? Color.brandOrange.opacity(0.10) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 9)).overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)).overlay(alignment: .leading) { if cursor == tone.id { Capsule().fill(Color.brandOrange).frame(width: 3).padding(.vertical, 3) } }
    }
    private func toneActions(_ tone: Tone) -> some View {
        Group {
            Menu { let current = library.category(for: tone.item, index: tone.index); if let suggestion = library.suggestedCategories[tone.id] ?? current.legacySuggestion { Button("Accept suggestion: \(suggestion.title) + \((library.suggestedTags[tone.id] ?? (current == .metal ? ["Metal"] : ["Ambient"])).joined(separator: ", "))") { _ = library.confirmClassification(for: tone.reference) }; Divider() } else if !library.hasExplicitCategory(for: tone.item, index: tone.index) { Button("Accept suggestion: \(current.title)") { _ = library.confirmClassification(for: tone.reference) }; Divider() }; ForEach(ToneCategory.primaryCases) { category in Button { library.setCategories([tone.reference: category]) } label: { if current == category { Label(category.title, systemImage: "checkmark") } else { Text(category.title) } } } } label: { Label("Change category", systemImage: "tag").labelStyle(.iconOnly) }.menuIndicator(.hidden).fixedSize().accessibilityLabel("Change category for \(tone.name)").help("Change tone category")
            effectEditMenu(tone)
            Menu { Button("Save to amp slot…") { saveToSlot(tone.item, tone.index) }.disabled(connection.slotGate != .ready).help(connection.currentName == nil ? "Connect amp to enable" : connection.slotGate.line); Divider(); Button("Hide tone from library…", role: .destructive) { toneToHide = tone } } label: { Image(systemName: "ellipsis") }.menuIndicator(.hidden).fixedSize().accessibilityLabel("More actions for \(tone.name)").help("Save to an amp slot or hide this tone")
            Button { loadTone(tone.item, tone.index) } label: { Label("Load", systemImage: "speaker.wave.2.fill") }.buttonStyle(.borderedProminent).tint(connection.canLoad ? Color.brandOrange : Color.gray).opacity(connection.canLoad ? 1 : 0.55).disabled(!connection.canLoad).help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Load \(tone.name) on the amp").accessibilityLabel("Load \(tone.name) on amp").controlSize(.regular)
        }.controlSize(.small)
    }
    private func toneTileActions(_ tone: Tone) -> some View {
        Group {
            Menu {
                let current = library.category(for: tone.item, index: tone.index)
                if let suggestion = library.suggestedCategories[tone.id] ?? current.legacySuggestion { Button("Accept suggestion: \(suggestion.title)") { _ = library.confirmClassification(for: tone.reference) }; Divider() } else if !library.hasExplicitCategory(for: tone.item, index: tone.index) { Button("Accept suggestion: \(current.title)") { _ = library.confirmClassification(for: tone.reference) }; Divider() }
                Section("Category") { ForEach(ToneCategory.primaryCases) { category in Button { library.setCategories([tone.reference: category]) } label: { if current == category { Label(category.title, systemImage: "checkmark") } else { Text(category.title) } } } }
                Menu("Effects") { Section("Primary effect") { effectEditMenuItems(tone, slot: 0) }; Section("Secondary effect") { effectEditMenuItems(tone, slot: 1) } }
                Divider()
                Button("Save to amp slot…") { saveToSlot(tone.item, tone.index) }.disabled(connection.slotGate != .ready)
                Button("Hide tone from library…", role: .destructive) { toneToHide = tone }
            } label: { Label("Tone actions", systemImage: "ellipsis").labelStyle(.iconOnly) }.menuIndicator(.hidden).fixedSize().accessibilityLabel("Tone actions for \(tone.name)").help("Change category, effects, or save to slot")
            Button { loadTone(tone.item, tone.index) } label: { Label("Load", systemImage: "speaker.wave.2.fill") }.buttonStyle(.borderedProminent).tint(connection.canLoad ? Color.brandOrange : Color.gray).opacity(connection.canLoad ? 1 : 0.55).disabled(!connection.canLoad).help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Load \(tone.name) on the amp").accessibilityLabel("Load \(tone.name) on amp")
        }.controlSize(.small)
    }
    @ViewBuilder
    private func effectEditMenu(_ tone: Tone) -> some View {
        Menu {
            Section("Primary effect") { effectEditMenuItems(tone, slot: 0) }
            Section("Secondary effect") { effectEditMenuItems(tone, slot: 1) }
        } label: { Label("Edit effects", systemImage: "bolt.horizontal").labelStyle(.iconOnly) }
            .menuIndicator(.hidden).fixedSize().accessibilityLabel("Edit primary and secondary effects for \(tone.name)").help("Choose one primary effect and one optional secondary effect")
    }
    @ViewBuilder
    private func effectEditMenuItems(_ tone: Tone, slot: Int? = nil) -> some View {
        let effects = library.effects(for: tone.item, index: tone.index)
        if let slot {
            Button("None") { setEffect(nil, slot: slot, for: tone) }
            ForEach(TagTaxonomy.allTags, id: \.self) { tag in
                Button { setEffect(tag.rawValue, slot: slot, for: tone) } label: {
                    let selected = effects.indices.contains(slot) && effects[slot].caseInsensitiveCompare(tag.rawValue) == .orderedSame
                    HStack(spacing: 8) {
                        Image(systemName: TagTaxonomy.symbolName(for: tag))
                        Text(tag.rawValue)
                        Spacer()
                        if selected { Image(systemName: "checkmark") }
                    }
                }
            }
        } else {
            Text("Choose a slot first")
        }
    }
    private func setEffect(_ effect: String?, slot: Int, for tone: Tone) {
        var effects = library.effects(for: tone.item, index: tone.index)
        if slot == 0 {
            if let effect { effects = [effect] + effects.filter { $0.caseInsensitiveCompare(effect) != .orderedSame }.prefix(1) }
            else { effects = Array(effects.dropFirst()) }
        } else if let effect, effects.first?.caseInsensitiveCompare(effect) != .orderedSame {
            effects = Array(effects.prefix(1)) + [effect]
        } else if slot < effects.count {
            effects.removeLast()
        }
        _ = library.setEffects(effects, for: tone.reference)
    }
    private func toneTile(_ tone: Tone, category: ToneCategory) -> some View {
        let active = !connection.checking && connection.loadedToneID == tone.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack { toneLabel(tone, showSource: true, emphasizedTitle: true); Spacer(minLength: 4); ToneFavoriteButton(library: library, item: tone.item, index: tone.index) }
            HStack(spacing: 8) { toneTileActions(tone); Spacer(minLength: 0); if active { Label("On amp", systemImage: "speaker.wave.2").font(.caption).foregroundStyle(Color.brandOrange) } }
        }.padding(10).frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading).background(active ? Color.brandOrange.opacity(0.12) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
    private func toneLabel(_ tone: Tone, showSource: Bool, inline: Bool = false, emphasizedTitle: Bool = false) -> some View {
        let defaultSource = library.displayName(for: tone.item); let filenameSource = (tone.item.filename as NSString).deletingPathExtension; let source = !term.isEmpty && !tone.name.localizedCaseInsensitiveContains(term) && tone.item.filename.localizedCaseInsensitiveContains(term) ? filenameSource : defaultSource; let showName = showSource && source != tone.name; let layout = inline ? AnyLayout(HStackLayout(spacing: 9)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
        return layout { Text(tone.name).font(emphasizedTitle ? .system(size: 15, weight: .semibold) : .body.weight(.medium)).lineLimit(1).layoutPriority(1); if let origin = tone.item.origin { OriginBadge(origin: origin, note: tone.item.originNote(at: tone.index)) }; RankedEffects(effects: library.effects(for: tone.item, index: tone.index)); if showName { Text(source).font(.caption).foregroundStyle(.secondary).lineLimit(1) } }.help("\(tone.name)\nSource: \(defaultSource)\nFile: \(tone.item.filename)").accessibilityElement(children: .combine)
    }
    private func tones(_ item: ImportedLiveset) -> [Tone] { item.toneNames.indices.filter { !library.isHidden(item, index: $0) }.map { Tone(item: item, index: $0, name: library.toneDisplayName(for: item, index: $0)) } }
    private func resolved(_ collection: ToneCollection) -> [Tone] { collection.tones.compactMap { reference in library.source(for: reference).map { Tone(item: $0, index: reference.index, name: library.toneDisplayName(for: $0, index: reference.index)) } } }
    private func matchesNonTagFilters(_ tone: Tone) -> Bool {
        let category = library.category(for: tone.item, index: tone.index)
        let sourceMatches = sourceFilter == nil || tone.item.id == sourceFilter
        let termMatches = term.isEmpty || ([tone.name, tone.item.filename, library.displayName(for: tone.item), category.title, category.rawValue] + library.tags(for: tone.item, index: tone.index)).contains { $0.localizedCaseInsensitiveContains(term) }
        return sourceMatches && termMatches && (categoryFilter == nil || categoryFilter == category)
    }
    private func matchesTone(_ tone: Tone) -> Bool { matchesNonTagFilters(tone) && tagFilterMatches(tone) }
    private func toneCount(_ count: Int) -> String { "\(count) \(count == 1 ? "tone" : "tones")" }
    private func refreshToneAudit() { toneAuditReport = ToneFileAudit.scan(livesets: library.livesets, failedImports: library.failedImports, bytesFor: { library.originalURL(for: $0).flatMap { try? Data(contentsOf: $0) } }, displayName: library.displayName(for:)) }
    private var keyRows: [Tone] { switch route { case .liveset(let id): return library.sortedLivesets().first(where: { $0.id == id }).map { tones($0) } ?? []; case .collection(let id): return library.collections.first(where: { $0.id == id }).map { resolved($0) } ?? []; case nil: return layout == .list ? results : [] } }
    private func handleKey(_ event: NSEvent, scope: ToneKeys.Scope) -> Bool {
        guard !reviewing, event.modifierFlags.intersection([.command, .option, .control]).isEmpty, scope.arrows else { return false }
        let rows = keyRows; let key = event.charactersIgnoringModifiers ?? ""
        if key == ToneKeys.down || key == ToneKeys.up { guard !rows.isEmpty else { return false }; cursor = ToneKeys.moved(current: cursor, over: rows.map(\.id), downward: key == ToneKeys.down); return true }
        guard scope.returnAndSpace, ToneKeys.action(for: key) != nil, let id = ToneKeys.target(current: cursor, over: rows.map(\.id)), let row = rows.first(where: { $0.id == id }) else { return false }
        switch ToneKeys.action(for: key) { case .load: loadTone(row.item, row.index); case .favorite: library.toggleFavorite(row.id); case nil: break }
        return true
    }
    private struct EditLibraryEntry: View {
        @State var draft: Editor; let allTones: [Tone]; let sourceName: (ImportedLiveset) -> String; let save: (Editor) -> Bool; @Environment(\.dismiss) private var dismiss; @State private var filter = ""; @State private var onlySelected = false
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(draft.item != nil ? "Rename liveset" : draft.collectionID == nil ? "New collection" : "Edit collection").font(.title2.bold())
                TextField("Display name", text: $draft.name)
                if let item = draft.item { Text(item.filename).font(.caption).foregroundStyle(.secondary); Text("Clear the display name to use the default.").font(.caption) }
                else {
                    HStack { TextField("Find tones to add", text: $filter); Toggle("Selected only", isOn: $onlySelected) }
                    List(visibleTones) { tone in HStack { Toggle(isOn: Binding(get: { draft.tones.contains(tone.reference) }, set: { checked in if checked { draft.tones.append(tone.reference) } else { draft.tones.removeAll { $0 == tone.reference } } })) { VStack(alignment: .leading) { Text(tone.name); Text(sourceName(tone.item)).font(.caption).foregroundStyle(.secondary) } } } }
                }
                HStack { Button("Cancel") { dismiss() }; Spacer(); if draft.item == nil { Text("\(draft.tones.count) \(draft.tones.count == 1 ? "tone" : "tones") selected").font(.caption).foregroundStyle(.secondary) }; Button("Save") { if save(draft) { dismiss() } }.buttonStyle(.borderedProminent).tint(Color.brandOrange).disabled(draft.item == nil && draft.tones.isEmpty) }
            }.padding(16).frame(width: 440, height: 520)
        }
        private var visibleTones: [Tone] { let term = filter.trimmingCharacters(in: .whitespacesAndNewlines); return allTones.filter { tone in if onlySelected && !draft.tones.contains(tone.reference) { return false }; if term.isEmpty { return true }; return tone.name.localizedCaseInsensitiveContains(term) || sourceName(tone.item).localizedCaseInsensitiveContains(term) }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
    }
}
struct LibraryManagementSheet: View {
    @ObservedObject var library: LibraryStore; @Environment(\.dismiss) private var dismiss
    private var hiddenLivesets: [ImportedLiveset] { library.livesets.filter { library.hiddenLivesetIDs.contains($0.id) }.sorted { library.displayName(for: $0).localizedCaseInsensitiveCompare(library.displayName(for: $1)) == .orderedAscending } }
    private var hiddenTones: [(item: ImportedLiveset, index: Int)] { library.livesets.flatMap { item in item.toneNames.indices.filter { library.hiddenToneIDs.contains(item.toneID(at: $0)) }.map { (item, $0) } } }
    private var failed: [FailedImport] { library.failedImports.filter { !$0.hidden } }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Manage library").font(.title2.bold())
            Text("Hidden items and file errors live here. Restoring keeps the original .tsl intact.").font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !hiddenLivesets.isEmpty { VStack(alignment: .leading, spacing: 6) { Text("Hidden livesets (\(hiddenLivesets.count))").font(.headline); ForEach(hiddenLivesets) { item in HStack { Text(library.displayName(for: item)).lineLimit(1); Spacer(); Button("Restore") { _ = library.setLivesetHidden(item.id, hidden: false) }.buttonStyle(.bordered) } } } }
                    if !hiddenTones.isEmpty { VStack(alignment: .leading, spacing: 6) { Text("Hidden tones (\(hiddenTones.count))").font(.headline); ForEach(Array(hiddenTones.enumerated()), id: \.offset) { _, pair in HStack { VStack(alignment: .leading, spacing: 2) { Text(pair.item.toneNames[pair.index]).lineLimit(1); Text(library.displayName(for: pair.item)).font(.caption).foregroundStyle(.secondary).lineLimit(1) }; Spacer(); Button("Restore") { _ = library.setToneHidden(pair.item.toneID(at: pair.index), hidden: false) }.buttonStyle(.bordered) } } } }
                    if !failed.isEmpty { VStack(alignment: .leading, spacing: 6) { Text("File errors (\(failed.count))").font(.headline); ForEach(failed) { f in VStack(alignment: .leading, spacing: 4) { Text(f.filename).fontWeight(.medium).lineLimit(1); Text(f.message).font(.caption).foregroundStyle(.secondary); HStack { Button("Retry") { library.retryFailedImport(f.id) }.buttonStyle(.bordered); Button("Hide") { _ = library.setFailedImportHidden(f.id, hidden: true) }.buttonStyle(.bordered) } } } } }
                    if hiddenLivesets.isEmpty && hiddenTones.isEmpty && failed.isEmpty { Text("Nothing hidden, no file errors.").foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack { Spacer(); Button("Done") { dismiss() }.buttonStyle(.borderedProminent).tint(Color.brandOrange) }
        }.padding(16).frame(width: 520, height: 560)
    }
}
