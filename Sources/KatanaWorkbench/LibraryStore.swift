import Foundation
import CryptoKit
import AppKit
import AVFoundation
import UniformTypeIdentifiers

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var livesets: [ImportedLiveset] = []
    @Published private(set) var favoriteIDs: Set<String> = []
    @Published private(set) var sampleFiles: [String: String] = [:]
    @Published private(set) var displayNames: [String: String] = [:]
    @Published private(set) var collections: [ToneCollection] = []
    @Published private(set) var toneCategories: [String: ToneCategory] = [:]
    @Published private(set) var toneTags: [String: [String]] = [:]
    @Published private(set) var suggestedCategories: [String: ToneCategory] = [:]
    @Published private(set) var suggestedTags: [String: [String]] = [:]
    @Published private(set) var hiddenLivesetIDs: Set<String> = []
    @Published private(set) var hiddenToneIDs: Set<String> = []
    @Published private(set) var shownFailedToneIDs: Set<String> = []
    @Published private(set) var failedImports: [FailedImport] = []
    @Published private(set) var patch1AuditRecords: [String: Patch1AuditRecord] = [:]
    @Published private(set) var fullToneAuditRecords: [String: FullToneAuditRecord] = [:]
    @Published private(set) var toneNameOverrides: [String: String] = [:]
    @Published private(set) var workbenchRecords: [String: WorkbenchRecord] = [:]
    @Published var errorMessage: String?
    @Published var folderImportReport: String?
    private let folder: URL
    private let originCatalog: URL?
    private var canWrite = true
    private var indexURL: URL { folder.appendingPathComponent("library.json") }
    static let defaultOriginCatalog = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/10_SYSTEMS/101_GUITAR/Tone_files/mkii-conversions/conversion-details.json")
    static let projectPresetsFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/10_SYSTEMS/20_PROJECTS/tools/katana-workbench/local-presets/mk2", isDirectory: true)
    init(folder: URL? = nil, originCatalog: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("KatanaWorkbench", isDirectory: true)
        self.originCatalog = originCatalog
        do {
            try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: indexURL.path) {
                let index = try JSONDecoder().decode(LibraryIndex.self, from: Data(contentsOf: indexURL))
                livesets = index.livesets
                favoriteIDs = index.favoriteIDs
                sampleFiles = index.sampleFiles
                displayNames = index.displayNames
                collections = index.collections
                toneCategories = index.toneCategories
                toneTags = index.toneTags
                suggestedCategories = index.suggestedCategories
                suggestedTags = index.suggestedTags
                for item in livesets {
                    for index in item.toneNames.indices {
                        let id = item.toneID(at: index)
                        guard let legacy = toneCategories[id], let fallback = legacy.legacySuggestion, suggestedCategories[id] == nil else { continue }
                        let fromPresetName = ToneCategory.suggested(for: item, index: index)
                        suggestedCategories[id] = fromPresetName == .uncategorized ? fallback : fromPresetName
                        suggestedTags[id] = [legacy == .metal ? "Metal" : "Ambient"]
                    }
                }
                hiddenLivesetIDs = index.hiddenLivesetIDs
                hiddenToneIDs = index.hiddenToneIDs
                shownFailedToneIDs = index.shownFailedToneIDs
                failedImports = index.failedImports
                patch1AuditRecords = index.patch1AuditRecords
                fullToneAuditRecords = index.fullToneAuditRecords
                toneNameOverrides = index.toneNameOverrides
                workbenchRecords = index.workbenchRecords
            }
        } catch {
            canWrite = false
            errorMessage = "Could not read library: \(error.localizedDescription)"
        }
        if canWrite { applyOrigins(from: originCatalog) }
    }
    func importFiles(_ urls: [URL]) {
        guard canWrite else { errorMessage = "Library index could not be read. Import is paused to protect the existing files."; return }
        var errors: [String] = []
        for url in urls {
            do { try importFile(url); clearFailure(for: url) } catch { recordFailure(for: url, error: error); errors.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        applyOrigins(from: originCatalog)
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }
    func importDownloads() {
        let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        importFolder(directory)
    }
    func importToneFolder() {
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/10_SYSTEMS/101_GUITAR/Tone_files", isDirectory: true)
        importFolder(directory)
    }
    func importFolder(_ directory: URL) {
        guard canWrite else { errorMessage = "Library index could not be read. Import is paused to protect the existing files."; return }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]).filter { $0.pathExtension.lowercased() == "tsl" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            var added = 0; var duplicates = 0; var skipped: [String] = []
            for file in files {
                do {
                    let bytes = try Data(contentsOf: file)
                    let inspection = try TSLInspector.inspect(bytes)
                    for tone in inspection.toneNames.indices { _ = try KatanaProtocol.blocks(from: bytes, tone: tone) }
                    if try storeLiveset(bytes, filename: file.lastPathComponent, inspected: inspection) { added += 1 } else { duplicates += 1 }
                    clearFailure(for: file)
                } catch { recordFailure(for: file, error: error); skipped.append("\(file.lastPathComponent): \(error.localizedDescription)") }
            }
            applyOrigins(from: originCatalog)
            folderImportReport = files.isEmpty ? "No .tsl files found in \(directory.path)." : "\(added) added · \(duplicates) already in library · \(skipped.count) skipped.\nOriginal files were preserved." + (skipped.isEmpty ? "" : "\n\nSkipped files:\n" + skipped.joined(separator: "\n"))
        } catch { errorMessage = "Could not read \(directory.path): \(error.localizedDescription)" }
    }
    /// Scans the project's local presets folder on launch and imports any new .tsl files.
    /// Mirrors importFolder's validation and dedupe-by-sha, but stays silent: no error message,
    /// no alert, and folderImportReport is only set when something was actually added.
    func autoImportProjectPresets() {
        autoImportProjectPresets(from: Self.projectPresetsFolder)
    }
    func autoImportProjectPresets(from directory: URL) {
        guard canWrite, FileManager.default.fileExists(atPath: directory.path) else { return }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]).filter { $0.pathExtension.lowercased() == "tsl" && (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }.sorted { $0.lastPathComponent < $1.lastPathComponent }
            var added = 0; var duplicates = 0; var skipped: [String] = []
            for file in files {
                do {
                    let bytes = try Data(contentsOf: file)
                    let inspection = try TSLInspector.inspect(bytes)
                    for tone in inspection.toneNames.indices { _ = try KatanaProtocol.blocks(from: bytes, tone: tone) }
                    if try storeLiveset(bytes, filename: file.lastPathComponent, inspected: inspection) { added += 1 } else { duplicates += 1 }
                    clearFailure(for: file)
                } catch { recordFailure(for: file, error: error); skipped.append("\(file.lastPathComponent): \(error.localizedDescription)") }
            }
            applyOrigins(from: originCatalog)
            if added > 0 { folderImportReport = "\(added) new tones from project presets · \(duplicates) already in library" + (skipped.isEmpty ? "" : "\n\nSkipped files:\n" + skipped.joined(separator: "\n")) }
        } catch { /* A launch-time scan must never block or alert on a folder we cannot read. */ }
    }
    @discardableResult
    private func importFile(_ url: URL) throws -> Bool {
        guard url.pathExtension.lowercased() == "tsl" else { throw TSLInspectionError.invalidFormat }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let bytes = try Data(contentsOf: url)
        return try storeLiveset(bytes, filename: url.lastPathComponent, inspected: TSLInspector.inspect(bytes))
    }
    private func storeLiveset(_ bytes: Data, filename: String, inspected: TSLInspection) throws -> Bool {
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let fileURL = folder.appendingPathComponent(digest + ".tsl")
        if livesets.contains(where: { $0.id == digest }) {
            if !FileManager.default.fileExists(atPath: fileURL.path) { try bytes.write(to: fileURL, options: .atomic) }
            return false
        }
        try bytes.write(to: fileURL, options: .atomic)
        let item = ImportedLiveset(id: digest, filename: filename, device: inspected.device, toneNames: inspected.toneNames, importedAt: Date())
        var updated = livesets; updated.insert(item, at: 0)
        do { try saveIndex(livesets: updated, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles); livesets = updated; return true } catch { try? FileManager.default.removeItem(at: fileURL); throw error }
    }
    func toggleFavorite(_ id: String) {
        guard canWrite else { errorMessage = "Library index could not be read. Favorites cannot be changed."; return }
        var updated = favoriteIDs
        if !updated.insert(id).inserted { updated.remove(id) }
        do { try saveIndex(livesets: livesets, favoriteIDs: updated, sampleFiles: sampleFiles); favoriteIDs = updated; errorMessage = nil } catch { errorMessage = "Could not save favorites: \(error.localizedDescription)" }
    }
    func displayName(for item: ImportedLiveset) -> String { displayNames[item.id] ?? (item.toneNames.count == 1 ? item.toneNames[0] : (item.filename as NSString).deletingPathExtension) }
    func source(for tone: ToneReference) -> ImportedLiveset? { livesets.first { $0.id == tone.livesetID && $0.toneNames.indices.contains(tone.index) && !isHidden($0, index: tone.index) } }
    func isHidden(_ item: ImportedLiveset, index: Int) -> Bool { hiddenLivesetIDs.contains(item.id) || hiddenToneIDs.contains(item.toneID(at: index)) }
    @discardableResult
    func setLivesetHidden(_ id: String, hidden: Bool) -> Bool {
        guard livesets.contains(where: { $0.id == id }) else { return false }
        var updated = hiddenLivesetIDs; if hidden { updated.insert(id) } else { updated.remove(id) }
        return saveVisibility(livesets: updated, tones: hiddenToneIDs)
    }
    @discardableResult
    func setToneHidden(_ id: String, hidden: Bool) -> Bool { setTonesHidden([id], hidden: hidden) }
    @discardableResult
    func setTonesHidden(_ ids: Set<String>, hidden: Bool) -> Bool {
        guard !ids.isEmpty, ids.allSatisfy({ id in livesets.contains(where: { item in item.toneNames.indices.contains { item.toneID(at: $0) == id } }) }) else { return false }
        var updated = hiddenToneIDs; if hidden { updated.formUnion(ids) } else { updated.subtract(ids) }
        var shownFailed = shownFailedToneIDs; if hidden { shownFailed.subtract(ids) } else { shownFailed.formUnion(ids) }
        return saveVisibility(livesets: hiddenLivesetIDs, tones: updated, shownFailed: shownFailed)
    }
    private func saveVisibility(livesets: Set<String>, tones: Set<String>, shownFailed: Set<String>? = nil) -> Bool {
        guard canWrite else { errorMessage = "The library could not be read. Changes were not saved."; return false }
        let updatedShownFailed = shownFailed ?? shownFailedToneIDs
        do {
            try saveIndex(livesets: self.livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, hiddenLivesets: livesets, hiddenTones: tones, shownFailedTones: updatedShownFailed)
            hiddenLivesetIDs = livesets; hiddenToneIDs = tones; shownFailedToneIDs = updatedShownFailed; errorMessage = nil; return true
        } catch { errorMessage = "Could not update hidden items: \(error.localizedDescription)"; return false }
    }
    @discardableResult
    func setFailedImportHidden(_ id: String, hidden: Bool) -> Bool {
        guard let index = failedImports.firstIndex(where: { $0.id == id }) else { return false }
        var updated = failedImports; updated[index].hidden = hidden; return saveFailures(updated)
    }
    func retryFailedImport(_ id: String) {
        guard let failure = failedImports.first(where: { $0.id == id }) else { return }
        importFiles([URL(fileURLWithPath: failure.id)])
    }
    private func recordFailure(for url: URL, error: Error) {
        var updated = failedImports
        let id = url.standardizedFileURL.path
        let hidden = updated.first(where: { $0.id == id })?.hidden ?? false
        updated.removeAll { $0.id == id }
        updated.insert(FailedImport(id: id, filename: url.lastPathComponent, message: error.localizedDescription, attemptedAt: Date(), hidden: hidden), at: 0)
        _ = saveFailures(updated)
    }
    private func clearFailure(for url: URL) {
        let id = url.standardizedFileURL.path
        guard failedImports.contains(where: { $0.id == id }) else { return }
        _ = saveFailures(failedImports.filter { $0.id != id })
    }
    private func saveFailures(_ failures: [FailedImport]) -> Bool {
        guard canWrite else { errorMessage = "The library could not be read. File errors were not saved."; return false }
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, importFailures: failures); failedImports = failures; return true } catch { errorMessage = "Could not save file errors: \(error.localizedDescription)"; return false }
    }
    func recordPatch1Audit(_ records: [Patch1AuditRecord]) {
        guard canWrite, !records.isEmpty else { return }
        var updated = patch1AuditRecords; for record in records { updated[record.payloadHash] = record }
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, patch1AuditRecords: updated); patch1AuditRecords = updated; errorMessage = nil } catch { errorMessage = "Could not save Patch_1 audit results: \(error.localizedDescription)" }
    }
    func recordFullToneAudit(_ records: [FullToneAuditRecord]) {
        guard canWrite, !records.isEmpty else { return }
        var updated = fullToneAuditRecords; for record in records { updated[record.payloadHash] = record }
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, fullToneAuditRecords: updated); fullToneAuditRecords = updated; errorMessage = nil } catch { errorMessage = "Could not save full-tone audit results: \(error.localizedDescription)" }
    }
    func sortedLivesets() -> [ImportedLiveset] {
        livesets.filter { !hiddenLivesetIDs.contains($0.id) }.sorted { $0.originRank != $1.originRank ? $0.originRank < $1.originRank : displayName(for: $0).localizedCaseInsensitiveCompare(displayName(for: $1)) == .orderedAscending }
    }
    func sortedTones() -> [ToneReference] {
        livesets.flatMap { item in item.toneNames.indices.filter { !isHidden(item, index: $0) }.map { (item, $0) } }.sorted { left, right in
            if left.0.originRank != right.0.originRank { return left.0.originRank < right.0.originRank }
            let byName = left.0.toneNames[left.1].localizedCaseInsensitiveCompare(right.0.toneNames[right.1])
            if byName != .orderedSame { return byName == .orderedAscending }
            let bySource = displayName(for: left.0).localizedCaseInsensitiveCompare(displayName(for: right.0))
            return bySource == .orderedSame ? (left.0.id, left.1) < (right.0.id, right.1) : bySource == .orderedAscending
        }.map { ToneReference(livesetID: $0.0.id, index: $0.1) }
    }
    nonisolated static func deviceTitle(_ kind: String) -> String {
        switch kind { case "gen3": return "Gen 3"; case "gt": return "GT"; default: return kind.uppercased() }
    }
    private func applyOrigins(from catalog: URL?) {
        guard let catalog, let entries = try? JSONDecoder().decode([OriginCatalogEntry].self, from: Data(contentsOf: catalog)) else { return }
        applyOrigins(entries)
    }
    private func applyOrigins(_ entries: [OriginCatalogEntry]) {
        guard canWrite else { return }
        var updated = livesets; var changed = false
        for entry in entries {
            guard let index = updated.firstIndex(where: { $0.id == entry.targetSHA256 }), updated[index].origin == nil else { continue }
            updated[index].origin = entry.kind == "recovered" ? .recovered : .draft(from: Self.deviceTitle(entry.kind))
            updated[index].originNotes = entry.tones.count == updated[index].toneNames.count ? entry.tones.map { $0.notes.joined(separator: " ") } : nil
            changed = true
        }
        guard changed else { return }
        do { try saveIndex(livesets: updated, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles); livesets = updated } catch { errorMessage = "Could not save tone origins: \(error.localizedDescription)" }
    }
    @discardableResult
    func rename(_ item: ImportedLiveset, to name: String) -> Bool {
        guard livesets.contains(where: { $0.id == item.id }) else { return false }
        var names = displayNames; let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines); names[item.id] = trimmed.isEmpty ? nil : trimmed
        return saveOrganization(names: names, collections: collections)
    }
    func saveCollection(id: UUID, name: String, tones: [ToneReference]) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !tones.isEmpty, Set(tones).count == tones.count, tones.allSatisfy({ tone in livesets.contains(where: { $0.id == tone.livesetID && $0.toneNames.indices.contains(tone.index) }) }) else { errorMessage = "Enter a collection name and choose valid, distinct tones."; return false }
        let collection = ToneCollection(id: id, name: trimmed, tones: tones)
        var updated = collections
        if let index = updated.firstIndex(where: { $0.id == id }) { updated[index] = collection } else { updated.append(collection) }
        return saveOrganization(names: displayNames, collections: updated)
    }
    @discardableResult
    func removeCollection(id: UUID) -> Bool { saveOrganization(names: displayNames, collections: collections.filter { $0.id != id }) }
    private func saveOrganization(names: [String: String], collections: [ToneCollection]) -> Bool {
        guard canWrite else { errorMessage = "The library could not be read. Changes were not saved."; return false }
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, names: names, savedCollections: collections); displayNames = names; self.collections = collections; return true } catch { errorMessage = "Could not save library organization: \(error.localizedDescription)"; return false }
    }
    func category(for item: ImportedLiveset, index: Int) -> ToneCategory { toneCategories[item.toneID(at: index)] ?? ToneCategory.suggested(for: item, index: index) }
    func tags(for item: ImportedLiveset, index: Int) -> [String] { TagTaxonomy.orderedEffects(toneTags[item.toneID(at: index)] ?? []) }
    /// Ranked effects used by the Workbench. Legacy entries with more than two effects remain readable until edited.
    func effects(for item: ImportedLiveset, index: Int) -> [String] { Array(tags(for: item, index: index).prefix(TagTaxonomy.maxEffectsPerTone)) }
    /// Suggestions for a tone: persisted suggestions if any, else derived from name/category. Capped at two effects.
    func suggestedTags(for item: ImportedLiveset, index: Int) -> [String] {
        let id = item.toneID(at: index)
        if let persisted = suggestedTags[id], !persisted.isEmpty { return Array(TagTaxonomy.orderedEffects(persisted).prefix(TagTaxonomy.maxEffectsPerTone)) }
        return TagTaxonomy.suggestedTags(name: toneDisplayName(for: item, index: index), category: category(for: item, index: index))
    }
    func hasExplicitCategory(for item: ImportedLiveset, index: Int) -> Bool { toneCategories[item.toneID(at: index)] != nil }
    // MARK: - Workbench (Slice 2 persistence)
    func toneDisplayName(for item: ImportedLiveset, index: Int) -> String { toneNameOverrides[item.toneID(at: index)] ?? item.toneNames[index] }
    @discardableResult
    func setToneName(_ name: String, for reference: ToneReference) -> Bool {
        guard let item = source(for: reference) else { return false }
        guard canWrite else { errorMessage = "The library could not be read. Changes were not saved."; return false }
        let id = item.toneID(at: reference.index)
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        var updated = toneNameOverrides
        if trimmed.isEmpty || trimmed == item.toneNames[reference.index] { updated.removeValue(forKey: id) } else { updated[id] = trimmed }
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, toneNameOverrides: updated); toneNameOverrides = updated; return true } catch { errorMessage = "Could not save tone name: \(error.localizedDescription)"; return false }
    }
    func workbenchRecord(for reference: ToneReference) -> WorkbenchRecord? {
        guard let item = source(for: reference) else { return nil }
        return workbenchRecords[item.toneID(at: reference.index)]
    }
    @discardableResult
    func saveReview(_ record: WorkbenchRecord, for reference: ToneReference) -> Bool {
        guard canWrite, let item = source(for: reference) else {
            errorMessage = "Cannot save this tone. Check the library."
            return false
        }
        if record.status == .needsWork && record.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = "Add a note before marking Needs work."
            return false
        }
        let id = item.toneID(at: reference.index)
        let effects = TagTaxonomy.orderedEffects(record.tagsAtVerification)
        guard effects.count <= TagTaxonomy.maxEffectsPerTone || effects == TagTaxonomy.orderedEffects(toneTags[id] ?? []) else {
            errorMessage = "Choose one primary effect and one optional secondary effect."
            return false
        }
        var names = toneNameOverrides
        var tags = toneTags
        var records = workbenchRecords
        names[id] = record.nameAtVerification == item.toneNames[reference.index] ? nil : record.nameAtVerification
        tags[id] = effects
        records[id] = record
        do {
            try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles,
                          tags: tags, toneNameOverrides: names, workbenchRecords: records)
            toneNameOverrides = names
            toneTags = tags
            workbenchRecords = records
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Could not save review: \(error.localizedDescription)"
            return false
        }
    }

    func setWorkbenchRecord(_ record: WorkbenchRecord, for reference: ToneReference) -> Bool {
        guard let item = source(for: reference) else { return false }
        guard canWrite else { errorMessage = "The library could not be read. Changes were not saved."; return false }
        var updated = workbenchRecords; updated[item.toneID(at: reference.index)] = record
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, workbenchRecords: updated); workbenchRecords = updated; return true } catch { errorMessage = "Could not save workbench progress: \(error.localizedDescription)"; return false }
    }
    @discardableResult
    func clearWorkbenchRecord(for reference: ToneReference) -> Bool {
        guard let item = source(for: reference) else { return false }
        guard canWrite else { errorMessage = "The library could not be read. Changes were not saved."; return false }
        var updated = workbenchRecords; updated.removeValue(forKey: item.toneID(at: reference.index))
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, workbenchRecords: updated); workbenchRecords = updated; return true } catch { errorMessage = "Could not save workbench progress: \(error.localizedDescription)"; return false }
    }
    @discardableResult
    func confirmClassification(for reference: ToneReference) -> Bool {
        guard let item = source(for: reference) else { return false }
        let id = item.toneID(at: reference.index)
        let category = suggestedCategories[id] ?? toneCategories[id]?.legacySuggestion ?? ToneCategory.suggested(for: item, index: reference.index)
        var categories = toneCategories; var tags = toneTags; categories[id] = category
        let legacyTag = toneCategories[id] == .metal ? ["Metal"] : toneCategories[id] == .ambient ? ["Ambient"] : []
        tags[id] = Array(Self.normalizedTags((tags[id] ?? []) + (suggestedTags[id] ?? legacyTag)).prefix(TagTaxonomy.maxEffectsPerTone))
        var categorySuggestions = suggestedCategories; var tagSuggestions = suggestedTags; categorySuggestions.removeValue(forKey: id); tagSuggestions.removeValue(forKey: id)
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, categories: categories, tags: tags, categorySuggestions: categorySuggestions, tagSuggestions: tagSuggestions); toneCategories = categories; toneTags = tags; suggestedCategories = categorySuggestions; suggestedTags = tagSuggestions; return true } catch { errorMessage = "Could not save tone classification: \(error.localizedDescription)"; return false }
    }
    @discardableResult
    func setTags(_ values: [String], for reference: ToneReference) -> Bool {
        return setEffects(values, for: reference)
    }
    @discardableResult
    func setEffects(_ values: [String], for reference: ToneReference) -> Bool {
        guard let item = source(for: reference) else { return false }
        guard canWrite else { errorMessage = "The library could not be read. Effects were not saved."; return false }
        let id = item.toneID(at: reference.index)
        let normalized = TagTaxonomy.orderedEffects(values)
        let stored = TagTaxonomy.orderedEffects(toneTags[id] ?? [])
        if normalized.count > TagTaxonomy.maxEffectsPerTone && normalized != stored {
            errorMessage = "Choose one primary effect and one optional secondary effect."
            return false
        }
        var updated = toneTags; updated[id] = normalized
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, tags: updated); toneTags = updated; return true } catch { errorMessage = "Could not save tone effects: \(error.localizedDescription)"; return false }
    }
    private static func normalizedTags(_ values: [String]) -> [String] {
        TagTaxonomy.canonicalizedTags(values)
    }
    @discardableResult
    func setCategories(_ changes: [ToneReference: ToneCategory], onlyUnset: Bool = false) -> Bool {
        guard canWrite else { errorMessage = "The library could not be read. Categories were not saved."; return false }
        var updated = toneCategories; var categorySuggestions = suggestedCategories; var tagSuggestions = suggestedTags
        for (reference, category) in changes {
            guard let item = source(for: reference) else { continue }
            let id = item.toneID(at: reference.index); if !onlyUnset || updated[id] == nil { updated[id] = category }; categorySuggestions.removeValue(forKey: id); tagSuggestions.removeValue(forKey: id)
        }
        guard updated != toneCategories || categorySuggestions != suggestedCategories || tagSuggestions != suggestedTags else { return true }
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, categories: updated, categorySuggestions: categorySuggestions, tagSuggestions: tagSuggestions); toneCategories = updated; suggestedCategories = categorySuggestions; suggestedTags = tagSuggestions; return true } catch { errorMessage = "Could not save tone categories: \(error.localizedDescription)"; return false }
    }
    private func saveIndex(livesets: [ImportedLiveset], favoriteIDs: Set<String>, sampleFiles: [String: String], names: [String: String]? = nil, savedCollections: [ToneCollection]? = nil, categories: [String: ToneCategory]? = nil, tags: [String: [String]]? = nil, categorySuggestions: [String: ToneCategory]? = nil, tagSuggestions: [String: [String]]? = nil, hiddenLivesets: Set<String>? = nil, hiddenTones: Set<String>? = nil, shownFailedTones: Set<String>? = nil, importFailures: [FailedImport]? = nil, patch1AuditRecords: [String: Patch1AuditRecord]? = nil, fullToneAuditRecords: [String: FullToneAuditRecord]? = nil, toneNameOverrides: [String: String]? = nil, workbenchRecords: [String: WorkbenchRecord]? = nil) throws {
        try JSONEncoder().encode(LibraryIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, displayNames: names ?? displayNames, collections: savedCollections ?? collections, toneCategories: categories ?? toneCategories, toneTags: tags ?? toneTags, suggestedCategories: categorySuggestions ?? suggestedCategories, suggestedTags: tagSuggestions ?? suggestedTags, hiddenLivesetIDs: hiddenLivesets ?? hiddenLivesetIDs, hiddenToneIDs: hiddenTones ?? hiddenToneIDs, shownFailedToneIDs: shownFailedTones ?? shownFailedToneIDs, failedImports: importFailures ?? failedImports, patch1AuditRecords: patch1AuditRecords ?? self.patch1AuditRecords, fullToneAuditRecords: fullToneAuditRecords ?? self.fullToneAuditRecords, toneNameOverrides: toneNameOverrides ?? self.toneNameOverrides, workbenchRecords: workbenchRecords ?? self.workbenchRecords)).write(to: indexURL, options: .atomic)
    }
    func sampleURL(for id: String) -> URL? {
        guard let filename = sampleFiles[id] else { return nil }
        let url = folder.appendingPathComponent("Samples", isDirectory: true).appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func attachSample(_ source: URL, to id: String) {
        guard canWrite, CuratedSounds.picks.contains(where: { $0.id == id }) else { errorMessage = "This sound cannot accept a sample."; return }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        do {
            _ = try AVAudioPlayer(contentsOf: source)
            let samplesFolder = folder.appendingPathComponent("Samples", isDirectory: true)
            try FileManager.default.createDirectory(at: samplesFolder, withIntermediateDirectories: true)
            let filename = UUID().uuidString + "." + source.pathExtension.lowercased()
            let target = samplesFolder.appendingPathComponent(filename)
            try FileManager.default.copyItem(at: source, to: target)
            var updated = sampleFiles; let previous = updated.updateValue(filename, forKey: id)
            do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: updated); sampleFiles = updated; errorMessage = nil; if let previous { try? FileManager.default.removeItem(at: samplesFolder.appendingPathComponent(previous)) } } catch { try? FileManager.default.removeItem(at: target); throw error }
        } catch { errorMessage = "Could not attach audio: \(error.localizedDescription)" }
    }
    func showSamplePanel(for id: String) {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.audio]; panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { attachSample(url, to: id) }
    }
    func removeSample(for id: String) {
        guard canWrite, let filename = sampleFiles[id] else { return }
        var updated = sampleFiles; updated.removeValue(forKey: id)
        do { try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: updated); sampleFiles = updated; let url = folder.appendingPathComponent("Samples", isDirectory: true).appendingPathComponent(filename); try FileManager.default.removeItem(at: url); errorMessage = nil } catch { errorMessage = "Could not finish removing attached audio: \(error.localizedDescription)" }
    }
    func originalURL(for item: ImportedLiveset) -> URL? {
        guard livesets.contains(where: { $0.id == item.id }) else { return nil }
        let url = folder.appendingPathComponent(item.id + ".tsl")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
    func transferURL(for item: ImportedLiveset) throws -> URL {
        guard canWrite, let source = originalURL(for: item) else { throw CocoaError(.fileReadNoSuchFile) }
        let name = URL(fileURLWithPath: item.filename).lastPathComponent
        let destination = folder.appendingPathComponent("Transfers").appendingPathComponent(item.id)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let target = destination.appendingPathComponent(name)
        try Data(contentsOf: source).write(to: target, options: .atomic)
        return target
    }
    func export(_ item: ImportedLiveset, to url: URL) {
        do { let source = folder.appendingPathComponent(item.id + ".tsl"); try Data(contentsOf: source).write(to: url, options: .atomic); errorMessage = nil } catch { errorMessage = "Could not export \(item.filename): \(error.localizedDescription)" }
    }
    func showImportPanel() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.init(filenameExtension: "tsl")!]; panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first; panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
        if panel.runModal() == .OK { importFiles(panel.urls) }
    }
    func showExportPanel(for item: ImportedLiveset) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.init(filenameExtension: "tsl")!]; panel.nameFieldStringValue = item.filename
        if panel.runModal() == .OK, let url = panel.url { export(item, to: url) }
    }
}
