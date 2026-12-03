import SwiftUI
import AppKit

struct SoundShelfView: View {
    @ObservedObject var library: LibraryStore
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
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.largeTitle.bold())
                Spacer()
                Text("\(visiblePicks.count) picks").foregroundStyle(.secondary)
            }
            Text("MkII livesets selected from BOSS Tone Exchange by style and creator description. Open a source page to preview or download; a Roland Account sign-in is required to download. These sounds have not been auditioned on your amp.")
                .font(.callout).foregroundStyle(.secondary)
            if visiblePicks.isEmpty {
                ContentUnavailableView(
                    shelf == "favorites" ? "No favorites yet" : "No matching sounds",
                    systemImage: shelf == "favorites" ? "heart" : "magnifyingglass",
                    description: Text(shelf == "favorites" ? "Use the heart on any sound to keep it here." : "Try another search term or shelf.")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(visiblePicks) { pick in
                            soundCard(pick)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }

    private func soundCard(_ pick: SoundPick) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(pick.title).font(.headline)
                    Text("\(pick.style.rawValue) · by \(pick.creator)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button { library.toggleFavorite(pick.id) } label: {
                    Image(systemName: library.favoriteIDs.contains(pick.id) ? "heart.fill" : "heart")
                        .foregroundStyle(library.favoriteIDs.contains(pick.id) ? .red : .secondary)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(library.favoriteIDs.contains(pick.id) ? "Remove from favorites" : "Add to favorites")
            }
            Text(pick.note).font(.callout)
            HStack(spacing: 14) {
                Button("Open source / download") { NSWorkspace.shared.open(pick.sourceURL) }
                Button("Import downloaded .tsl…") { library.showImportPanel() }
                    .buttonStyle(.link)
            }
            .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
    }
}
