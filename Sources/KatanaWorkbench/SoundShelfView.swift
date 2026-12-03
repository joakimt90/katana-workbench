import SwiftUI
import AppKit

struct SoundShelfView: View {
    @ObservedObject var library: LibraryStore
    @StateObject private var player = SamplePlayer()
    let shelf: String
    let searchText: String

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
                Text("\(visiblePicks.count) picks").foregroundStyle(.secondary)
            }
            Text("Curated MkII livesets. Watch creator demos where available, or attach your own recording. These listings have not been auditioned on your amp.")
                .font(.callout).foregroundStyle(.secondary)
            if visiblePicks.isEmpty {
                ContentUnavailableView(
                    shelf == "favorites" ? "No favorites yet" : "No matching sounds",
                    systemImage: shelf == "favorites" ? "heart" : "magnifyingglass",
                    description: Text(shelf == "favorites" ? "Use the heart on any sound to keep it here." : "Try another search term or shelf.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(visiblePicks) { pick in
                            soundCard(pick)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .onDisappear { player.stop() }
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
                Button(library.sampleURL(for: pick.id) == nil ? "Attach audio…" : "Replace audio…") {
                    player.stop()
                    library.showSamplePanel(for: pick.id)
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
