import Foundation
import CryptoKit
import AppKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var livesets: [ImportedLiveset] = []
    @Published private(set) var favoriteIDs: Set<String> = []
    @Published var errorMessage: String?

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

    private func importFile(_ url: URL) throws {
        guard url.pathExtension.lowercased() == "tsl" else { throw TSLInspectionError.invalidFormat }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let bytes = try Data(contentsOf: url)
        let inspected = try TSLInspector.inspect(bytes)
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard !livesets.contains(where: { $0.id == digest }) else { return }
        let fileURL = folder.appendingPathComponent(digest + ".tsl")
        try bytes.write(to: fileURL, options: .atomic)
        let item = ImportedLiveset(id: digest, filename: url.lastPathComponent, device: inspected.device, toneNames: inspected.toneNames, importedAt: Date())
        var updated = livesets
        updated.insert(item, at: 0)
        do {
            try saveIndex(livesets: updated, favoriteIDs: favoriteIDs)
            livesets = updated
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
            try saveIndex(livesets: livesets, favoriteIDs: updated)
            favoriteIDs = updated
            errorMessage = nil
        } catch {
            errorMessage = "Could not save favorites: \(error.localizedDescription)"
        }
    }

    private func saveIndex(livesets: [ImportedLiveset], favoriteIDs: Set<String>) throws {
        try JSONEncoder().encode(LibraryIndex(livesets: livesets, favoriteIDs: favoriteIDs))
            .write(to: indexURL, options: .atomic)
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
