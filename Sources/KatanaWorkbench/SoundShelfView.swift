import SwiftUI
import AppKit

struct SoundShelfView: View {
    @ObservedObject var library: LibraryStore
    @StateObject private var player = SamplePlayer()
    @State private var discoveryStyle: SoundStyle?
    @State private var showInLibrary = false
    @State private var sampleToRemove: String?
    @State private var toneToHide: FavoriteTone?
    let shelf: String
    @Binding var searchText: String
    let showLiveset: (ImportedLiveset) -> Void
    let useInToneStudio: (ImportedLiveset) -> Void

    @ObservedObject var connection: AmpConnection
    let loadTone: (ImportedLiveset, Int) -> Void
    let saveToSlot: (ImportedLiveset, Int) -> Void

    private struct FavoriteTone: Identifiable {
        let item: ImportedLiveset
        let index: Int
        var id: String { item.toneID(at: index) }
    }

    private var favoriteTones: [FavoriteTone] {
        guard shelf == "favorites" else { return [] }
        return library.sortedTones().compactMap { reference -> FavoriteTone? in
            guard let item = library.source(for: reference), library.favoriteIDs.contains(item.toneID(at: reference.index)) else { return nil }
            let matches = searchText.isEmpty || library.displayName(for: item).localizedCaseInsensitiveContains(searchText) || item.filename.localizedCaseInsensitiveContains(searchText) ||
                item.toneNames[reference.index].localizedCaseInsensitiveContains(searchText)
            return matches ? FavoriteTone(item: item, index: reference.index) : nil
        }
    }

    private var visibleImports: [ImportedLiveset] {
        guard shelf == "favorites" else { return [] }
        return library.sortedLivesets().filter { item in
            let inShelf = library.favoriteIDs.contains("liveset:" + item.id)
            let matches = searchText.isEmpty || library.displayName(for: item).localizedCaseInsensitiveContains(searchText) || item.filename.localizedCaseInsensitiveContains(searchText) ||
                item.toneNames.contains { $0.localizedCaseInsensitiveContains(searchText) }
            return inShelf && matches
        }
    }

    private var title: String {
        switch shelf {
        case "discover": "Discover"
        case "favorites": "Favorites"
        default: "Sounds for your Katana"
        }
    }

