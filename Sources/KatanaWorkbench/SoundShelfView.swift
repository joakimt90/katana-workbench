import SwiftUI
import AppKit

struct RankedEffects: View {
    let effects: [String]

    var body: some View {
        if !effects.isEmpty {
            HStack(spacing: 6) {
                ForEach(Array(effects.prefix(2).enumerated()), id: \.offset) { rank, name in
                    let symbol = ToneTag(rawValue: name).map { TagTaxonomy.symbolName(for: $0) } ?? "waveform"
                    Label("\(rank == 0 ? "P" : "S") · \(name)", systemImage: symbol)
                        .font(.caption.weight(.medium)).lineLimit(1)
                        .foregroundStyle(rank == 0 ? Color.brandOrange : Color.secondary)
                        .accessibilityLabel("\(rank == 0 ? "Primary" : "Secondary") effect, \(name)")
                }
            }
        }
    }
}

struct SoundShelfView: View {
    @ObservedObject var library: LibraryStore
    @State private var toneToHide: FavoriteTone?
    let shelf: String
    @Binding var searchText: String
    let showLiveset: (ImportedLiveset) -> Void
    let useInToneStudio: (ImportedLiveset) -> Void
    @ObservedObject var connection: AmpConnection
    let loadTone: (ImportedLiveset, Int) -> Void
    let saveToSlot: (ImportedLiveset, Int) -> Void
    private struct FavoriteTone: Identifiable { let item: ImportedLiveset; let index: Int; var id: String { item.toneID(at: index) } }
    private var favoriteTones: [FavoriteTone] {
        guard shelf == "favorites" else { return [] }
        return library.sortedTones().compactMap { reference -> FavoriteTone? in
            guard let item = library.source(for: reference), library.favoriteIDs.contains(item.toneID(at: reference.index)) else { return nil }
            let matches = searchText.isEmpty || library.displayName(for: item).localizedCaseInsensitiveContains(searchText) || item.filename.localizedCaseInsensitiveContains(searchText) || item.toneNames[reference.index].localizedCaseInsensitiveContains(searchText) || library.toneDisplayName(for: item, index: reference.index).localizedCaseInsensitiveContains(searchText) || library.effects(for: item, index: reference.index).contains { $0.localizedCaseInsensitiveContains(searchText) }
            return matches ? FavoriteTone(item: item, index: reference.index) : nil
        }
    }
    private var visibleImports: [ImportedLiveset] {
        guard shelf == "favorites" else { return [] }
        return library.sortedLivesets().filter { item in
            let inShelf = library.favoriteIDs.contains("liveset:" + item.id)
            let matches = searchText.isEmpty || library.displayName(for: item).localizedCaseInsensitiveContains(searchText) || item.filename.localizedCaseInsensitiveContains(searchText) || item.toneNames.contains { $0.localizedCaseInsensitiveContains(searchText) }
            return inShelf && matches
        }
    }
    private var title: String { "Favorites" }
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.largeTitle.bold())
                Spacer()
                let favoriteCount = favoriteTones.count + visibleImports.count
                Text("\(favoriteCount) \(favoriteCount == 1 ? "favorite" : "favorites")").foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search tones, livesets and effects", text: $searchText).textFieldStyle(.plain).accessibilityLabel("Search tones, livesets and effects")
                if !searchText.isEmpty { Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).accessibilityLabel("Clear search") }
            }
            .padding(9).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
            if shelf == "favorites" && !connection.canLoad {
                HStack(spacing: 6) { Image(systemName: "cable.connector.slash").font(.caption); Text("Amp disconnected — connect it to load any tone.").font(.caption).foregroundStyle(.secondary) }.padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
            if visibleImports.isEmpty && favoriteTones.isEmpty {
                ContentUnavailableView(shelf == "favorites" && searchText.isEmpty ? "No favorites yet" : "No matching sounds", systemImage: shelf == "favorites" ? "heart" : "magnifyingglass", description: Text(shelf == "favorites" && searchText.isEmpty ? "Use the heart beside a tone or liveset to keep it here." : "Try another search term."))
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 8) {
                            Color.clear.frame(height: 1).id("top")
                            if !favoriteTones.isEmpty { Text("Favorite tones").font(.headline).frame(maxWidth: .infinity, alignment: .leading); ForEach(favoriteTones, id: \.id) { tone in favoriteToneRow(tone.item, index: tone.index) } }
                            if !visibleImports.isEmpty { Text("Downloaded livesets").font(.headline).frame(maxWidth: .infinity, alignment: .leading); ForEach(visibleImports) { item in importedCard(item) } }
                        }.padding(.vertical, 2)
                    }
                    .onAppear { proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: shelf) { _, _ in proxy.scrollTo("top", anchor: .top) }
                    .onChange(of: searchText) { _, _ in proxy.scrollTo("top", anchor: .top) }
                }
            }
        }
        .alert("Hide tone from library?", isPresented: Binding(get: { toneToHide != nil }, set: { if !$0 { toneToHide = nil } })) { Button("Hide tone", role: .destructive) { if let toneToHide { _ = library.setToneHidden(toneToHide.id, hidden: true) }; toneToHide = nil }; Button("Cancel", role: .cancel) { toneToHide = nil } } message: { Text("The original .tsl and imported copy stay intact. Restore the tone in Livesets → Manage library.") }
    }
    private func favoriteToneRow(_ item: ImportedLiveset, index: Int) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) { Text(library.toneDisplayName(for: item, index: index)).font(.headline).lineLimit(1); if let origin = item.origin { OriginBadge(origin: origin, note: item.originNote(at: index)) } }
                Text("\(library.displayName(for: item)) · Tone \(index + 1) of \(item.toneNames.count)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                RankedEffects(effects: library.effects(for: item, index: index))
            }
            Spacer()
            if !connection.checking && connection.loadedToneID == item.toneID(at: index) { Label("On amp", systemImage: "speaker.wave.2").font(.caption).foregroundStyle(Color.brandOrange) }
            Button("Load on amp") { loadTone(item, index) }.buttonStyle(.borderedProminent).tint(connection.canLoad ? Color.brandOrange : Color.gray).opacity(connection.canLoad ? 1 : 0.55).disabled(!connection.canLoad).help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Load \(item.toneNames[index]) on the amp").accessibilityLabel("Load \(item.toneNames[index]) on amp")
            Menu {
                Button("Save to amp slot…") { saveToSlot(item, index) }.disabled(connection.slotGate != .ready).help(connection.currentName == nil ? "Connect amp to enable" : connection.slotGate.line)
                Divider()
                Button("Hide tone from library…", role: .destructive) { toneToHide = FavoriteTone(item: item, index: index) }
            } label: { Label("More actions", systemImage: "ellipsis.circle").labelStyle(.iconOnly) }.menuIndicator(.hidden).fixedSize().help("Save to a saved amp channel").accessibilityLabel("More actions for \(item.toneNames[index])")
            ToneFavoriteButton(library: library, item: item, index: index)
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
    private func importedCard(_ item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { HStack(spacing: 6) { Text(library.displayName(for: item)).font(.headline); if let origin = item.origin { OriginBadge(origin: origin) } }; Spacer(); Button { library.toggleFavorite("liveset:" + item.id) } label: { Image(systemName: library.favoriteIDs.contains("liveset:" + item.id) ? "heart.fill" : "heart") }.buttonStyle(.borderless).accessibilityLabel(library.favoriteIDs.contains("liveset:" + item.id) ? "Remove \(library.displayName(for: item)) from favorites" : "Add \(library.displayName(for: item)) to favorites") }
            Text("\(item.toneNames.count) \(item.toneNames.count == 1 ? "tone" : "tones") · Available locally · \(item.device)").font(.caption).foregroundStyle(.secondary)
            Text(item.toneNames.joined(separator: " · ")).font(.callout).lineLimit(2)
            HStack { Button("View tones") { showLiveset(item) }; Button("Prepare for Tone Studio…") { useInToneStudio(item) } }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(13).background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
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
        Button { library.toggleFavorite(id) } label: { Image(systemName: favorite ? "heart.fill" : "heart").foregroundStyle(favorite ? Color.brandOrange : Color.primary.opacity(0.82)).frame(width: 24, height: 24).contentShape(Rectangle()) }.buttonStyle(.borderless).help(action).accessibilityLabel("\(action): \(item.toneNames[index])")
    }
}
