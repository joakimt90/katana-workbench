import SwiftUI

struct WorkbenchDraft: Equatable {
    var name: String
    var effects: [String]
    var note: String
    var checks: Set<String>
}

struct WorkbenchView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    var loadTone: (ImportedLiveset, Int) -> Void
    var goToLiveset: (String) -> Void
    @Binding var drafts: [ToneReference: WorkbenchDraft]
    @State private var baseline: WorkbenchDraft?
    @AppStorage("workbenchChecksExpanded") private var checksExpanded = true
    @State private var autoLoad = false
    enum Filter: String, CaseIterable { case all = "All"; case unverified = "Unverified"; case verified = "Verified"; case needsWork = "Needs work"; case skipped = "Skipped" }
    static let checks: [(id: String, label: String)] = [("loads", "Loads without error"), ("sounds", "Sounds as expected"), ("volume", "Volume matches last"), ("name", "Name matches sound"), ("tags", "Effects look right")]
    @State private var filter: Filter = .unverified
    @State private var searchText = ""
    @State private var selected: ToneReference?
    @SceneStorage("workbenchLastTone") private var lastTone = ""
    @State private var editedName = ""
    @State private var editedEffects: [String] = []
    @State private var suggested: [String] = []
    @State private var note = ""
    @State private var passedChecks: Set<String> = []
    @State private var effectSlot: EffectSlot = .primary
    @State private var saveNotice: String?
    @State private var isEditingName = false
    @FocusState private var nameFocused: Bool
    @FocusState private var noteFocused: Bool
    private enum EffectSlot: String, CaseIterable { case primary = "Primary"; case secondary = "Secondary" }
    private var workbenchOrder: [ToneReference] {
        library.sortedLivesets().flatMap { item in item.toneNames.indices.filter { !library.isHidden(item, index: $0) }.map { ToneReference(livesetID: item.id, index: $0) } }
    }
    private var allTones: [ToneReference] { workbenchOrder }
    private func status(of ref: ToneReference) -> WorkbenchRecord.Status? { guard let item = library.source(for: ref) else { return nil }; return library.workbenchRecords[item.toneID(at: ref.index)]?.status }
    private var verifiedCount: Int { allTones.filter { status(of: $0) == .verified }.count }
    private var needsWorkCount: Int { allTones.filter { status(of: $0) == .needsWork }.count }
    private var skippedCount: Int { allTones.filter { status(of: $0) == .skipped }.count }
    private var unverifiedCount: Int { allTones.count - verifiedCount - needsWorkCount - skippedCount }
    private func count(for f: Filter) -> Int { switch f { case .all: return allTones.count; case .unverified: return unverifiedCount; case .verified: return verifiedCount; case .needsWork: return needsWorkCount; case .skipped: return skippedCount } }
    private var queue: [ToneReference] {
        allTones.filter { ref in switch filter { case .all: return true; case .unverified: return status(of: ref) == nil; case .verified: return status(of: ref) == .verified; case .needsWork: return status(of: ref) == .needsWork; case .skipped: return status(of: ref) == .skipped } }.filter { ref in guard !searchText.isEmpty else { return true }; guard let item = library.source(for: ref) else { return false }; let q = searchText.lowercased(); return library.toneDisplayName(for: item, index: ref.index).lowercased().contains(q) || library.displayName(for: item).lowercased().contains(q) }
    }
    private var current: ToneReference? { if let s = selected, queue.contains(s) { return s }; return queue.first }
    private var currentItem: ImportedLiveset? { current.flatMap { library.source(for: $0) } }
    private var currentOverallIndex: Int? { guard let c = current else { return nil }; return allTones.firstIndex(of: c) }
    private var upNext: [ToneReference] { guard let cur = current, let idx = queue.firstIndex(of: cur) else { return Array(queue.prefix(4)) }; return Array(queue.dropFirst(idx + 1).prefix(4)) }
    private var justDone: [ToneReference] { allTones.filter { status(of: $0) == .verified }.sorted { (a, b) in (library.workbenchRecords[recordKey(for: a)]?.updatedAt ?? .distantPast) > (library.workbenchRecords[recordKey(for: b)]?.updatedAt ?? .distantPast) }.prefix(3).map { $0 } }
    private func recordKey(for ref: ToneReference) -> String { guard let item = library.source(for: ref) else { return "tone:\(ref.livesetID):\(ref.index)" }; return item.toneID(at: ref.index) }
    private var draft: WorkbenchDraft {
        WorkbenchDraft(name: editedName, effects: editedEffects, note: note, checks: passedChecks)
    }

    private func rememberDraft() {
        guard let selected, let baseline else { return }
        drafts[selected] = draft == baseline ? nil : draft
    }

    private func show(_ ref: ToneReference?, preserve: Bool = true) {
        if preserve { rememberDraft() }
        selected = ref
        baseline = nil
        isEditingName = false
        guard let ref, let item = library.source(for: ref) else { return }
        let stored = library.effects(for: item, index: ref.index)
        suggested = library.suggestedTags(for: item, index: ref.index)
        let record = library.workbenchRecord(for: ref)
        let initial = WorkbenchDraft(
            name: library.toneDisplayName(for: item, index: ref.index),
            effects: stored.isEmpty && record == nil ? Array(suggested.prefix(TagTaxonomy.maxEffectsPerTone)) : stored,
            note: record?.note ?? "", checks: Set(record?.passedChecks ?? [])
        )
        baseline = initial
        let value = drafts[ref] ?? initial
        editedName = value.name
        editedEffects = value.effects
        note = value.note
        passedChecks = value.checks
        effectSlot = editedEffects.isEmpty ? .primary : .secondary
    }

    private func saveCurrent(status: WorkbenchRecord.Status) {
        guard let ref = current, let item = library.source(for: ref) else { return }
        let oldIndexInQueue = queue.firstIndex(of: ref) ?? 0
        let finalName = editedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? item.toneNames[ref.index] : editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        if status == .needsWork && note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            saveNotice = "Add a short note before marking Needs work."
            noteFocused = true
            return
        }
        let record = WorkbenchRecord(status: status, updatedAt: Date(), note: note.trimmingCharacters(in: .whitespacesAndNewlines), passedChecks: Array(passedChecks).sorted(), nameAtVerification: finalName, tagsAtVerification: editedEffects)
        guard library.saveReview(record, for: ref) else { return }
        drafts[ref] = nil
        saveNotice = status == .verified ? "Verified and saved." : status == .needsWork ? "Needs work saved." : "Skipped and saved."
        let remaining = queue
        let index = remaining.firstIndex(of: ref).map { $0 + 1 } ?? oldIndexInQueue
        let next = remaining.indices.contains(index) ? remaining[index] : nil
        show(next ?? remaining.last, preserve: false)
        if autoLoad, status == .verified, connection.canLoad, let next, next != ref,
           let source = library.source(for: next) {
            loadTone(source, next.index)
        }
    }
    private func selectTone(_ ref: ToneReference) {
        if !queue.contains(ref) { filter = .all; searchText = "" }
        show(ref)
    }
    private func goPrevious() { guard let cur = current, let idx = queue.firstIndex(of: cur), idx > 0 else { return }; let prev = queue[idx - 1]; show(prev) }
    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    progress
                    filterRow
                    if queue.isEmpty {
                        emptyState
                    } else if let ref = current, let item = currentItem {
                        let wide = geometry.size.width >= 880
                        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16))
                                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
                        layout {
                            currentCard(ref: ref, item: item)
                            sideLists.frame(width: wide ? 260 : nil, alignment: .topLeading)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
        }
        .onAppear {
            let previous = allTones.first { recordKey(for: $0) == lastTone }
            if let previous, !queue.contains(previous) { filter = .all }
            show(previous ?? current, preserve: false)
        }
        .onDisappear {
            if let selected { lastTone = recordKey(for: selected) }
            rememberDraft()
            autoLoad = false
        }
        .onChange(of: queue) { _, _ in
            if selected != current { show(current) }
        }
        .onChange(of: connection.currentName) { _, name in
            if name == nil { autoLoad = false }
        }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Workbench").font(.largeTitle.bold())
            Text("Load → Listen → Confirm. Keep each tone’s name and effects honest.").font(.body).foregroundStyle(.secondary)
            if let saveNotice { Label(saveNotice, systemImage: saveNotice.hasPrefix("Add") ? "exclamationmark.circle" : "checkmark.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(saveNotice.hasPrefix("Add") ? Color.orange : Color.green) }
        }
    }
    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text("\(verifiedCount) / \(allTones.count) verified").font(.body.weight(.semibold)); Spacer(); Text("\(unverifiedCount) to go · \(needsWorkCount) needs work · \(skippedCount) skipped").font(.callout).foregroundStyle(.secondary) }
            GeometryReader { geo in ZStack(alignment: .leading) { RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)).frame(height: 8); RoundedRectangle(cornerRadius: 4).fill(Color.brandOrange).frame(width: allTones.isEmpty ? 0 : geo.size.width * CGFloat(verifiedCount) / CGFloat(allTones.count), height: 8) } }.frame(height: 8)
        }.padding(12).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }
    private var filterRow: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 6) {
                    ForEach(Filter.allCases, id: \.self) { f in
                        Button { filter = f; show(queue.first) } label: {
                            HStack(spacing: 4) { Text(f.rawValue).fixedSize(); Text("(\(count(for: f)))").fixedSize().foregroundStyle(filter == f ? Color.white.opacity(0.8) : Color.secondary) }.font(.body.weight(filter == f ? .semibold : .regular)).lineLimit(1).padding(.horizontal, 14).padding(.vertical, 10).background(filter == f ? Color.brandOrange : Color.primary.opacity(0.06), in: Capsule()).foregroundStyle(filter == f ? Color.white : Color.primary).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("\(f.rawValue), \(count(for: f)) \(count(for: f) == 1 ? "tone" : "tones")").accessibilityAddTraits(filter == f ? [.isButton, .isSelected] : [.isButton])
                    }
                }
            }
            TextField("Search tones…", text: $searchText).textFieldStyle(.roundedBorder).frame(width: 200)
        }
    }
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(verifiedCount == allTones.count && !allTones.isEmpty ? "WorkbenchDone" : "EmptyState").resizable().scaledToFit().frame(width: 210, height: 140).accessibilityHidden(true)
            Text(!searchText.isEmpty ? "No matching tones." : filter == .unverified ? "All caught up — every tone is verified, needs work, or skipped." : "Nothing in this filter.").font(.headline)
            if filter != .all { Button("Show all →") { filter = .all }.buttonStyle(.plain).foregroundStyle(Color.brandOrange) }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }
    private func currentCard(ref: ToneReference, item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Group { contextRow(ref: ref, item: item) }
            Group { heroRow(ref: ref, item: item) }
            Group { loadRow(ref: ref, item: item) }
            Group { tagRow }
            Group { checksRow }
            Group { decideRow(ref: ref, item: item) }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }
    private func contextRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                statusBadge(for: ref)
                Text("Tone \(ref.index + 1) of \(item.toneNames.count) · #\((currentOverallIndex ?? 0) + 1) of \(allTones.count)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                if status(of: ref) != nil {
                    Button("Clear verification") {
                        if library.clearWorkbenchRecord(for: ref) { show(ref) }
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Button("Open liveset →") { goToLiveset(item.id) }.buttonStyle(.plain).foregroundStyle(Color.brandOrange).font(.caption).fixedSize(horizontal: true, vertical: false)
            }
            Text("Liveset: \(library.displayName(for: item))").font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text("File: \(item.filename)").font(.caption2).foregroundStyle(.tertiary).lineLimit(1).help(item.filename)
        }
    }
    private func heroRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    if isEditingName {
                        HStack(spacing: 8) {
                            TextField("Tone name", text: $editedName).textFieldStyle(.roundedBorder).font(.title.weight(.bold)).focused($nameFocused).onSubmit { isEditingName = false }
                            Button("Done") { isEditingName = false }.buttonStyle(.borderedProminent).tint(Color.brandOrange)
                        }
                    } else {
                        Button { isEditingName = true; nameFocused = true } label: { HStack(spacing: 8) { Text(editedName.isEmpty ? item.toneNames[ref.index] : editedName).font(.largeTitle.bold()).lineLimit(1).multilineTextAlignment(.leading); Image(systemName: "pencil").font(.title3).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain).help("Click to edit tone name")
                    }
                    ToneFavoriteButton(library: library, item: item, index: ref.index)
                }
                if editedName != item.toneNames[ref.index] && !editedName.isEmpty { Text("File says: \(item.toneNames[ref.index]) — rename only changes what the app shows.").font(.callout).foregroundStyle(.secondary) }
                else { Text("Click the name to rename. File keeps the original.").font(.callout).foregroundStyle(.secondary) }
            }
            Spacer()
            Toggle("Auto-load next", isOn: $autoLoad)
                .toggleStyle(.switch).disabled(connection.currentName == nil)
                .help("After confirming, load the next tone on the amp. Resets when you leave Workbench or disconnect.")
        }
    }
    private func loadRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if connection.currentName != nil {
                Button { loadTone(item, ref.index) } label: {
                    Label("Load on amp", systemImage: "speaker.wave.2.fill")
                        .font(.title3.bold()).frame(maxWidth: .infinity, minHeight: 40)
                }.buttonStyle(.borderedProminent).tint(Color.brandOrange).disabled(!connection.canLoad)
                if let now = connection.currentName {
                    Text(connection.loadedToneID == item.toneID(at: ref.index) ? "Playing this tone" : "On amp: \(now)")
                        .font(.callout).foregroundStyle(.secondary)
                }
            } else {
                Label("Connect the amp to play. You can edit the name and effects offline.", systemImage: "cable.connector.slash")
                    .foregroundStyle(.secondary)
            }
        }
    }
    private func assignEffect(_ effect: String) {
        let canonical = TagTaxonomy.canonicalName(for: effect)
        switch effectSlot {
        case .primary:
            if editedEffects.first?.caseInsensitiveCompare(canonical) == .orderedSame { editedEffects.removeFirst() }
            else { editedEffects = [canonical] + editedEffects.filter { $0.caseInsensitiveCompare(canonical) != .orderedSame }.prefix(1) }
            if editedEffects.count == 1 { effectSlot = .secondary }
        case .secondary:
            if editedEffects.dropFirst().first?.caseInsensitiveCompare(canonical) == .orderedSame { if editedEffects.count > 1 { editedEffects.removeLast() } }
            else if editedEffects.first?.caseInsensitiveCompare(canonical) != .orderedSame {
                if editedEffects.isEmpty { editedEffects = [canonical] } else { editedEffects = [editedEffects[0], canonical] }
            }
        }
    }
    private func effectTagButton(_ tag: ToneTag) -> some View {
        let t = tag.rawValue
        let primary = editedEffects.first?.caseInsensitiveCompare(t) == .orderedSame
        let secondary = editedEffects.dropFirst().first?.caseInsensitiveCompare(t) == .orderedSame
        let isSuggested = suggested.contains { $0.caseInsensitiveCompare(t) == .orderedSame }
        return Button { assignEffect(t) } label: {
            HStack(spacing: 4) {
                Image(systemName: TagTaxonomy.symbolName(for: tag)).imageScale(.medium).accessibilityHidden(true)
                if primary { Text("P").font(.caption2.weight(.bold)) }
                if secondary { Text("S").font(.caption2.weight(.bold)) }
                Text(t).lineLimit(1)
                if isSuggested && !primary && !secondary { Image(systemName: "sparkles").font(.caption2) }
            }
            .font(.body.weight(primary || secondary ? .semibold : .regular))
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(primary ? Color.brandOrange : secondary ? Color.brandOrange.opacity(0.24) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 7))
            .foregroundStyle(primary ? Color.white : Color.primary)
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(isSuggested ? Color.brandOrange : Color.clear, style: StrokeStyle(lineWidth: 1, dash: [3])))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(t), \(primary ? "primary" : secondary ? "secondary" : isSuggested ? "suggested" : "not selected") effect")
    }
    private func effectSlotPill(_ slot: EffectSlot) -> some View {
        let value = slot == .primary ? editedEffects.first : editedEffects.dropFirst().first
        return Button { effectSlot = slot } label: {
                HStack(spacing: 6) { Text(slot == .primary ? "1" : "2").font(.callout.weight(.bold)); Text("\(slot.rawValue):"); Text(value ?? "None").fontWeight(.semibold) }
                .font(.body).lineLimit(1).fixedSize().padding(.horizontal, 12).frame(minHeight: 38)
                .background(effectSlot == slot ? Color.brandOrange.opacity(0.18) : Color.primary.opacity(0.06), in: Capsule())
                .foregroundStyle(effectSlot == slot ? Color.brandOrange : Color.primary).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("Slot \(slot == .primary ? "1" : "2"), \(slot.rawValue) effect: \(value ?? "none")")
    }
    private var tagRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
            Text("EFFECTS — PRIMARY + OPTIONAL SECONDARY").font(.callout.weight(.bold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(editedEffects.count) / \(TagTaxonomy.maxEffectsPerTone)").font(.callout.weight(.semibold)).foregroundStyle(.secondary)
                if !editedEffects.isEmpty { Button("Clear") { editedEffects = []; effectSlot = .primary }.buttonStyle(.plain).foregroundStyle(.secondary).font(.body) }
            }
            HStack(spacing: 6) {
                effectSlotPill(.primary)
                Button { editedEffects.swapAt(0, 1) } label: {
                    Label("Swap effects", systemImage: "arrow.left.arrow.right").labelStyle(.iconOnly).frame(width: 32, height: 32)
                }.disabled(editedEffects.count != 2).help("Swap primary and secondary effects")
                effectSlotPill(.secondary).disabled(editedEffects.isEmpty)
                Spacer(minLength: 0)
            }
            ViewThatFits(in: .horizontal) {
                effectGrid(6)
                effectGrid(4)
                effectGrid(3)
                effectGrid(2)
            }
            if !suggested.isEmpty { Text("Suggested from the tone name or legacy category: \(suggested.joined(separator: ", ")).").font(.callout).foregroundStyle(.secondary) }
        }
    }
    private func effectGrid(_ count: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 138), spacing: 6), count: count), spacing: 6) {
            ForEach(TagTaxonomy.allTags, id: \.self) { tag in effectTagButton(tag) }
        }.frame(minWidth: CGFloat(count * 144 - 6))
    }
    private var checksRow: some View {
        DisclosureGroup(isExpanded: $checksExpanded) {
            ViewThatFits(in: .horizontal) {
                checkGrid(5)
                checkGrid(3)
                checkGrid(2)
            }
        } label: {
            Text("Quick check · Optional  \(passedChecks.count)/5").font(.headline)
        }
    }

    private func checkGrid(_ count: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: count)) {
            ForEach(Self.checks, id: \.id) { check in
                let on = passedChecks.contains(check.id)
                Button {
                    if on { passedChecks.remove(check.id) } else { passedChecks.insert(check.id) }
                } label: {
                    Label(check.label, systemImage: on ? "checkmark.square.fill" : "square")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(on ? Color.green.opacity(0.16) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityValue(on ? "Checked" : "Unchecked")
            }
        }.frame(minWidth: CGFloat(count * 152))
    }

    private func decideRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Note (required for Needs work)", text: $note)
                .textFieldStyle(.roundedBorder).controlSize(.large).focused($noteFocused).accessibilityLabel("Tone note")
            if hasUnsavedChanges {
                HStack {
                    Label("Unsaved draft", systemImage: "pencil.circle").foregroundStyle(.orange)
                    Button("Discard draft") { drafts[ref] = nil; show(ref, preserve: false) }
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack { reviewButtons(ref) }.fixedSize(horizontal: true, vertical: false)
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())]) { reviewButtons(ref) }
            }
        }
    }

    @ViewBuilder private func reviewButtons(_ ref: ToneReference) -> some View {
        Button { goPrevious() } label: { Text("← Previous").frame(minWidth: 80, minHeight: 34) }
            .disabled(queue.first == ref).keyboardShortcut(.leftArrow, modifiers: .command)
        Button { saveCurrent(status: .skipped) } label: { Text("Skip for later").frame(minWidth: 88, minHeight: 34) }
            .keyboardShortcut("k", modifiers: .command)
        Button { saveCurrent(status: .needsWork) } label: { Text("Needs work").frame(minWidth: 88, minHeight: 34) }
        Button { saveCurrent(status: .verified) } label: {
            Text("Confirm & Next →").font(.title3.bold()).frame(minWidth: 156, minHeight: 40)
        }.buttonStyle(.borderedProminent).tint(Color.brandOrange).keyboardShortcut(.return, modifiers: .command)
            .disabled(autoLoad && connection.checking).help("Save name and effects, verify and advance (⌘⏎)")
    }
    private var hasUnsavedChanges: Bool { baseline != nil && draft != baseline }
    private func statusBadge(for ref: ToneReference) -> some View {
        let st = status(of: ref)
        let (label, color): (String, Color) = { switch st { case .verified: return ("Verified", Color.green); case .needsWork: return ("Needs work", Color.orange); case .skipped: return ("Skipped", Color.gray); case nil: return ("Unverified", Color.brandOrange) } }()
        return Text(label).font(.caption.weight(.semibold)).lineLimit(1).fixedSize().padding(.horizontal, 8).padding(.vertical, 4).background(color.opacity(0.14), in: Capsule()).foregroundStyle(color)
    }
    private var sideLists: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Up next").font(.headline)
                Text("Same order as the main list — liveset by liveset.").font(.caption).foregroundStyle(.secondary)
                if upNext.isEmpty { Text("No more in this filter.").font(.callout).foregroundStyle(.secondary) }
                ForEach(Array(upNext.enumerated()), id: \.offset) { i, ref in if let item = library.source(for: ref) { Button { selectTone(ref) } label: { HStack(spacing: 6) { Text("\(i + 1).").font(.caption).foregroundStyle(.secondary); VStack(alignment: .leading, spacing: 1) { HStack {
                            Text(library.toneDisplayName(for: item, index: ref.index)).lineLimit(1)
                            if library.favoriteIDs.contains(item.toneID(at: ref.index)) {
                                Image(systemName: "heart.fill").foregroundStyle(Color.brandOrange).accessibilityLabel("Favorite")
                            }
                        }
                        let effects = library.effects(for: item, index: ref.index)
                        if !effects.isEmpty { Text(effects.prefix(2).joined(separator: " · ")).font(.callout).lineLimit(1) }
                        Text("\(library.displayName(for: item)) · Tone \(ref.index + 1) of \(item.toneNames.count)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }; Spacer(); statusDot(for: ref) }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8)) } }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Just verified").font(.headline)
                if justDone.isEmpty { Text("Nothing verified yet.").font(.callout).foregroundStyle(.secondary) }
                ForEach(justDone, id: \.self) { ref in if let item = library.source(for: ref) { Button { selectTone(ref) } label: { HStack { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green); Text(library.toneDisplayName(for: item, index: ref.index)).lineLimit(1); Spacer() }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8)) } }
            }
            Text("Tip: ⌘⏎ confirms. Click the tone name to rename.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func statusDot(for ref: ToneReference) -> some View { let st = status(of: ref); let c: Color = { switch st { case .verified: return .green; case .needsWork: return .orange; case .skipped: return .gray; case nil: return .brandOrange } }(); return Circle().fill(c).frame(width: 7, height: 7) }
}
