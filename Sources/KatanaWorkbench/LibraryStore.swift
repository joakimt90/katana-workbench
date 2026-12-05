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
    @Published var errorMessage: String?
    @Published var folderImportReport: String?

    private let folder: URL
    private var canWrite = true
    private var indexURL: URL { folder.appendingPathComponent("library.json") }

    init(folder: URL? = nil) {
        self.folder = folder ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("KatanaWorkbench", isDirectory: true)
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
            }
        } catch {
            canWrite = false
            errorMessage = "Could not read library: \(error.localizedDescription)"
        }
    }

    func importFiles(_ urls: [URL]) {
        guard canWrite else {
            errorMessage = "Library index could not be read. Import is paused to protect the existing files."
            return
        }
        var errors: [String] = []
        for url in urls {
            do { try importFile(url) }
            catch { errors.append("\(url.lastPathComponent): \(error.localizedDescription)") }
        }
        errorMessage = errors.isEmpty ? nil : errors.joined(separator: "\n")
    }

    func importDownloads() {
        let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        importFolder(directory)
    }

    func importToneFolder() {
        let directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Desktop/10_SYSTEMS/101_GUITAR/Tone_files", isDirectory: true)
        importFolder(directory)
    }

    func importFolder(_ directory: URL) {
        guard canWrite else {
            errorMessage = "Library index could not be read. Import is paused to protect the existing files."
            return
        }
        do {
            let files = try FileManager.default.contentsOfDirectory(at: directory,
                includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles])
                .filter { $0.pathExtension.lowercased() == "tsl" &&
                    (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            var added = 0
            var duplicates = 0
            var skipped: [String] = []
            for file in files {
                do {
                    let bytes = try Data(contentsOf: file)
                    let inspection = try TSLInspector.inspect(bytes)
                    for tone in inspection.toneNames.indices {
                        _ = try KatanaProtocol.blocks(from: bytes, tone: tone)
                    }
                    if try storeLiveset(bytes, filename: file.lastPathComponent, inspected: inspection) {
                        added += 1
                    } else {
                        duplicates += 1
                    }
                } catch {
                    skipped.append("\(file.lastPathComponent): \(error.localizedDescription)")
                }
            }
            folderImportReport = files.isEmpty ? "No .tsl files found in \(directory.path)." :
                "\(added) added · \(duplicates) already in library · \(skipped.count) skipped.\nOriginal files were preserved." +
                (skipped.isEmpty ? "" : "\n\nSkipped files:\n" + skipped.joined(separator: "\n"))
        } catch {
            errorMessage = "Could not read \(directory.path): \(error.localizedDescription)"
        }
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
            if !FileManager.default.fileExists(atPath: fileURL.path) {
                try bytes.write(to: fileURL, options: .atomic)
            }
            return false
        }
        try bytes.write(to: fileURL, options: .atomic)
        let item = ImportedLiveset(id: digest, filename: filename, device: inspected.device, toneNames: inspected.toneNames, importedAt: Date())
        var updated = livesets
        updated.insert(item, at: 0)
        do {
            try saveIndex(livesets: updated, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles)
            livesets = updated
            return true
        } catch {
            try? FileManager.default.removeItem(at: fileURL)
            throw error
        }
    }

    func toggleFavorite(_ id: String) {
        guard canWrite else {
            errorMessage = "Library index could not be read. Favorites cannot be changed."
            return
        }
        var updated = favoriteIDs
        if !updated.insert(id).inserted { updated.remove(id) }
        do {
            try saveIndex(livesets: livesets, favoriteIDs: updated, sampleFiles: sampleFiles)
            favoriteIDs = updated
            errorMessage = nil
        } catch {
            errorMessage = "Could not save favorites: \(error.localizedDescription)"
        }
    }

    func displayName(for item: ImportedLiveset) -> String {
        displayNames[item.id] ?? (item.toneNames.count == 1 ? item.toneNames[0] :
            (item.filename as NSString).deletingPathExtension)
    }

    func source(for tone: ToneReference) -> ImportedLiveset? {
        livesets.first { $0.id == tone.livesetID && $0.toneNames.indices.contains(tone.index) }
    }

    @discardableResult
    func rename(_ item: ImportedLiveset, to name: String) -> Bool {
        guard livesets.contains(where: { $0.id == item.id }) else { return false }
        var names = displayNames
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        names[item.id] = trimmed.isEmpty ? nil : trimmed
        return saveOrganization(names: names, collections: collections)
    }

    func saveCollection(id: UUID, name: String, tones: [ToneReference]) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !tones.isEmpty, Set(tones).count == tones.count,
              tones.allSatisfy({ source(for: $0) != nil }) else {
            errorMessage = "Enter a collection name and choose valid, distinct tones."
            return false
        }
        let collection = ToneCollection(id: id, name: trimmed, tones: tones)
        var updated = collections
        if let index = updated.firstIndex(where: { $0.id == id }) {
            updated[index] = collection
        } else {
            updated.append(collection)
        }
        return saveOrganization(names: displayNames, collections: updated)
    }

    @discardableResult
    func removeCollection(id: UUID) -> Bool {
        saveOrganization(names: displayNames, collections: collections.filter { $0.id != id })
    }

    private func saveOrganization(names: [String: String], collections: [ToneCollection]) -> Bool {
        guard canWrite else {
            errorMessage = "The library could not be read. Changes were not saved."
            return false
        }
        do {
            try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles,
                          names: names, savedCollections: collections)
            displayNames = names
            self.collections = collections
            return true
        } catch {
            errorMessage = "Could not save library organization: \(error.localizedDescription)"
            return false
        }
    }

    func category(for item: ImportedLiveset, index: Int) -> ToneCategory {
        toneCategories[item.toneID(at: index)] ?? ToneCategory.suggested(for: item, index: index)
    }

    @discardableResult
    func setCategories(_ changes: [ToneReference: ToneCategory], onlyUnset: Bool = false) -> Bool {
        guard canWrite else {
            errorMessage = "The library could not be read. Categories were not saved."
            return false
        }
        var updated = toneCategories
        for (reference, category) in changes {
            guard let item = source(for: reference) else { continue }
            let id = item.toneID(at: reference.index)
            if !onlyUnset || updated[id] == nil { updated[id] = category }
        }
        guard updated != toneCategories else { return true }
        do {
            try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles, categories: updated)
            toneCategories = updated
            return true
        } catch {
            errorMessage = "Could not save tone categories: \(error.localizedDescription)"
            return false
        }
    }

    private func saveIndex(livesets: [ImportedLiveset], favoriteIDs: Set<String>, sampleFiles: [String: String],
                           names: [String: String]? = nil, savedCollections: [ToneCollection]? = nil,
                           categories: [String: ToneCategory]? = nil) throws {
        try JSONEncoder().encode(LibraryIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: sampleFiles,
            displayNames: names ?? displayNames, collections: savedCollections ?? collections,
            toneCategories: categories ?? toneCategories))
            .write(to: indexURL, options: .atomic)
    }

    func sampleURL(for id: String) -> URL? {
        guard let filename = sampleFiles[id] else { return nil }
        let url = folder.appendingPathComponent("Samples", isDirectory: true).appendingPathComponent(filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func attachSample(_ source: URL, to id: String) {
        guard canWrite, CuratedSounds.picks.contains(where: { $0.id == id }) else {
            errorMessage = "This sound cannot accept a sample."
            return
        }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        do {
            _ = try AVAudioPlayer(contentsOf: source)
            let samplesFolder = folder.appendingPathComponent("Samples", isDirectory: true)
            try FileManager.default.createDirectory(at: samplesFolder, withIntermediateDirectories: true)
            let filename = UUID().uuidString + "." + source.pathExtension.lowercased()
            let target = samplesFolder.appendingPathComponent(filename)
            try FileManager.default.copyItem(at: source, to: target)
            var updated = sampleFiles
            let previous = updated.updateValue(filename, forKey: id)
            do {
                try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: updated)
                sampleFiles = updated
                errorMessage = nil
                if let previous { try? FileManager.default.removeItem(at: samplesFolder.appendingPathComponent(previous)) }
            } catch {
                try? FileManager.default.removeItem(at: target)
                throw error
            }
        } catch {
            errorMessage = "Could not attach audio: \(error.localizedDescription)"
        }
    }

    func showSamplePanel(for id: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio]
        panel.canChooseDirectories = false
        if panel.runModal() == .OK, let url = panel.url { attachSample(url, to: id) }
    }

    func removeSample(for id: String) {
        guard canWrite, let filename = sampleFiles[id] else { return }
        var updated = sampleFiles
        updated.removeValue(forKey: id)
        do {
            try saveIndex(livesets: livesets, favoriteIDs: favoriteIDs, sampleFiles: updated)
            sampleFiles = updated
            let url = folder.appendingPathComponent("Samples", isDirectory: true).appendingPathComponent(filename)
            try FileManager.default.removeItem(at: url)
            errorMessage = nil
        } catch {
            errorMessage = "Could not finish removing attached audio: \(error.localizedDescription)"
        }
    }

    func originalURL(for item: ImportedLiveset) -> URL? {
        guard livesets.contains(where: { $0.id == item.id }) else { return nil }
        let url = folder.appendingPathComponent(item.id + ".tsl")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func transferURL(for item: ImportedLiveset) throws -> URL {
        guard canWrite, let source = originalURL(for: item) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let name = URL(fileURLWithPath: item.filename).lastPathComponent
        let destination = folder.appendingPathComponent("Transfers").appendingPathComponent(item.id)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let target = destination.appendingPathComponent(name)
        try Data(contentsOf: source).write(to: target, options: .atomic)
        return target
    }

    func export(_ item: ImportedLiveset, to url: URL) {
        do {
            let source = folder.appendingPathComponent(item.id + ".tsl")
            try Data(contentsOf: source).write(to: url, options: .atomic)
            errorMessage = nil
        } catch { errorMessage = "Could not export \(item.filename): \(error.localizedDescription)" }
    }

    func showImportPanel() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.init(filenameExtension: "tsl")!]
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        if panel.runModal() == .OK { importFiles(panel.urls) }
    }

    func showExportPanel(for item: ImportedLiveset) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.init(filenameExtension: "tsl")!]
        panel.nameFieldStringValue = item.filename
        if panel.runModal() == .OK, let url = panel.url { export(item, to: url) }
    }
}
