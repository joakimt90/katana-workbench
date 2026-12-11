import SwiftUI

/// What the save sheet should put into a saved channel: a library tone, or a backup going back.
struct SlotSaveRequest: Identifiable {
    let id = UUID()
    var slot: AmpSlot?
    var tone: ToneReference?
    var backup: URL?

    init(slot: AmpSlot? = nil, tone: ToneReference? = nil, backup: URL? = nil) {
        self.slot = slot
        self.tone = tone
        self.backup = backup
    }
}

struct AmpSlotsView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    let save: (SlotSaveRequest) -> Void
    @State private var backups: [AmpSlot: (url: URL, record: KatanaSlotBackup)] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Slots & FS-6").font(.largeTitle.bold())
                    Spacer()
                    Button(connection.checking ? "Working…" : "Read slots") { connection.readSlots() }
                        .disabled(connection.checking || connection.currentName == nil)
                        .help(connection.currentName == nil ? "Connect amp to enable" : "Read the four saved names from the amp. Changes nothing.")
                }
                Text("The Katana-50 MkII keeps four saved channels. “Load on amp” only uses temporary memory. Saving here overwrites a channel for good: every save asks first and keeps a backup of what was there.")
                    .foregroundStyle(.secondary)
                HStack(spacing: 16) {
                    Image("SlotsDiagram").resizable().scaledToFit().frame(width: 240, height: 160).padding(8).background(Color.white, in: RoundedRectangle(cornerRadius: 8)).accessibilityHidden(true)
                    Text("Channel diagram · use the slot cards below to read names and save tones.").font(.caption).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(AmpSlot.displayOrder) { slot in slotCard(slot) }
                }
                fs6
            }
        }
        .onAppear(perform: refreshBackups)
        .onChange(of: connection.slotSave) { _, _ in refreshBackups() }
    }

    private func refreshBackups() {
        let folder = connection.slotBackupFolder
        var found: [AmpSlot: (url: URL, record: KatanaSlotBackup)] = [:]
        for slot in AmpSlot.allCases { found[slot] = SlotStore.latestBackup(for: slot, in: folder) }
        backups = found
    }

    private func slotCard(_ slot: AmpSlot) -> some View {
        let name = connection.slotNames[slot]
        let gate = connection.slotGate
        let backup = backups[slot]
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(slot.title).font(.headline)
                Spacer()
                Text(slot.panel).font(.caption).foregroundStyle(.secondary)
            }
            Text(name ?? "Not read yet")
                .font(.title3.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundStyle(name == nil ? .secondary : .primary)
                .help(name ?? "Use Read slots to see what this channel holds.")
                .accessibilityLabel("\(slot.title): \(name ?? "not read yet")")
            Text(name == nil ? (connection.currentName == nil ? "Connect the amp to read this slot." : "Use Read slots.") : name == SlotStore.factoryName ? "Keeps the factory name." : "Read from the amp.")
                .font(.caption).foregroundStyle(.secondary)
            Button("Save a tone here…") { save(SlotSaveRequest(slot: slot)) }
                .disabled(gate != .ready)
                .help(connection.currentName == nil ? "Connect amp to enable" : gate.line.isEmpty ? "Choose a tone for \(slot.title)" : gate.line)
                .accessibilityLabel("Save a tone to \(slot.title)")
            if let backup {
                Divider()
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Local backup · \(backup.record.name)").font(.caption).lineLimit(1)
                        Text(backup.record.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2).foregroundStyle(.secondary)
                        if name == nil {
                            Text("This may differ from the amp's current tone.")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                    Button("Restore backup") { save(SlotSaveRequest(slot: slot, backup: backup.url)) }
                        .controlSize(.small)
                        .disabled(gate != .ready)
                        .help("Write this backup over \(slot.title), after a confirmation")
                        .accessibilityLabel("Restore backup \(backup.record.name) to \(slot.title)")
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }

    private var fs6: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Choose one bank and one channel").font(.headline)
            HStack(spacing: 8) {
                footswitchDiagram(letter: "A", action: "Toggle bank A / B")
                footswitchDiagram(letter: "B", action: "Toggle CH1 / CH2")
            }
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 6) {
                slotMapping("BANK A + CH1", "Channel 1-A")
                slotMapping("BANK B + CH1", "Channel 1-B")
                slotMapping("BANK A + CH2", "Channel 2-A")
                slotMapping("BANK B + CH2", "Channel 2-B")
            }
            Text("Connect FS-6 A+B to the amp with a stereo TRS cable for both switches. Set both to FS-5L (LATCH). A mono cable carries only one switch.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func slotMapping(_ controls: String, _ slot: String) -> some View {
        HStack(spacing: 8) {
            Text(controls).font(.caption).foregroundStyle(.secondary)
            Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
            Text(slot).font(.caption.weight(.semibold))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
        .accessibilityElement(children: .combine)
    }

    private func footswitchDiagram(letter: String, action: String) -> some View {
        HStack(spacing: 7) {
            Text(letter)
                .font(.caption.bold())
                .frame(width: 22, height: 22)
                .background(Color.brandOrange.opacity(0.18), in: Circle())
            Text(action).font(.caption.weight(.medium))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Switch \(letter): \(action)")
    }
}

struct SlotSaveSheet: View {
    private struct Choice: Identifiable {
        let item: ImportedLiveset
        let index: Int
        var id: String { item.toneID(at: index) }
        var name: String { item.toneNames[index] }
        var reference: ToneReference { ToneReference(livesetID: item.id, index: index) }
    }

    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    /// Reads the original liveset and returns the tone's blocks in temporary-memory coordinates.
    let blocks: (ToneReference) throws -> [KatanaBlock]
    let save: ([KatanaBlock], AmpSlot) -> Bool
    @Environment(\.dismiss) private var dismiss

    @State private var slot: AmpSlot
    @State private var tone: ToneReference?
    @State private var raw: [KatanaBlock]?
    @State private var backup: KatanaSlotBackup?
    @State private var query = ""
    @State private var categoryFilter: ToneCategory?
    @State private var flow = SlotSaveFlow()
    @State private var problem: String?

    init(library: LibraryStore, connection: AmpConnection, request: SlotSaveRequest,
         blocks: @escaping (ToneReference) throws -> [KatanaBlock], save: @escaping ([KatanaBlock], AmpSlot) -> Bool) {
        self.library = library
        self.connection = connection
        self.blocks = blocks
        self.save = save
        _slot = State(initialValue: request.slot ?? .a1)
        _tone = State(initialValue: request.tone)
        _raw = State(initialValue: request.tone.flatMap { reference in try? blocks(reference) })
        _backup = State(initialValue: request.backup.flatMap { url in
            (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(KatanaSlotBackup.self, from: $0) }
        })
    }

    private var toneName: String? { tone.flatMap { library.source(for: $0)?.toneNames[$0.index] } }
    private var canOverwrite: Bool {
        raw != nil && connection.slotNames[slot] != nil && connection.slotGate == .ready && flow.step == .choosing && problem == nil
    }
    private var matches: [Choice] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return library.sortedTones().compactMap { reference in library.source(for: reference).map { Choice(item: $0, index: reference.index) } }
            .filter { choice in
                let category = library.category(for: choice.item, index: choice.index)
                guard categoryFilter == nil || categoryFilter == category else { return false }
                return term.isEmpty || [choice.name, library.displayName(for: choice.item), choice.item.filename, category.title, category.rawValue]
                    .contains { $0.localizedCaseInsensitiveContains(term) }
            }
    }
    private var favoriteMatches: [Choice] { matches.filter { library.favoriteIDs.contains($0.id) } }
    private var otherMatches: [Choice] { matches.filter { !library.favoriteIDs.contains($0.id) } }

    var body: some View {
        let placed = raw.map { SlotStore.placing($0, in: slot) }
        let existing = connection.slotNames[slot]
        VStack(alignment: .leading, spacing: 14) {
            Text("Save to amp slot").font(.title2.bold())
            if backup == nil && raw == nil {
                tonePicker
            } else {
                chosen
            }
            destination
            if let placed { summary(placed, existing: existing) }
            HStack {
                if let problem { Text(problem).font(.caption).foregroundStyle(.red).lineLimit(2) }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(flow.step == .saving ? "Saving…" : "Overwrite \(slot.title)…", role: .destructive) { flow.askToConfirm() }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                    .disabled(!canOverwrite)
            }
        }
        .padding(24)
        .frame(width: 640)
        .onAppear { if connection.slotNames.isEmpty && !connection.checking { connection.readSlots() } }
        .onChange(of: connection.checking) { _, busy in
            if !busy && flow.step == .saving { dismiss() }
        }
        .interactiveDismissDisabled(flow.step == .saving)
        .confirmationDialog("Overwrite \(slot.title)?", isPresented: Binding(
            get: { flow.step == .confirming }, set: { if !$0 { flow.cancel() } }
        ), titleVisibility: .visible) {
            Button("Overwrite \(slot.title)", role: .destructive) {
                if let placed, flow.confirm(), !save(placed, slot) { flow.cancel() }
            }
            Button("Cancel", role: .cancel) { flow.cancel() }
        } message: {
            Text("“\(existing ?? "the tone")” on \(slot.title) is replaced with “\(backup?.name ?? toneName ?? "")” for good. The old tone is backed up first.")
        }
    }

    private var tonePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Find a tone by name or liveset", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Find a tone to save")
            ScrollView(.horizontal) {
                HStack(spacing: 5) {
                    categoryPill("All", category: nil)
                    ForEach(ToneCategory.primaryCases) { category in
                        categoryPill(category.title, category: category)
                    }
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if !favoriteMatches.isEmpty {
                        Text("Favorites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                            ForEach(favoriteMatches) { choice in choiceButton(choice, compact: true) }
                        }
                    }
                    if !otherMatches.isEmpty {
                        Text(favoriteMatches.isEmpty ? "Tones" : "All other tones")
                            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        ForEach(otherMatches) { choice in choiceButton(choice, compact: false) }
                    }
                    if matches.isEmpty {
                        Text("No matching tones").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(height: 250)
            .id(categoryFilter)
            Text("Browsing and choosing send nothing to the amp. Only the final “Overwrite” writes.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func categoryPill(_ title: String, category: ToneCategory?) -> some View {
        let selected = categoryFilter == category
        let tint = category.map(\.tint) ?? Color.brandOrange
        return Button { categoryFilter = category } label: {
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
        .accessibilityLabel("\(title) tones")
    }

    private func choiceButton(_ choice: Choice, compact: Bool) -> some View {
        Button {
            tone = choice.reference
            problem = nil
            do { raw = try blocks(choice.reference) }
            catch { raw = nil; problem = error.localizedDescription }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(choice.name).fontWeight(.medium).lineLimit(1)
                    if compact {
                        Text(library.displayName(for: choice.item)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                if let origin = choice.item.origin { OriginBadge(origin: origin) }
                Spacer(minLength: 0)
                if !compact {
                    Text(library.displayName(for: choice.item)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, compact ? 7 : 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Choose \(choice.name) from \(library.displayName(for: choice.item))")
    }

    private var chosen: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let item = tone.flatMap({ library.source(for: $0) }), let tone {
                HStack(spacing: 6) {
                    Text(item.toneNames[tone.index]).font(.headline)
                    if let origin = item.origin { OriginBadge(origin: origin, note: item.originNote(at: tone.index)) }
                }
                Text("From \(library.displayName(for: item))").font(.caption).foregroundStyle(.secondary)
                if case .draft = item.origin {
                    Text("Draft: converted from another Katana model. It has not been heard on this amp.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("Choose another tone") { self.tone = nil; raw = nil; problem = nil }
                    .controlSize(.small)
            }
            if let backup {
                Text("Local backup “\(backup.name)” from \(backup.createdAt.formatted(date: .abbreviated, time: .shortened))").font(.headline)
                Text("This writes the backup back into the channel it came from.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var destination: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Destination").font(.headline)
            Picker("Destination", selection: $slot) {
                ForEach(AmpSlot.displayOrder) { slot in
                    Text("\(slot.title) · \(connection.slotNames[slot] ?? "not read")").tag(slot)
                }
            }
            .labelsHidden()
            .frame(width: 330)
            .disabled(backup != nil)
            Text(slot.panel).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func summary(_ placed: [KatanaBlock], existing: String?) -> some View {
        let volume = placed.first { $0.key == "UserPatch%Patch_0" }?.data[KatanaProtocol.channelVolumeOffset]
        return VStack(alignment: .leading, spacing: 6) {
            if existing == nil {
                HStack(spacing: 8) {
                    Button("Read slots") { connection.readSlots() }
                        .disabled(connection.checking || connection.currentName == nil)
                        .help(connection.currentName == nil ? "Connect amp to enable" : "Read the saved channel names before overwriting")
                    Text("Read the amp to see what \(slot.title) holds before overwriting it.").font(.caption)
                }
            }
            row("On the amp now", existing ?? "Not read yet")
            row("Replace with", backup?.name ?? toneName ?? "No tone chosen")
            row("Channel volume", "Stores the preset's own value" + (volume.map { " (\($0))" } ?? "") + ".")
            Text("Keep volume applies only to “Load on amp”, not here. Loudness differs from tone to tone; this save does not match it.")
                .font(.caption).foregroundStyle(.secondary)
            if !connection.slotSaveProven {
                Label("Not yet tried on your amp", systemImage: "exclamationmark.triangle")
                    .font(.callout.weight(.semibold))
                Text("Slot saving with Workbench has not run on this amp before. The channel is backed up, then written, then read back.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).foregroundStyle(.secondary).frame(width: 110, alignment: .leading)
            Text(value).fontWeight(.medium)
        }
    }
}