    private var visiblePicks: [SoundPick] {
        switch shelf {
        case "discover":
            CuratedSounds.picks.filter { pick in
                (showInLibrary || !library.livesets.contains(where: { CuratedSounds.matchingPick(filename: $0.filename)?.id == pick.id })) &&
                (discoveryStyle == nil || pick.style == discoveryStyle) && pick.matches(searchText)
            }
        case "favorites":
            CuratedSounds.picks.filter { library.favoriteIDs.contains($0.id) && $0.matches(searchText) }
        default:
            []
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.largeTitle.bold())
                Spacer()
                if shelf == "favorites" {
                    let favoriteCount = favoriteTones.count + visibleImports.count + visiblePicks.count
                    Text("\(favoriteCount) \(favoriteCount == 1 ? "favorite" : "favorites")")
                        .foregroundStyle(.secondary)
                } else {
                    Text(visiblePicks.count == 1 ? "1 pick" : "\(visiblePicks.count) picks")
                        .foregroundStyle(.secondary)
                }
            }
            if shelf == "discover" {
                Toggle("Show already imported packs", isOn: $showInLibrary)
                    .toggleStyle(.switch)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Picker("Sound style", selection: $discoveryStyle) {
                    Text("All styles").tag(nil as SoundStyle?)
                    ForEach(SoundStyle.allCases) { style in
                        Text(style.rawValue).tag(Optional(style))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 380)
                Menu {
                    ForEach(CatalogSet.official) { collection in
                        Link(collection.title, destination: collection.url)
                    }
                } label: {
                    Label("BOSS Tone Central collections", systemImage: "music.note.list")
                }
                .fixedSize()
                .controlSize(.small)
                .help("Open official collections on BOSS Tone Central. Tone Studio handles their downloads.")
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find sounds or creators", text: $searchText)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Find sounds or creators")
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(9)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            if visiblePicks.isEmpty && visibleImports.isEmpty && favoriteTones.isEmpty {
                ContentUnavailableView(
                    shelf == "favorites" && searchText.isEmpty ? "No favorites yet" : "No matching sounds",
                    systemImage: shelf == "favorites" ? "heart" : "magnifyingglass",
                    description: Text(shelf == "favorites" && searchText.isEmpty ? "Use the heart beside a tone, liveset or catalogue sound to keep it here." : "Try another search term or shelf.")
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            Color.clear.frame(height: 1).id("top")
                            if !favoriteTones.isEmpty {
                                Text("Favorite tones").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                                ForEach(favoriteTones, id: \.id) { tone in
                                    favoriteToneRow(tone.item, index: tone.index)
                                }
                            }
                            if !visibleImports.isEmpty {
                                Text("Downloaded livesets").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                                ForEach(visibleImports) { item in
                                    importedCard(item)
                                }
                            }
                            if !visiblePicks.isEmpty {
                                if shelf == "favorites" {
                                    Text("Favorite catalogue sounds").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            ForEach(visiblePicks) { pick in
                                soundCard(pick)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onAppear { proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: shelf) { _, _ in proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: discoveryStyle) { _, _ in proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: searchText) { _, _ in proxy.scrollTo("top", anchor: .top) }
                }
            }
        }
        .onDisappear { player.stop() }
        .confirmationDialog("Remove attached recording?", isPresented: Binding(
            get: { sampleToRemove != nil },
            set: { if !$0 { sampleToRemove = nil } }
        )) {
            Button("Remove recording", role: .destructive) {
                if let sampleToRemove {
                    player.stop()
                    library.removeSample(for: sampleToRemove)
                }
                sampleToRemove = nil
            }
        } message: {
            Text("The copied recording will be removed from this app. Your original audio file stays where it is.")
        }
        .alert("Hide tone from library?", isPresented: Binding(
            get: { toneToHide != nil }, set: { if !$0 { toneToHide = nil } }
        )) {
            Button("Hide tone", role: .destructive) {
                if let toneToHide { _ = library.setToneHidden(toneToHide.id, hidden: true) }
                toneToHide = nil
            }
            Button("Cancel", role: .cancel) { toneToHide = nil }
        } message: {
            Text("The original .tsl and imported copy stay intact. Restore the tone in Livesets → Manage library.")
        }
    }

    private func favoriteToneRow(_ item: ImportedLiveset, index: Int) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(item.toneNames[index]).font(.headline)
                    if let origin = item.origin { OriginBadge(origin: origin, note: item.originNote(at: index)) }
                }
                Text(item.filename).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !connection.checking && connection.loadedToneID == item.toneID(at: index) {
                Label("On amp", systemImage: "speaker.wave.2").font(.caption)
            }
            Button("Load on amp") { loadTone(item, index) }
                .buttonStyle(.borderedProminent)
                .disabled(!connection.canLoad)
                .help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Load \(item.toneNames[index]) on the amp")
                .accessibilityLabel("Load \(item.toneNames[index]) on amp")
            Menu {
                Button("Save to amp slot…") { saveToSlot(item, index) }
                    .disabled(connection.slotGate != .ready)
                    .help(connection.currentName == nil ? "Connect amp to enable" : connection.slotGate.line)
                Divider()
                Button("Hide tone from library…", role: .destructive) {
                    toneToHide = FavoriteTone(item: item, index: index)
                }
            } label: {
                Label("More actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Save to a saved amp channel")
            .accessibilityLabel("More actions for \(item.toneNames[index])")
            ToneFavoriteButton(library: library, item: item, index: index)
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func importedCard(_ item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Text(library.displayName(for: item)).font(.headline)
                    if let origin = item.origin { OriginBadge(origin: origin) }
                }
                Spacer()
                Button { library.toggleFavorite("liveset:" + item.id) } label: {
                    Image(systemName:library.favoriteIDs.contains("liveset:" + item.id) ? "heart.fill" : "heart")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(library.favoriteIDs.contains("liveset:" + item.id) ? "Remove \(library.displayName(for: item)) from favorites" : "Add \(library.displayName(for: item)) to favorites")
            }
            Text("\(item.toneNames.count) \(item.toneNames.count == 1 ? "tone" : "tones") · Available locally · \(item.device)")
                .font(.caption).foregroundStyle(.secondary)
            Text(item.toneNames.joined(separator: " · ")).font(.callout).lineLimit(2)
            HStack {
                Button("View tones") { showLiveset(item) }
                Button("Prepare for Tone Studio…") { useInToneStudio(item) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
    }

    private func soundCard(_ pick: SoundPick) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pick.title).font(.headline).lineLimit(2)
                    Text("by \(pick.creator)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(pick.style.rawValue.uppercased())
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(pick.style.category.tint.opacity(0.18), in: Capsule())
                Button { library.toggleFavorite(pick.id) } label: {
                    Image(systemName: library.favoriteIDs.contains(pick.id) ? "heart.fill" : "heart")
                        .foregroundStyle(library.favoriteIDs.contains(pick.id) ? Color.brandOrange : Color.secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(library.favoriteIDs.contains(pick.id) ? "Remove \(pick.title) from favorites" : "Add \(pick.title) to favorites")
            }
            Text(pick.note).font(.callout).lineLimit(2)
            if let owned = library.livesets.first(where: { CuratedSounds.matchingPick(filename: $0.filename)?.id == pick.id }) {
                Button("In library · View tones") { showLiveset(owned) }
                    .controlSize(.small)
            } else if let pending = pendingDownload(for: pick) {
                Text("Downloaded to Tone_files · ready to import")
                    .font(.caption).foregroundStyle(.secondary)
                Button {
                    library.importFiles([pending])
                } label: {
                    Label("Import pack", systemImage: "checkmark.circle.fill")
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(Color.gray)
            }
            HStack(spacing: 12) {
                if let url = library.sampleURL(for: pick.id) {
                    Button {
                        player.toggle(id: pick.id, url: url)
                    } label: {
                        Label(player.playingID == pick.id ? "Stop sample" : "Play sample", systemImage: player.playingID == pick.id ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .help("Your attached recording; it may not match this preset")
                }
                if let demoURL = pick.demoURL {
                    Button("Watch creator demo") { NSWorkspace.shared.open(demoURL) }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.gray)
                }
                if pick.demoURL == nil && pendingDownload(for: pick) == nil {
                    Button("Source & download") { NSWorkspace.shared.open(pick.sourceURL) }
                        .buttonStyle(.borderedProminent)
                } else if pendingDownload(for: pick) == nil {
                    Button("Source & download") { NSWorkspace.shared.open(pick.sourceURL) }
                        .buttonStyle(.borderedProminent)
                }
                Menu {
                    if library.sampleURL(for: pick.id) != nil {
                        Button("Replace audio…") {
                            player.stop()
                            library.showSamplePanel(for: pick.id)
                        }
                        Button("Remove audio…", role: .destructive) { sampleToRemove = pick.id }
                    } else {
                        Button("Attach audio…") { library.showSamplePanel(for: pick.id) }
                    }
                } label: {
                    Label("More", systemImage: "ellipsis.circle")
                }
            }
            .controlSize(.small)
            if library.sampleURL(for: pick.id) != nil {
                Text("Attached recording · illustrative, not verified preset audio")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.secondary.opacity(0.12)))
    }

    private func pendingDownload(for pick: SoundPick) -> URL? {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/10_SYSTEMS/101_GUITAR/Tone_files", isDirectory: true)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.pathExtension.lowercased() == "tsl" && CuratedSounds.matchingPick(filename: $0.lastPathComponent)?.id == pick.id }
    }
}


struct ToneFavoriteButton: View {
    @ObservedObject var library: LibraryStore
    let item: ImportedLiveset
    let index: Int

    var body: some View {
        let id = item.toneID(at: index)
        let favorite = library.favoriteIDs.contains(id)
        let action = favorite ? "Remove from favorites" : "Add to favorites"
        Button { library.toggleFavorite(id) } label: {
            Image(systemName: favorite ? "heart.fill" : "heart")
                .foregroundStyle(favorite ? Color.brandOrange : Color.primary.opacity(0.82))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(action)
        .accessibilityLabel("\(action): \(item.toneNames[index])")
    }
}

extension SoundStyle {
    var category: ToneCategory {
        switch self {
        case .metal: .distortion
        case .fuzz: .fuzz
        case .distortion: .distortion
        }
    }
}
