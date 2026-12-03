import SwiftUI
import AppKit

struct SoundShelfView: View {
    @ObservedObject var library: LibraryStore
    @StateObject private var player = SamplePlayer()
    @State private var sampleToRemove: String?
    let shelf: String
    @Binding var searchText: String
    let showLiveset: (ImportedLiveset) -> Void
    let useInToneStudio: (ImportedLiveset) -> Void

    private var visibleImports: [ImportedLiveset] {
        guard shelf == "all" || shelf == "favorites" else { return [] }
        return library.livesets.filter { item in
            let inShelf = shelf == "all" || library.favoriteIDs.contains("liveset:" + item.id)
            let matches = searchText.isEmpty || item.filename.localizedCaseInsensitiveContains(searchText) ||
                item.toneNames.contains { $0.localizedCaseInsensitiveContains(searchText) }
            return inShelf && matches
        }
    }

    private var title: String {
        switch shelf {
        case "metal": "Metal"
        case "fuzz": "Fuzz"
        case "distortion": "Distortion"
        case "favorites": "Favorites"
        default: "Sounds for your Katana"
        }
    }

    private var visiblePicks: [SoundPick] {
        CuratedSounds.picks.filter { pick in
            let inShelf = shelf == "all" ||
                (shelf == "favorites" && library.favoriteIDs.contains(pick.id)) ||
                pick.style.id == shelf
            return inShelf && pick.matches(searchText)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.largeTitle.bold())
                Spacer()
                if shelf == "all" || shelf == "favorites" {
                    Text("\(visibleImports.count) downloaded · \(visiblePicks.count) catalogue")
                        .foregroundStyle(.secondary)
                } else {
                    Text(visiblePicks.count == 1 ? "1 pick" : "\(visiblePicks.count) picks")
                        .foregroundStyle(.secondary)
                }
            }
            if shelf == "all" {
                HStack {
                    Button("Import compatible downloads") { library.importDownloads() }
                        .buttonStyle(.borderedProminent)
                    Button("Choose .tsl files…") { library.showImportPanel() }
                }
                Text("Copies compatible MkII files from Downloads into your library. Originals stay in Downloads.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Curated MkII livesets. Watch creator demos where available, or attach your own recording. These listings have not been auditioned on your amp.")
                .font(.callout).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Find sounds or creators", text: $searchText)
                    .textFieldStyle(.plain)
                if !searchText.isEmpty {
                    Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(9)
            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
            if visiblePicks.isEmpty && visibleImports.isEmpty {
                ContentUnavailableView(
                    shelf == "favorites" ? "No favorites yet" : "No matching sounds",
                    systemImage: shelf == "favorites" ? "heart" : "magnifyingglass",
                    description: Text(shelf == "favorites" ? "Use the heart on a downloaded liveset or catalogue sound to keep it here." : "Try another search term or shelf.")
                )
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            Color.clear.frame(height: 1).id("top")
                            if !visibleImports.isEmpty {
                                Text("Downloaded livesets").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                                ForEach(visibleImports) { item in
                                    importedCard(item)
                                }
                            }
                            if !visiblePicks.isEmpty {
                                Text("Discover more · catalogue").font(.headline).frame(maxWidth: .infinity, alignment: .leading)
                            }
                            ForEach(visiblePicks) { pick in
                                soundCard(pick)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onAppear { proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: shelf) { _, _ in proxy.scrollTo("top", anchor: .top) }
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
    }

    private func importedCard(_ item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(item.filename).font(.headline)
                Spacer()
                Button { library.toggleFavorite("liveset:" + item.id) } label: {
                    Image(systemName:library.favoriteIDs.contains("liveset:" + item.id) ? "heart.fill" : "heart")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(library.favoriteIDs.contains("liveset:" + item.id) ? "Remove liveset from favorites" : "Add liveset to favorites")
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
                    .foregroundStyle(.secondary)
                Button { library.toggleFavorite(pick.id) } label: {
                    Image(systemName: library.favoriteIDs.contains(pick.id) ? "heart.fill" : "heart")
                        .foregroundStyle(library.favoriteIDs.contains(pick.id) ? .red : .secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(library.favoriteIDs.contains(pick.id) ? "Remove from favorites" : "Add to favorites")
            }
            Text(pick.note).font(.callout).lineLimit(2)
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
                }
                if pick.demoURL == nil {
                    Button("Source & download") { NSWorkspace.shared.open(pick.sourceURL) }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Source & download") { NSWorkspace.shared.open(pick.sourceURL) }
                }
                if library.sampleURL(for: pick.id) != nil {
                    Menu {
                        Button("Replace audio…") {
                            player.stop()
                            library.showSamplePanel(for: pick.id)
                        }
                        Button("Remove audio…", role: .destructive) { sampleToRemove = pick.id }
                    } label: {
                        Label("Recording", systemImage: "ellipsis.circle")
                    }
                } else {
                    Button("Attach audio…") { library.showSamplePanel(for: pick.id) }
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
}
