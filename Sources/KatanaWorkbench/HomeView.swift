import SwiftUI

struct HomeView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    let recentIDs: [String]
    @AppStorage("homeGettingStarted") private var showGuide = false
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
    private var recentLivesets: [ImportedLiveset] {
        Array(library.sortedLivesets().sorted { $0.importedAt > $1.importedAt }.prefix(5))
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.04))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08)))
    }

    var body: some View {
        let tones = library.sortedTones()
        let favorites = tones.filter { library.favoriteIDs.contains("tone:\($0.livesetID):\($0.index)") }
        let byID = Dictionary(tones.map { ("tone:\($0.livesetID):\($0.index)", $0) }, uniquingKeysWith: { first, _ in first })
        let played = recentIDs.compactMap { byID[$0] }.prefix(5)
        let records = byID.keys.compactMap { library.workbenchRecords[$0] }
        GeometryReader { bounds in
            let layout = bounds.size.width >= 800
                ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header(total: tones.count)
                    layout {
                        ampStatusCard
                        workbenchSection(total: tones.count,
                                         verified: records.filter { $0.status == .verified }.count,
                                         needsWork: records.filter { $0.status == .needsWork }.count)
                    }
                    layout {
                        favoritesSection(favorites)
                        if played.isEmpty { recentSection } else { playedSection(played) }
                    }
                    layout {
                        if played.isEmpty { playedSection(played) } else { recentSection }
                        collectionsSection
                    }
                    overviewSection
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func header(total: Int) -> some View {
        HStack(spacing: 12) {
            Image("AppIconMark").resizable().scaledToFit().frame(width: 48, height: 48).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Home").font(.largeTitle.bold())
                Text("\(livesetCount) livesets · \(toneLabel(total)) · \(library.collections.count) collections")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(action: goToLivesets) { Label("Browse Tones", systemImage: "books.vertical") }
            Button { library.importToneFolder() } label: { Label("Import", systemImage: "square.and.arrow.down") }
        }
        .controlSize(.large)
    }

    private var ampStatusCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if connection.currentName == nil {
                    Image("DisconnectedHero").resizable().scaledToFit().frame(width: 76, height: 48).accessibilityHidden(true)
                } else {
                    Image(systemName: "speaker.wave.2.fill").font(.title).foregroundStyle(.green)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(connection.currentName ?? "Amp disconnected").font(.title3.bold()).lineLimit(1)
                    Text(connection.currentName == nil ? "Connect via USB and turn on the amp to load tones." : "Verified on amp")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.frame(minHeight: 48)
            HStack {
                if connection.currentName == nil {
                    Button(connection.checking ? "Checking…" : "Retry connection") { connection.check() }
                        .disabled(connection.checking)
                } else {
                    Button("Slots & FS-6", action: goToSlots)
                }
                Button("Connection details", action: goToConnection).buttonStyle(.link)
            }.controlSize(.large)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(cardBackground)
    }

    private func workbenchSection(total: Int, verified: Int, needsWork: Int) -> some View {
        let complete = total > 0 && verified == total
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Workbench", systemImage: "checkmark.circle").font(.title3.bold())
                    Text(complete ? "All tones verified" : "\(verified) of \(total) verified · Needs work (\(needsWork))")
                        .foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if complete {
                    Image("WorkbenchDone").resizable().scaledToFit().frame(height: 48).accessibilityHidden(true)
                }
            }.frame(minHeight: 48)
            HStack(spacing: 16) {
                ProgressView(value: Double(verified), total: Double(max(total, 1)))
                    .accessibilityLabel("Tones verified")
                Button(action: goToWorkbench) {
                    Label(complete || total == 0 ? "Open Workbench" : "Resume Workbench", systemImage: "arrow.right.circle.fill")
                        .fontWeight(.semibold)
                }.buttonStyle(.borderedProminent).controlSize(.large).fixedSize()
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(cardBackground)
    }

    private var overviewSection: some View {
        DisclosureGroup("Getting started", isExpanded: $showGuide) {
            VStack(spacing: 2) {
                overviewRow(icon: "books.vertical", title: "Library — browse & load", subtitle: "Open a liveset, audition tones, Load sends one to temporary memory. Heart it to keep it in Favorites.", buttonTitle: "Browse →", action: goToLivesets)
                overviewRow(icon: "cable.connector", title: "Amp — verify & control", subtitle: "Connection shows the verified tone on the amp. Amp controls edit the temporary tone. Keep volume & Quiet load live in the toolbar.", buttonTitle: "Connection →", action: goToConnection)
                overviewRow(icon: "switch.2", title: "Slots & FS-6 — save the keepers", subtitle: "Save a tone to Channel 1-A / 1-B / 2-A / 2-B so it survives power-off. FS-6 switches channels.", buttonTitle: "Slots →", action: goToSlots)
            }
        }
        .padding(14).background(cardBackground)
    }
    private func overviewRow(icon: String, title: String, subtitle: String, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon).foregroundStyle(Color.brandOrange).font(.callout).frame(width: 28, height: 28).background(Color.brandOrange.opacity(0.14), in: RoundedRectangle(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.callout.weight(.semibold)).lineLimit(1); Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 8)
            Button(buttonTitle, action: action).buttonStyle(.plain).foregroundStyle(Color.brandOrange).font(.callout)
        }.padding(.horizontal, 4).padding(.vertical, 4)
    }
    private func favoritesSection(_ favorites: [ToneReference]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Favorites (\(favorites.count))", icon: "heart.fill", color: .pink) {
                Button("All favorites →", action: goToFavorites)
            }
            if favorites.isEmpty {
                HStack {
                    Image("EmptyState").resizable().scaledToFit().frame(width: 88, height: 60).accessibilityHidden(true)
                    Text("Click the heart beside a tone to keep it here.").foregroundStyle(.secondary)
                }
            }
            toneRows(favorites.prefix(5))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func playedSection(_ played: ArraySlice<ToneReference>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Recently played", icon: "clock.fill", color: .teal) { EmptyView() }
            if played.isEmpty {
                Label("Load a tone on your amp to start your history.", systemImage: "waveform")
                    .foregroundStyle(.secondary).padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading).background(cardBackground)
            }
            toneRows(played)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func toneRows(_ tones: ArraySlice<ToneReference>) -> some View {
        ForEach(tones, id: \.self) { ref in
            if let item = library.source(for: ref) {
                let name = library.toneDisplayName(for: item, index: ref.index)
                let source = library.displayName(for: item)
                HStack {
                    Button { goToLiveset(item.id) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(name).font(.headline).lineLimit(1)
                            Text(source == name ? "Tone \(ref.index + 1) of \(item.toneNames.count)" : source)
                                .font(.callout).foregroundStyle(.secondary).lineLimit(1)
                            RankedEffects(effects: library.effects(for: item, index: ref.index))
                        }.frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Open liveset · \(source)")
                    Button("Load") { loadTone(item, ref.index) }.disabled(!connection.canLoad)
                        .accessibilityLabel("Load \(name) on amp")
                        .help(connection.canLoad ? "Load \(name) on amp" : "Wait for the amp connection to load tones")
                }.padding(.horizontal, 12).padding(.vertical, 8).background(cardBackground)
            }
        }
    }

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Recently imported", icon: "square.and.arrow.down.fill", color: .blue) {
                Button("Browse library →", action: goToLivesets)
            }
            if recentLivesets.isEmpty { Text("Use Import to add .tsl files.").foregroundStyle(.secondary) }
            ForEach(recentLivesets) { item in
                libraryRow(library.displayName(for: item), icon: "waveform", color: .blue,
                           count: item.toneNames.indices.filter { !library.isHidden(item, index: $0) }.count) {
                    goToLiveset(item.id)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var collectionsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Collections", icon: "square.stack.fill", color: .purple) {
                Button("Browse library →", action: goToLivesets)
            }
            if library.collections.isEmpty { Text("Choose New collection in Tones to get started.").foregroundStyle(.secondary) }
            ForEach(library.collections.prefix(3)) { collection in
                libraryRow(collection.name, icon: "folder.fill", color: .purple,
                           count: collection.tones.filter { library.source(for: $0) != nil }.count) {
                    goToCollection(collection.id)
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func libraryRow(_ title: String, icon: String, color: Color, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(color).frame(width: 30, height: 30)
                    .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                Text(toneLabel(count)).foregroundStyle(.secondary).fixedSize()
                Image(systemName: "chevron.right").foregroundStyle(.secondary).font(.caption)
            }.padding(.horizontal, 12).frame(height: 54).contentShape(Rectangle())
        }.buttonStyle(.plain).background(cardBackground).help(title)
    }

    private func sectionHeader<Action: View>(_ title: String, icon: String, color: Color,
                                             @ViewBuilder action: () -> Action) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(color).accessibilityHidden(true)
            Text(title).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Spacer()
            action().buttonStyle(.link)
        }.frame(minHeight: 24)
    }
}
