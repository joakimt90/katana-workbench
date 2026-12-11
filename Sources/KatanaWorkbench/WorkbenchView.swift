import SwiftUI

struct WorkbenchView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    var loadTone: (ImportedLiveset, Int) -> Void
    var goToLiveset: (String) -> Void
    enum Filter: String, CaseIterable { case all = "All"; case unverified = "Unverified"; case verified = "Verified"; case needsWork = "Needs work"; case skipped = "Skipped" }
    static let checks: [(id: String, label: String)] = [("loads", "Loads without error"), ("sounds", "Sounds as expected"), ("volume", "Volume balanced vs last tone"), ("name", "Name matches sound"), ("tags", "Tags look right")]
    @State private var filter: Filter = .unverified
    @State private var searchText = ""
    @State private var selected: ToneReference?
    @State private var editedName = ""
    @State private var editedTags: [String] = []
    @State private var suggested: [String] = []
    @State private var selectedGroup = TagTaxonomy.groups[0].title
    @State private var newTagText = ""
    @State private var note = ""
    @State private var passedChecks: Set<String> = []
    @State private var hasLoadedEditing = false
    @State private var isEditingName = false
    @State private var showingCustomTag = false
    @FocusState private var nameFocused: Bool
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
    private func loadEditing(for ref: ToneReference) {
        guard let item = library.source(for: ref) else { return }
        editedName = library.toneDisplayName(for: item, index: ref.index)
        let stored = library.tags(for: item, index: ref.index)
        suggested = library.suggestedTags(for: item, index: ref.index)
        // No saved tags yet → pre-select suggestions (max 3). Saved tags always win and are never truncated.
        editedTags = stored.isEmpty ? Array(suggested.prefix(TagTaxonomy.maxTagsPerTone)) : stored
        selectedGroup = TagTaxonomy.groups.first { group in suggested.contains { tagName in group.tags.contains { $0.rawValue.caseInsensitiveCompare(tagName) == .orderedSame } } }?.title ?? TagTaxonomy.groups[0].title
        newTagText = ""; showingCustomTag = false; isEditingName = false
        if let rec = library.workbenchRecord(for: ref) { note = rec.note; passedChecks = Set(rec.passedChecks) } else { note = ""; passedChecks = [] }
    }
    private func saveCurrent(status: WorkbenchRecord.Status) {
        guard let ref = current, let item = library.source(for: ref) else { return }
        let oldIndexInQueue = queue.firstIndex(of: ref) ?? 0
        let finalName = editedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? item.toneNames[ref.index] : editedName.trimmingCharacters(in: .whitespacesAndNewlines)
        let nameOK = library.setToneName(finalName, for: ref)
        let tagsOK = library.setTags(editedTags, for: ref)
        let record = WorkbenchRecord(status: status, updatedAt: Date(), note: note.trimmingCharacters(in: .whitespacesAndNewlines), passedChecks: Array(passedChecks).sorted(), nameAtVerification: finalName, tagsAtVerification: editedTags)
        let recordOK = library.setWorkbenchRecord(record, for: ref)
        guard nameOK && tagsOK && recordOK else { return }
        let nextQueue = queue
        if nextQueue.isEmpty { selected = nil }
        else if let savedIndex = nextQueue.firstIndex(of: ref) {
            let nextIndex = min(savedIndex + 1, nextQueue.count - 1)
            selected = nextQueue[nextIndex]; loadEditing(for: nextQueue[nextIndex])
        }
        else if oldIndexInQueue < nextQueue.count { selected = nextQueue[oldIndexInQueue]; loadEditing(for: nextQueue[oldIndexInQueue]) }
        else { selected = nextQueue.last; if let l = nextQueue.last { loadEditing(for: l) } }
    }
    private func selectTone(_ ref: ToneReference) {
        if !queue.contains(ref) { filter = .all; searchText = "" }
        selected = ref; loadEditing(for: ref)
    }
    private func goPrevious() { guard let cur = current, let idx = queue.firstIndex(of: cur), idx > 0 else { return }; let prev = queue[idx - 1]; selected = prev; loadEditing(for: prev) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Group { header }
                Group { progress }
                Group { filterRow }
                Group {
                    if queue.isEmpty { emptyState } else if let ref = current, let item = currentItem { HStack(alignment: .top, spacing: 16) { Group { currentCard(ref: ref, item: item) }; Group { sideLists } } }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { if !hasLoadedEditing { hasLoadedEditing = true; let first = allTones.first { status(of: $0) == nil } ?? queue.first ?? allTones.first; selected = first; if let f = first { loadEditing(for: f) } } }
        .onChange(of: selected) { _, new in if let n = new { loadEditing(for: n) } }
        .onChange(of: searchText) { _, _ in if let s = selected, !queue.contains(s) { selected = queue.first; if let f = queue.first { loadEditing(for: f) } } }
        .onChange(of: filter) { _, _ in if let s = selected, !queue.contains(s) { selected = queue.first; if let f = queue.first { loadEditing(for: f) } } }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Workbench").font(.largeTitle.bold())
            Text("Load → Listen → Confirm. Large buttons for use with guitar in hand.").font(.callout).foregroundStyle(.secondary)
        }
    }
    private var progress: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text("\(verifiedCount) / \(allTones.count) verified").font(.callout.weight(.semibold)); Spacer(); Text("\(unverifiedCount) to go · \(needsWorkCount) needs work · \(skippedCount) skipped").font(.caption).foregroundStyle(.secondary) }
            GeometryReader { geo in ZStack(alignment: .leading) { RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)).frame(height: 8); RoundedRectangle(cornerRadius: 4).fill(Color.brandOrange).frame(width: allTones.isEmpty ? 0 : geo.size.width * CGFloat(verifiedCount) / CGFloat(allTones.count), height: 8) } }.frame(height: 8)
        }.padding(12).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
    }
    private var filterRow: some View {
        HStack(spacing: 6) {
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 6) {
                    ForEach(Filter.allCases, id: \.self) { f in
                        Button { filter = f; if let first = queue.first { selected = first; loadEditing(for: first) } } label: {
                            HStack(spacing: 4) { Text(f.rawValue).fixedSize(); Text("(\(count(for: f)))").fixedSize().foregroundStyle(filter == f ? Color.white.opacity(0.8) : Color.secondary) }.font(.callout.weight(filter == f ? .semibold : .regular)).lineLimit(1).padding(.horizontal, 12).padding(.vertical, 8).background(filter == f ? Color.brandOrange : Color.primary.opacity(0.06), in: Capsule()).foregroundStyle(filter == f ? Color.white : Color.primary).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("\(f.rawValue), \(count(for: f)) tones").accessibilityAddTraits(filter == f ? [.isButton, .isSelected] : [.isButton])
                    }
                }
            }
            TextField("Search tones…", text: $searchText).textFieldStyle(.roundedBorder).frame(width: 200)
        }
    }
    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 8) { Text(filter == .unverified ? "All caught up — every tone is verified, needs work, or skipped." : "Nothing in this filter.").font(.headline); if filter != .all { Button("Show all →") { filter = .all }.buttonStyle(.plain).foregroundStyle(Color.brandOrange) } }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 10))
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
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
    }
    private func contextRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        HStack(spacing: 8) {
            statusBadge(for: ref)
            Text("Liveset: \(library.displayName(for: item)) · Tone \(ref.index + 1) of \(item.toneNames.count) · #\( (currentOverallIndex ?? 0) + 1) of \(allTones.count) · File: \(item.filename)").font(.caption).foregroundStyle(.secondary).lineLimit(1).layoutPriority(1)
            Spacer()
            Button("Clear verification") { _ = library.clearWorkbenchRecord(for: ref); loadEditing(for: ref) }.buttonStyle(.plain).foregroundStyle(.secondary).font(.callout).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            Button("Open liveset →") { goToLiveset(item.id) }.buttonStyle(.plain).foregroundStyle(Color.brandOrange).font(.callout).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        }
    }
    private func heroRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("NOW WORKING ON").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                Group {
                    if isEditingName {
                        HStack(spacing: 8) {
                            TextField("Tone name", text: $editedName).textFieldStyle(.roundedBorder).font(.title.weight(.bold)).focused($nameFocused).onSubmit { isEditingName = false }
                            Button("Done") { isEditingName = false }.buttonStyle(.borderedProminent).tint(Color.brandOrange)
                        }
                    } else {
                        Button { isEditingName = true; nameFocused = true } label: { HStack(spacing: 8) { Text(editedName.isEmpty ? item.toneNames[ref.index] : editedName).font(.largeTitle.bold()).lineLimit(1).multilineTextAlignment(.leading); Image(systemName: "pencil").font(.title3).foregroundStyle(.secondary) }.contentShape(Rectangle()) }.buttonStyle(.plain).help("Click to edit tone name")
                    }
                }
                if editedName != item.toneNames[ref.index] && !editedName.isEmpty { Text("File says: \(item.toneNames[ref.index]) — rename only changes what the app shows.").font(.caption).foregroundStyle(.secondary) }
                else { Text("Click the name to rename. File keeps the original.").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Button("Confirm & Next →") { saveCurrent(status: .verified) }.buttonStyle(.borderedProminent).tint(Color.brandOrange).font(.title3.weight(.bold)).lineLimit(1).fixedSize(horizontal: true, vertical: false).frame(minHeight: 56).padding(.horizontal, 6).keyboardShortcut(.return, modifiers: .command).help("Saves name + tags, marks verified, shows next tone (⌘⏎)")
        }
    }
    private func loadRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { loadTone(item, ref.index) } label: { HStack { Image(systemName: "speaker.wave.2.fill"); Text(connection.canLoad ? "LOAD THIS TONE ON AMP" : "CONNECT AMP TO LOAD") }.font(.title3.weight(.bold)).frame(maxWidth: .infinity).frame(height: 60).contentShape(Rectangle()) }.buttonStyle(.borderedProminent).tint(connection.canLoad ? Color.brandOrange : Color.gray).opacity(connection.canLoad ? 1 : 0.6).disabled(!connection.canLoad)
            if let now = connection.currentName {
                Text(now == library.toneDisplayName(for: item, index: ref.index) ? "Now playing this tone ✓ — play it, then Confirm." : "Now playing: \(now)").font(.callout).foregroundStyle(.secondary).lineLimit(1)
            } else { Text("Amp not connected — you can still fix name + tags, then Load later.").font(.callout).foregroundStyle(.secondary) }
        }
    }
    private var currentGroup: TagGroup { TagTaxonomy.groups.first { $0.title == selectedGroup } ?? TagTaxonomy.groups[0] }
    private var atMaxTags: Bool { editedTags.count >= TagTaxonomy.maxTagsPerTone }
    private func toggleTag(_ t: String) {
        if let idx = editedTags.firstIndex(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) { editedTags.remove(at: idx) }
        else if !atMaxTags { editedTags.append(t) }
    }
    private var tagRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack { Text("TAG — PICK A GROUP, THEN CHOOSE").font(.caption.weight(.bold)).foregroundStyle(.secondary); Spacer(); if !editedTags.isEmpty { Button("Clear tags") { editedTags = [] }.buttonStyle(.plain).foregroundStyle(.secondary).font(.callout) } }
            HStack(spacing: 8) {
                ForEach(TagTaxonomy.groups) { group in
                    let isOn = group.title == selectedGroup
                    Button { selectedGroup = group.title } label: {
                        Text(group.title).font(.callout.weight(isOn ? .bold : .medium))
                            .frame(maxWidth: .infinity).frame(minHeight: 44)
                            .background(isOn ? Color.brandOrange.opacity(0.16) : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(isOn ? Color.brandOrange : Color.primary.opacity(0.08), lineWidth: isOn ? 1.5 : 1))
                            .foregroundStyle(isOn ? Color.brandOrange : Color.primary)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(isOn ? [.isButton, .isSelected] : [.isButton]).accessibilityLabel("Tag group \(group.title)")
                }
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(currentGroup.tags.map { $0.rawValue }, id: \.self) { t in
                    let isOn = editedTags.contains(t)
                    let isSuggested = !isOn && suggested.contains { $0.caseInsensitiveCompare(t) == .orderedSame }
                    let disabled = !isOn && atMaxTags
                    Button { toggleTag(t) } label: {
                        VStack(spacing: 1) {
                            HStack(spacing: 4) { if isOn { Image(systemName: "checkmark").font(.callout.weight(.bold)) }; Text(t) }
                                .font(.callout.weight(isOn ? .bold : .regular))
                            if isSuggested { Text("Suggested").font(.caption2.weight(.semibold)).foregroundStyle(Color.brandOrange) }
                        }
                        .frame(maxWidth: .infinity).frame(minHeight: 44)
                        .background(isOn ? Color.brandOrange : Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(
                            RoundedRectangle(cornerRadius: 10).strokeBorder(Color.brandOrange, style: StrokeStyle(lineWidth: 1.5, dash: [4]))
                                .opacity(isSuggested ? 1 : 0)
                        )
                        .foregroundStyle(isOn ? Color.white : Color.primary)
                        .opacity(disabled ? 0.45 : 1)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).disabled(disabled).accessibilityLabel("Tag \(t), \(isOn ? "selected" : isSuggested ? "suggested" : "not selected")")
                }
            }
            if atMaxTags { Text("Max \(TagTaxonomy.maxTagsPerTone) — remove one to add another.").font(.caption).foregroundStyle(Color.brandOrange) }
            if !suggested.isEmpty && editedTags != Array(suggested.prefix(TagTaxonomy.maxTagsPerTone)) { Text("Suggested from name/category.").font(.caption).foregroundStyle(.secondary) }
            HStack(spacing: 8) {
                Text("Selected — Tags \(editedTags.count) / \(TagTaxonomy.maxTagsPerTone)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                if editedTags.isEmpty { Text("No tag yet — pick from above.").font(.callout).foregroundStyle(.secondary) }
                ForEach(editedTags, id: \.self) { t in
                    Button { toggleTag(t) } label: {
                        HStack(spacing: 5) { Text(t); Image(systemName: "xmark").font(.caption2.weight(.bold)) }
                            .font(.callout).lineLimit(1).fixedSize()
                            .padding(.horizontal, 10).frame(minHeight: 32)
                            .background(Color.brandOrange.opacity(0.16), in: Capsule())
                            .foregroundStyle(Color.brandOrange)
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel("Remove tag \(t)")
                }
                Spacer()
                Button { showingCustomTag.toggle() } label: { Text(showingCustomTag ? "× Close" : "+ Custom").font(.callout.weight(.semibold)).padding(.horizontal, 10).frame(minHeight: 32).background(Color.primary.opacity(0.08), in: Capsule()).foregroundStyle(.primary).contentShape(Rectangle()) }.buttonStyle(.plain)
            }
            if showingCustomTag {
                HStack(spacing: 8) { TextField("Custom tag…", text: $newTagText).textFieldStyle(.roundedBorder).frame(width: 200).onSubmit { addTag() }; Button("Add tag") { addTag() }.buttonStyle(.bordered) }
            }
        }
    }
    private var checksRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("QUICK CHECK — CLICK WHAT YOU DID (OPTIONAL)").font(.caption.weight(.bold)).foregroundStyle(.secondary)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 8)], spacing: 8) {
                ForEach(Self.checks, id: \.id) { check in
                    let isOn = passedChecks.contains(check.id)
                    Button { if isOn { passedChecks.remove(check.id) } else { passedChecks.insert(check.id) } } label: { HStack(spacing: 5) { Image(systemName: isOn ? "checkmark.square.fill" : "square").font(.callout); Text(check.label).lineLimit(1) }.font(.callout).padding(.horizontal, 12).frame(minHeight: 44).background(isOn ? Color.green.opacity(0.16) : Color.primary.opacity(0.06), in: Capsule()).foregroundStyle(Color.primary).contentShape(Rectangle()) }.buttonStyle(.plain)
                }
            }
            Text("Checks are a reminder, not a gate. Confirm works even if you skip them.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func decideRow(ref: ToneReference, item: ImportedLiveset) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Note — e.g. Too boomy on bridge pickup, revisit with less bass", text: $note).textFieldStyle(.roundedBorder)
            HStack(spacing: 10) {
                Button("← Previous") { goPrevious() }.buttonStyle(.bordered).font(.callout.weight(.semibold)).frame(minHeight: 44).disabled(queue.firstIndex(of: ref) == 0)
                Button("Skip for later") { saveCurrent(status: .skipped) }.buttonStyle(.bordered).font(.callout.weight(.semibold)).frame(minHeight: 44)
                Button("Needs work") { saveCurrent(status: .needsWork) }.buttonStyle(.bordered).tint(.orange).font(.callout.weight(.semibold)).frame(minHeight: 44)
                Spacer()
                Text("Note saves only when you Confirm, Needs work, or Skip.").font(.caption).foregroundStyle(.secondary).lineLimit(2).frame(maxWidth: 220, alignment: .trailing)
            }
        }
    }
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
                ForEach(Array(upNext.enumerated()), id: \.offset) { i, ref in if let item = library.source(for: ref) { Button { selectTone(ref) } label: { HStack(spacing: 6) { Text("\(i + 1).").font(.caption).foregroundStyle(.secondary); VStack(alignment: .leading, spacing: 1) { Text(library.toneDisplayName(for: item, index: ref.index)).lineLimit(1); Text("\(library.displayName(for: item)) · Tone \(ref.index + 1) of \(item.toneNames.count)").font(.caption).foregroundStyle(.secondary).lineLimit(1) }; Spacer(); statusDot(for: ref) }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8)) } }
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("Just verified").font(.headline)
                if justDone.isEmpty { Text("Nothing verified yet.").font(.callout).foregroundStyle(.secondary) }
                ForEach(justDone, id: \.self) { ref in if let item = library.source(for: ref) { Button { selectTone(ref) } label: { HStack { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green); Text(library.toneDisplayName(for: item, index: ref.index)).lineLimit(1); Spacer() }.padding(10).contentShape(Rectangle()) }.buttonStyle(.plain).background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8)) } }
            }
            Text("Tip: ⌘⏎ confirms. Click the tone name to rename.").font(.caption).foregroundStyle(.secondary)
        }.frame(width: 260, alignment: .topLeading)
    }
    private func statusDot(for ref: ToneReference) -> some View { let st = status(of: ref); let c: Color = { switch st { case .verified: return .green; case .needsWork: return .orange; case .skipped: return .gray; case nil: return .brandOrange } }(); return Circle().fill(c).frame(width: 7, height: 7) }
    private func addTag() { let t = newTagText.trimmingCharacters(in: .whitespacesAndNewlines); guard !t.isEmpty, !editedTags.contains(where: { $0.lowercased() == t.lowercased() }) else { newTagText = ""; return }; editedTags.append(t); newTagText = ""; showingCustomTag = false }
}
