import SwiftUI

struct HomeView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    var goToLivesets: () -> Void
    var goToFavorites: () -> Void
    var goToConnection: () -> Void
    var goToSlots: () -> Void
    var goToWorkbench: () -> Void
    var goToLiveset: (String) -> Void
    var goToCollection: (UUID) -> Void
    var loadTone: (ImportedLiveset, Int) -> Void
    private var livesetCount: Int { library.sortedLivesets().count }
    private func toneLabel(_ count: Int) -> String { "\(count) \(count == 1 ? "tone" : "tones")" }
    private var toneCount: Int { library.sortedTones().count }
    private var favoriteToneCount: Int { library.sortedTones().filter { library.favoriteIDs.contains("tone:\($0.livesetID):\($0.index)") }.count }
    private var workbenchVerified: Int { library.sortedTones().filter { ref in guard let item = library.source(for: ref) else { return false }; return library.workbenchRecords[item.toneID(at: ref.index)]?.status == .verified }.count }
    private var workbenchNeedsWork: Int { library.sortedTones().filter { ref in guard let item = library.source(for: ref) else { return false }; return library.workbenchRecords[item.toneID(at: ref.index)]?.status == .needsWork }.count }
    private var favoriteTones: [(item: ImportedLiveset, index: Int)] {
        library.sortedTones().compactMap { ref in guard library.favoriteIDs.contains("tone:\(ref.livesetID):\(ref.index)"), let item = library.source(for: ref) else { return nil }; return (item, ref.index) }.prefix(5).map { $0 }
    }
    private var recentLivesets: [ImportedLiveset] { library.sortedLivesets().sorted { $0.importedAt > $1.importedAt }.prefix(5).map { $0 } }
    private var topCollections: [ToneCollection] { Array(library.collections.prefix(3)) }
    private var cardBackground: some View { RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                Group { ampStatusCard }
                Group { overviewSection }
                Group { workbenchSection }
                Group { quickActions }
                Group { favoritesSection }
                Group { collectionsSection }
                Group { recentSection }
            }
            .padding(.vertical, 4)
        }
    }
    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            Image("AppIconMark")
                .resizable()
                .scaledToFit()
                .frame(width: 44, height: 44)
                .accessibilityLabel("KatanaWorkbench logo")
            VStack(alignment: .leading, spacing: 4) {
                Text("Home").font(.largeTitle.bold())
                Text("\(livesetCount) livesets · \(toneLabel(toneCount)) · \(library.collections.count) collections").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
    private var ampStatusCard: some View {
        HStack(spacing: 12) {
            if connection.currentName == nil {
                Image("DisconnectedHero").resizable().scaledToFit().frame(width: 150, height: 100).accessibilityHidden(true)
            }
            Image(systemName: connection.currentName == nil ? "speaker.slash.fill" : "speaker.wave.2.fill")
                .font(.title3).foregroundStyle(connection.currentName == nil ? Color.secondary : Color.brandOrange)
                .frame(width: 36, height: 36).background((connection.currentName == nil ? Color.secondary : Color.brandOrange).opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(connection.currentName ?? "Amp disconnected").font(.callout.weight(.semibold)).lineLimit(1)
                Text(connection.currentName == nil ? "Plug in USB and switch the amp on to load tones." : "\(connection.currentName ?? "") · verified on amp").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            if connection.currentName == nil {
                Button("Retry connection") { connection.check() }.buttonStyle(.borderedProminent).tint(Color.brandOrange).disabled(connection.checking)
            } else { Button("Slots →") { goToSlots() }.buttonStyle(.bordered) }
            Button("Connection →") { goToConnection() }.buttonStyle(.bordered)
        }
        .padding(12).background(cardBackground)
    }
    private var overviewSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("App overview").font(.headline)
            HStack(spacing: 8) {
                overviewStat(value: "\(livesetCount)", label: "Livesets")
                overviewStat(value: "\(toneCount)", label: "Tones")
                overviewStat(value: "\(library.collections.count)", label: "Collections")
                overviewStat(value: "\(favoriteToneCount)", label: "Favorites")
            }
            VStack(spacing: 2) {
                overviewRow(icon: "books.vertical", title: "Library — browse & load", subtitle: "Open a liveset, audition tones, Load sends one to temporary memory. Heart it to keep it in Favorites.", buttonTitle: "Browse →", action: goToLivesets)
                overviewRow(icon: "cable.connector", title: "Amp — verify & control", subtitle: "Connection shows the verified tone on the amp. Amp controls edit the temporary tone. Keep volume & Quiet load live in the toolbar.", buttonTitle: "Connection →", action: goToConnection)
                overviewRow(icon: "switch.2", title: "Slots & FS-6 — save the keepers", subtitle: "Save a tone to Channel 1-A / 1-B / 2-A / 2-B so it survives power-off. FS-6 switches channels.", buttonTitle: "Slots →", action: goToSlots)
            }
        }
        .padding(14).background(cardBackground)
    }
    private var workbenchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                if toneCount > 0 && workbenchVerified == toneCount {
                    Image("WorkbenchDone").resizable().scaledToFit().frame(width: 112, height: 75).accessibilityHidden(true)
                }
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brandOrange).font(.title3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Workbench — \(workbenchVerified) / \(toneCount) verified").font(.callout.weight(.semibold)).lineLimit(1)
                    Text(workbenchVerified >= toneCount && toneCount > 0 ? "All tones verified. Nice work." : "\(toneCount - workbenchVerified) left · \(workbenchNeedsWork) needs work · Load, check name and effects, Confirm & Next.").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 8)
                Button("Continue →") { goToWorkbench() }.buttonStyle(.borderedProminent).tint(Color.brandOrange)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.10)).frame(height: 6)
                    RoundedRectangle(cornerRadius: 4).fill(Color.brandOrange).frame(width: toneCount == 0 ? 0 : geo.size.width * CGFloat(workbenchVerified) / CGFloat(toneCount), height: 6)
                }
            }.frame(height: 6)
        }
        .padding(12).background(cardBackground)
    }
    private func overviewStat(value: String, label: String) -> some View {
        VStack(spacing: 2) { Text(value).font(.title2.bold()).lineLimit(1); Text(label).font(.caption).foregroundStyle(.secondary).lineLimit(1) }.frame(maxWidth: .infinity).padding(.vertical, 8).background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
    }
    private func overviewRow(icon: String, title: String, subtitle: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Color.brandOrange).font(.callout).frame(width: 28, height: 28).background(Color.brandOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.callout.weight(.semibold)).lineLimit(1); Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 8)
            Button(buttonTitle, action: action).buttonStyle(.plain).foregroundStyle(Color.brandOrange).font(.callout)
        }.padding(.horizontal, 4).padding(.vertical, 4)
    }
    private var quickActions: some View {
        HStack(spacing: 8) {
            Button { goToLivesets() } label: { Label("Browse Tones", systemImage: "books.vertical") }.buttonStyle(.borderedProminent).tint(Color.brandOrange)
            Button { goToFavorites() } label: { Label("Favorites (\(favoriteToneCount))", systemImage: "heart") }.buttonStyle(.bordered)
            Button { library.importToneFolder() } label: { Label("Import", systemImage: "square.and.arrow.down") }.buttonStyle(.bordered)
        }
    }
    private var favoritesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title: "Favorites", actionTitle: "All favorites →", action: goToFavorites)
            if !connection.canLoad {
                HStack(spacing: 6) { Image(systemName: "cable.connector.slash").font(.caption); Text("Amp disconnected — connect it to load any tone.").font(.caption).foregroundStyle(.secondary) }.padding(.horizontal, 10).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
            if favoriteTones.isEmpty {
                HStack(spacing: 12) {
                    Image("EmptyState").resizable().scaledToFit().frame(width: 128, height: 85).accessibilityHidden(true)
                    Text("No favorite tones yet. Heart a tone in any liveset and it will show up here.").font(.callout).foregroundStyle(.secondary)
                }.padding(12).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ForEach(Array(favoriteTones.enumerated()), id: \.offset) { _, fav in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(library.toneDisplayName(for: fav.item, index: fav.index)).font(.body.weight(.medium)).lineLimit(1)
                            Text("\(library.displayName(for: fav.item)) · Tone \(fav.index + 1) of \(fav.item.toneNames.count)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            let tags = library.tags(for: fav.item, index: fav.index)
                            if !tags.isEmpty { HStack(spacing: 4) { ForEach(Array(tags.prefix(3)), id: \.self) { t in Text(t).font(.caption2).foregroundStyle(.secondary).padding(.horizontal, 5).padding(.vertical, 1).background(Color.primary.opacity(0.06), in: Capsule()) } } }
                        }
                        Spacer(minLength: 8)
                        Button { loadTone(fav.item, fav.index) } label: { Label("Load", systemImage: "speaker.wave.2.fill") }.buttonStyle(.borderedProminent).tint(connection.canLoad ? Color.brandOrange : Color.gray).opacity(connection.canLoad ? 1 : 0.55).disabled(!connection.canLoad).help(connection.currentName == nil ? "Connect amp to enable" : "Load \(library.toneDisplayName(for: fav.item, index: fav.index)) on the amp")
                    }.padding(.horizontal, 10).padding(.vertical, 8).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                }
            }
        }
    }
    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title: "Collections", actionTitle: "All tones →", action: goToLivesets)
            if topCollections.isEmpty { Text("No collections yet. Create one from Tones → New collection…").font(.callout).foregroundStyle(.secondary) } else {
                ForEach(topCollections) { collection in
                    Button { goToCollection(collection.id) } label: { HStack { Image(systemName: "square.stack").foregroundStyle(.secondary).frame(width: 28, height: 28).background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 7)); Text(collection.name).fontWeight(.medium); Spacer(); Text(toneLabel(collection.tones.filter { library.source(for: $0) != nil }.count)).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                }
            }
        }
    }
    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader(title: "Recently added", actionTitle: "All tones →", action: goToLivesets)
            if recentLivesets.isEmpty { Text("Use Import to add .tsl files.").font(.callout).foregroundStyle(.secondary) } else {
                ForEach(recentLivesets) { item in
                    Button { goToLiveset(item.id) } label: { HStack { Image(systemName: "waveform").foregroundStyle(Color.brandOrange).frame(width: 28, height: 28).background(Color.brandOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7)); Text(library.displayName(for: item)).fontWeight(.medium).lineLimit(1); Spacer(); Text(toneLabel(item.toneNames.indices.filter { !library.isHidden(item, index: $0) }.count)).foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.06), lineWidth: 1))
                }
            }
        }
    }
    private func sectionHeader(title: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        HStack { Text(title).font(.headline); Spacer(); Button(actionTitle, action: action).buttonStyle(.plain).foregroundStyle(Color.brandOrange).font(.callout) }
    }
}
