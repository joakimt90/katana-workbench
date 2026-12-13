import Foundation
import CryptoKit
import XCTest
@testable import KatanaWorkbench

final class LibraryTests: XCTestCase {
    @MainActor
    func testPatch1AuditResultsPersistByPayloadHashAndLegacyIndexesStillDecode() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = LibraryStore(folder: folder)
        let record = Patch1AuditRecord(payloadHash: String(repeating: "a", count: 64),
            representativeTone: "Metal test", status: .notRetained,
            details: "Amp did not retain Patch_1 byte 87.", testedAt: Date(timeIntervalSince1970: 1_800_000_000),
            auditVersion: ToneFileAudit.patch1AuditVersion)
        store.recordPatch1Audit([record])
        let fullRecord = FullToneAuditRecord(payloadHash: String(repeating: "c", count: 64),
            representativeTone: "Converted test", status: .rejected,
            details: "Amp did not retain Patch_1.", testedAt: Date(timeIntervalSince1970: 1_800_000_010),
            auditVersion: ToneFileAudit.fullToneAuditVersion)
        store.recordFullToneAudit([fullRecord])

        let reopened = LibraryStore(folder: folder)
        XCTAssertEqual(reopened.patch1AuditRecords[record.payloadHash], record)
        XCTAssertEqual(reopened.fullToneAuditRecords[fullRecord.payloadHash], fullRecord)
        let priorRecord = Patch1AuditRecord(payloadHash: String(repeating: "b", count: 64),
            representativeTone: "Old result", status: .notRetained, details: "Old comparison", testedAt: Date(), auditVersion: nil)
        let priorData = try JSONEncoder().encode(priorRecord)
        XCTAssertNil(try JSONDecoder().decode(Patch1AuditRecord.self, from: priorData).auditVersion)
        let legacy = try JSONDecoder().decode(LibraryIndex.self, from: Data(#"{"livesets":[]}"#.utf8))
        XCTAssertTrue(legacy.patch1AuditRecords.isEmpty)
        XCTAssertTrue(legacy.fullToneAuditRecords.isEmpty)
        XCTAssertTrue(legacy.shownFailedToneIDs.isEmpty)
    }

    func testFolderBatchValidatesAllTonesAndPreservesOriginals() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let toneFolder = folder.appendingPathComponent("Tone_files")
        try FileManager.default.createDirectory(at: toneFolder, withIntermediateDirectories: true)
        var params: [String: [String]] = [:]
        for (name, _, sizes) in KatanaProtocol.specifications {
            params["UserPatch%" + name] = Array(repeating: "00", count: sizes.last!)
        }
        params["UserPatch%PatchName"] = Array("BATCH METAL     ".utf8).map { String(format: "%02X", $0) }
        let valid = try JSONSerialization.data(withJSONObject: ["device": "KATANA MkII", "data": [[["paramSet": params]]]])
        let source = toneFolder.appendingPathComponent("metal.tsl")
        try valid.write(to: source)
        try valid.write(to: toneFolder.appendingPathComponent("duplicate.tsl"))
        let other = Data("{\"device\":\"KATANA Gen3\",\"data\":[]}".utf8)
        try other.write(to: toneFolder.appendingPathComponent("gen3.tsl"))
        var broken = params
        broken["UserPatch%Patch_0"]![0] = "FF"
        let mixed = try JSONSerialization.data(withJSONObject: ["device": "KATANA MkII", "data": [[["paramSet": params], ["paramSet": broken]]]])
        try mixed.write(to: toneFolder.appendingPathComponent("broken-second-tone.tsl"))
        try valid.write(to: toneFolder.appendingPathComponent("ignore.txt"))
        let store = await LibraryStore(folder: folder.appendingPathComponent("library"))
        await store.importFolder(toneFolder)
        let items = await store.livesets
        let report = await store.folderImportReport
        XCTAssertEqual(items.count, 1)
        XCTAssertTrue(report?.contains("1 added · 1 already in library · 2 skipped") == true)
        XCTAssertTrue(report?.contains("gen3.tsl") == true)
        XCTAssertTrue(report?.contains("broken-second-tone.tsl") == true)
        let importedURL = await store.originalURL(for: try XCTUnwrap(items.first))
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(importedURL)), valid)
        XCTAssertEqual(try Data(contentsOf: source), valid)
        await store.importFolder(toneFolder)
        let repeatReport = await store.folderImportReport
        XCTAssertTrue(repeatReport?.contains("0 added · 2 already in library · 2 skipped") == true)
        let reopened = await LibraryStore(folder: folder.appendingPathComponent("library"))
        let restored = await reopened.livesets
        XCTAssertEqual(restored, items)
    }

    func testAutoImportProjectPresetsAddsOnceAndStaysQuietOnRepeat() async throws {
        // autoImportProjectPresets(from:) is the testable entry point; the no-arg form used on
        // launch reads from LibraryStore.projectPresetsFolder (the real project folder, which
        // tests must never touch). The dedupe-by-sha logic it reuses is pinned by
        // testFolderBatchValidatesAllTonesAndPreservesOriginals above.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let presets = folder.appendingPathComponent("mk2")
        try FileManager.default.createDirectory(at: presets, withIntermediateDirectories: true)
        var params: [String: [String]] = [:]
        for (name, _, sizes) in KatanaProtocol.specifications {
            params["UserPatch%" + name] = Array(repeating: "00", count: sizes.last!)
        }
        params["UserPatch%PatchName"] = Array("AUTO PRESET     ".utf8).map { String(format: "%02X", $0) }
        let valid = try JSONSerialization.data(withJSONObject: ["device": "KATANA MkII", "data": [[["paramSet": params]]]])
        try valid.write(to: presets.appendingPathComponent("auto.tsl"))
        let store = await LibraryStore(folder: folder.appendingPathComponent("library"))
        await store.autoImportProjectPresets(from: presets)
        let items = await store.livesets
        let report = await store.folderImportReport
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(report, "1 new tones from project presets · 0 already in library")
        // Second launch: no new files → nothing added, and folderImportReport stays untouched.
        await store.autoImportProjectPresets(from: presets)
        let repeatCount = await store.livesets.count
        let repeatReport = await store.folderImportReport
        XCTAssertEqual(repeatCount, 1)
        XCTAssertEqual(repeatReport, report)
        // Missing presets folder must be silent, not an error.
        await store.autoImportProjectPresets(from: folder.appendingPathComponent("absent"))
        let silentError = await store.errorMessage
        XCTAssertNil(silentError)
    }

    func testCategorySuggestionsDoNotClassifyMixedLivesetsByFilename() {
        let mixed = ImportedLiveset(id: "mixed", filename: "Metal and Fuzz.tsl", device: "KATANA MkII",
                                    toneNames: ["CLEAN", "Oct Fuzz", "Mystery", "Shimmer Delay"], importedAt: Date())
        XCTAssertEqual(mixed.toneNames.indices.map { ToneCategory.suggested(for: mixed, index: $0) },
                       [.clean, .octave, .uncategorized, .delay])
        let octaveSet = ImportedLiveset(id: "octave", filename: "octavefuzznumbertwo.tsl", device: "KATANA MkII",
                                         toneNames: ["royal blud", "royal blud 2"], importedAt: Date())
        XCTAssertEqual(ToneCategory.suggested(for: octaveSet, index: 0), .octave)
    }

    @MainActor
    func testReviewValidatesBeforeSavingAndReopensTogether() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Original.tsl")
        let bytes = Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#.utf8)
        try bytes.write(to: source)
        let destination = folder.appendingPathComponent("library")
        let store = LibraryStore(folder: destination)
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let ref = ToneReference(livesetID: item.id, index: 0)
        var review = WorkbenchRecord(status: .needsWork, updatedAt: Date(), note: "  ", passedChecks: [],
                                     nameAtVerification: "Renamed", tagsAtVerification: ["Delay", "Fuzz"])
        XCTAssertFalse(store.saveReview(review, for: ref))
        let unchanged = LibraryStore(folder: destination)
        XCTAssertEqual(unchanged.toneDisplayName(for: item, index: 0), item.toneNames[0])
        XCTAssertNil(unchanged.workbenchRecord(for: ref))
        review.note = "Check level"
        XCTAssertTrue(store.saveReview(review, for: ref))
        let reopened = LibraryStore(folder: destination)
        XCTAssertEqual(reopened.toneDisplayName(for: item, index: 0), "Renamed")
        XCTAssertEqual(reopened.effects(for: item, index: 0), ["Delay", "Fuzz"])
        XCTAssertEqual(reopened.workbenchRecord(for: ref)?.note, review.note)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    @MainActor
    func testHiddenTonesAndLivesetsSurviveRescanAndCanBeRestored() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Original.tsl")
        let bytes = Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#.utf8)
        try bytes.write(to: source)
        let destination = folder.appendingPathComponent("library")
        let store = LibraryStore(folder: destination)
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let hiddenTone = item.toneID(at: 0)
        store.toggleFavorite(hiddenTone)
        XCTAssertTrue(store.setToneHidden(hiddenTone, hidden: true))
        XCTAssertEqual(store.sortedTones().count, 1)
        XCTAssertNil(store.source(for: ToneReference(livesetID: item.id, index: 0)))
        let collectionID = UUID()
        let hiddenReference = ToneReference(livesetID: item.id, index: 0)
        XCTAssertTrue(store.saveCollection(id: collectionID, name: "Hidden tone collection", tones: [hiddenReference]))
        XCTAssertTrue(store.setLivesetHidden(item.id, hidden: true))
        XCTAssertTrue(store.sortedLivesets().isEmpty)
        store.importFiles([source])

        let reopened = LibraryStore(folder: destination)
        XCTAssertTrue(reopened.sortedTones().isEmpty)
        XCTAssertTrue(reopened.hiddenToneIDs.contains(hiddenTone))
        XCTAssertTrue(reopened.favoriteIDs.contains(hiddenTone))
        XCTAssertTrue(reopened.saveCollection(id: collectionID, name: "Renamed collection", tones: [hiddenReference]))
        XCTAssertEqual(reopened.collections.first(where: { $0.id == collectionID })?.tones, [hiddenReference])
        XCTAssertEqual(try Data(contentsOf: source), bytes)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(reopened.originalURL(for: item))), bytes)
        XCTAssertTrue(reopened.setLivesetHidden(item.id, hidden: false))
        XCTAssertEqual(reopened.sortedTones().count, 1)
        XCTAssertTrue(reopened.setToneHidden(hiddenTone, hidden: false))
        XCTAssertEqual(LibraryStore(folder: destination).sortedTones().count, 2)
    }

    @MainActor
    func testBulkHidingFailedTonesIsAtomicAndRestorable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Failed drafts.tsl")
        let bytes = Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#.utf8)
        try bytes.write(to: source)
        let store = LibraryStore(folder: folder.appendingPathComponent("library"))
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let failedIDs = Set(item.toneNames.indices.map { item.toneID(at: $0) })

        XCTAssertTrue(store.setTonesHidden(failedIDs, hidden: true))
        XCTAssertTrue(store.sortedTones().isEmpty)
        let reopened = LibraryStore(folder: folder.appendingPathComponent("library"))
        XCTAssertEqual(reopened.hiddenToneIDs.intersection(failedIDs), failedIDs)
        XCTAssertTrue(reopened.setTonesHidden(failedIDs, hidden: false))
        let restored = LibraryStore(folder: folder.appendingPathComponent("library"))
        XCTAssertEqual(restored.sortedTones().count, 2)
        XCTAssertEqual(restored.shownFailedToneIDs.intersection(failedIDs), failedIDs)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    @MainActor
    func testFailedImportHasSeparateHideAndRetryHistory() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("broken.tsl")
        try Data("{}".utf8).write(to: source)
        let destination = folder.appendingPathComponent("library")
        let store = LibraryStore(folder: destination)
        store.importFiles([source])
        let failed = try XCTUnwrap(store.failedImports.first)
        XCTAssertEqual(failed.filename, "broken.tsl")
        XCTAssertFalse(failed.message.isEmpty)
        XCTAssertTrue(store.setFailedImportHidden(failed.id, hidden: true))
        let reopened = LibraryStore(folder: destination)
        XCTAssertTrue(reopened.failedImports.first?.hidden == true)

        let valid = Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}}]]}"#.utf8)
        try valid.write(to: source, options: .atomic)
        reopened.retryFailedImport(failed.id)
        XCTAssertTrue(reopened.failedImports.isEmpty)
        XCTAssertEqual(reopened.livesets.count, 1)
        XCTAssertEqual(try Data(contentsOf: source), valid)
    }

    @MainActor
    func testLibraryOrganizationPersistsWithoutChangingToneIdentityOrOriginals() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Original.tsl")
        let bytes = Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#.utf8)
        try bytes.write(to: source)

        let destination = folder.appendingPathComponent("library")
        let store = LibraryStore(folder: destination)
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let first = ToneReference(livesetID: item.id, index: 0)
        let second = ToneReference(livesetID: item.id, index: 1)
        let invalid = ToneReference(livesetID: item.id, index: 2)
        let id = UUID()
        XCTAssertTrue(store.rename(item, to: "  Short title  "))
        XCTAssertFalse(store.saveCollection(id: id, name: "Invalid", tones: [invalid]))
        XCTAssertFalse(store.saveCollection(id: id, name: "Duplicate", tones: [first, first]))
        XCTAssertTrue(store.saveCollection(id: id, name: "Practice", tones: [second, first]))
        XCTAssertTrue(store.setCategories([first: .clean, second: .ambient]))
        XCTAssertTrue(store.setCategories([second: .fuzz], onlyUnset: true))
        store.toggleFavorite(item.toneID(at: 1))
        store.importFiles([source])

        let reopened = LibraryStore(folder: destination)
        let restored = try XCTUnwrap(reopened.livesets.first)
        XCTAssertEqual(reopened.livesets.count, 1)
        XCTAssertEqual(restored.filename, "Original.tsl")
        XCTAssertEqual(reopened.displayName(for: restored), "Short title")
        XCTAssertEqual(reopened.collections, [ToneCollection(id: id, name: "Practice", tones: [second, first])])
        XCTAssertEqual(reopened.source(for: second)?.toneNames[1], "B")
        XCTAssertEqual(reopened.category(for: restored, index: 1), .ambient)
        XCTAssertEqual(reopened.suggestedCategories[restored.toneID(at: 1)], .reverb)
        XCTAssertTrue(reopened.confirmClassification(for: second))
        XCTAssertEqual(reopened.category(for: restored, index: 1), .reverb)
        XCTAssertEqual(reopened.tags(for: restored, index: 1), ["Ambient"])
        XCTAssertTrue(reopened.setTags(["Doom", "doom", " Shoegaze "], for: second))
        XCTAssertEqual(LibraryStore(folder: destination).tags(for: restored, index: 1), ["Doom", "Shoegaze"])
        XCTAssertTrue(reopened.favoriteIDs.contains(restored.toneID(at: 1)))
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(reopened.originalURL(for: restored))), bytes)
        XCTAssertTrue(reopened.removeCollection(id: id))
        XCTAssertTrue(LibraryStore(folder: destination).collections.isEmpty)
        XCTAssertEqual(try Data(contentsOf: source), bytes)
    }

    func testImportPersistsAndExportsExactBytes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("sample.tsl")
        let bytes = Data(#"{"formatRev":"0002","device":"KATANA MkII","name":"Sample Set","data":[[{"memo":"","paramSet":{"UserPatch%PatchName":["43","6C","65","61","6E","00"]}},{"memo":"","paramSet":{"UserPatch%PatchName":["4C","65","61","64","00"]}}]]}"#.utf8)
        try bytes.write(to: source)

        let store = await LibraryStore(folder: folder.appendingPathComponent("library"))
        await store.importFiles([source, source])
        let items = await store.livesets
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.toneNames, ["Clean", "Lead"])

        let reopened = await LibraryStore(folder: folder.appendingPathComponent("library"))
        let restored = await reopened.livesets
        XCTAssertEqual(restored, items)
        let stored = await reopened.originalURL(for: try XCTUnwrap(restored.first))
        let storedURL = try XCTUnwrap(stored)
        XCTAssertEqual(try Data(contentsOf: storedURL), bytes)
        let transfer = try await reopened.transferURL(for: try XCTUnwrap(restored.first))
        XCTAssertEqual(transfer.lastPathComponent, "sample.tsl")
        XCTAssertEqual(try Data(contentsOf: transfer), bytes)
        let output = folder.appendingPathComponent("exported.tsl")
        await reopened.export(try XCTUnwrap(restored.first), to: output)
        XCTAssertEqual(try Data(contentsOf: output), bytes)
        try FileManager.default.removeItem(at: storedURL)
        let missing = await reopened.originalURL(for: try XCTUnwrap(restored.first))
        XCTAssertNil(missing)
        await reopened.importFiles([source])
        let repaired = await reopened.originalURL(for: try XCTUnwrap(restored.first))
        XCTAssertEqual(repaired, storedURL)
        XCTAssertEqual(try Data(contentsOf: storedURL), bytes)
        let repairedItems = await reopened.livesets
        XCTAssertEqual(repairedItems.count, 1)
    }

    func testRejectsOtherDevicesBeforeReadingTheirPatchFormat() throws {
        for device in ["KATANA Gen3", "GT"] {
            let bytes = try JSONSerialization.data(withJSONObject: ["device": device, "data": [["paramSet": ["PATCH%COM": ["41"]]]]])
            XCTAssertThrowsError(try TSLInspector.inspect(bytes)) { error in
                guard case TSLInspectionError.unsupportedDevice(let actual) = error else {
                    return XCTFail("Expected unsupported device, received \(error)")
                }
                XCTAssertEqual(actual, device)
            }
        }
    }

    func testIdentityDistinguishesMkIITargetFromOtherMessages() {
        let reply: [UInt8] = [0xF0, 0x7E, 0x00, 0x06, 0x02, 0x41, 0x33, 0x03, 0x00, 0x00, 0x05, 0x00, 0x00, 0x00, 0xF7]
        XCTAssertEqual(AmpConnection.model(from: reply), "Katana-50 MkII")
        XCTAssertNil(AmpConnection.model(from: Array(reply.prefix(10))))
        var other = reply
        other[6] = 0x34
        XCTAssertNil(AmpConnection.model(from: other))
        other = reply
        other[10] = 0x7F
        XCTAssertNil(AmpConnection.model(from: other))
    }

    func testRejectsMalformedFile() throws {
        XCTAssertThrowsError(try TSLInspector.inspect(Data("{}".utf8)))
    }

    func testDiscoverExcludesImportedTitlesAcrossStyles() {
        let picks = CuratedSounds.availablePicks(importedFilenames: [
            " HIGH  GAIN TONES.TSL", "Orange Amps.tsl", "Tight and Dark.tsl"
        ])
        XCTAssertEqual(picks.count, 23)
        XCTAssertFalse(picks.contains { ["High Gain Tones", "Orange Amps", "Tight and Dark"].contains($0.title) })
        XCTAssertTrue(picks.contains { $0.title == "Classic Metal Tones" })
        XCTAssertEqual(CuratedSounds.matchingPick(filename: "Metal _m_.tsl")?.title, "Metal \\m/")
        XCTAssertNil(CuratedSounds.matchingPick(filename: "Different Metal Mix.tsl"))
    }

    func testCuratedShelfHasUniqueMkIISourcesAndUsefulSearch() {
        let picks = CuratedSounds.picks
        XCTAssertEqual(picks.count, 26)
        XCTAssertEqual(Set(picks.map(\.id)).count, picks.count)
        XCTAssertEqual(picks.filter { $0.style == .metal }.count, 10)
        XCTAssertEqual(picks.filter { $0.style == .fuzz }.count, 8)
        XCTAssertEqual(picks.filter { $0.style == .distortion }.count, 8)
        XCTAssertTrue(picks.allSatisfy { $0.sourceURL.host == "bosstoneexchange.com" })
        XCTAssertTrue(picks.allSatisfy { $0.sourceURL.path.hasPrefix("/liveset/") })
        XCTAssertTrue(picks.first { $0.title == "Doom/Stoner Rock" }?.matches("treble boost") == true)
        XCTAssertEqual(picks.filter { $0.demoURL != nil }.count, 10)
        XCTAssertTrue(picks.compactMap(\.demoURL).allSatisfy { $0.host == "youtu.be" })
    }

    func testFavoritesPersistAndLegacyIndexOpens() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"livesets":[]}"#.utf8).write(to: folder.appendingPathComponent("library.json"))

        let store = await LibraryStore(folder: folder)
        let initialFavorites = await store.favoriteIDs
        XCTAssertTrue(initialFavorites.isEmpty)
        let id = try XCTUnwrap(CuratedSounds.picks.first?.id)
        await store.toggleFavorite(id)
        let savedFavorites = await store.favoriteIDs
        XCTAssertTrue(savedFavorites.contains(id))

        let reopened = await LibraryStore(folder: folder)
        let restoredFavorites = await reopened.favoriteIDs
        XCTAssertTrue(restoredFavorites.contains(id))
        await reopened.toggleFavorite(id)
        let clearedFavorites = await reopened.favoriteIDs
        XCTAssertFalse(clearedFavorites.contains(id))
    }

    func testAttachedAudioPersistsWithoutChangingSource() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("example.wav")
        var wav = Data("RIFF".utf8)
        wav.append(contentsOf: [37, 0, 0, 0])
        wav.append(contentsOf: Data("WAVEfmt ".utf8))
        wav.append(contentsOf: [16, 0, 0, 0, 1, 0, 1, 0, 64, 31, 0, 0, 128, 62, 0, 0, 2, 0, 16, 0])
        wav.append(contentsOf: Data("data".utf8))
        wav.append(contentsOf: [1, 0, 0, 0, 0])
        try wav.write(to: source)
        let id = try XCTUnwrap(CuratedSounds.picks.first?.id)
        let libraryFolder = folder.appendingPathComponent("library")
        let store = await LibraryStore(folder: libraryFolder)
        await store.attachSample(source, to: id)
        let attachedURL = await store.sampleURL(for: id)
        let storedURL = try XCTUnwrap(attachedURL)
        XCTAssertEqual(try Data(contentsOf: storedURL), wav)
        let reopened = await LibraryStore(folder: libraryFolder)
        let reopenedURL = await reopened.sampleURL(for: id)
        XCTAssertEqual(reopenedURL, storedURL)
        await reopened.removeSample(for: id)
        let removedURL = await reopened.sampleURL(for: id)
        XCTAssertNil(removedURL)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storedURL.path))
        XCTAssertEqual(try Data(contentsOf: source), wav)
    }

    func testConnectionIssueNamesCauseAndNextStepForEveryAmpFailure() {
        let cases: [(String, ConnectionIssue)] = [
            ("No main KATANA MIDI port. Power on the amp and connect USB.", .unplugged),
            ("Multiple KATANA MIDI ports found. Connect one Katana at a time.", .multipleAmps),
            ("Direct loading is verified only for Katana-50 MkII.", .wrongModel),
            ("The Katana did not answer. Check USB and amp power; close other amp editors and retry.", .noAnswer),
            ("Amp read timed out at c000010. Check USB before retrying.", .noAnswer),
            ("Cannot open MIDI (123).", .midi),
            ("Transfer failed; the previous tone was restored and verified. The amp did not retain these blocks: Patch_0.", .loadFailed(restored: true)),
            ("Transfer failed and automatic restore could not be verified. Reconnect USB and use backup at /tmp/recovery.json.", .loadFailed(restored: false)),
            ("The amp did not retain these blocks: control.", .controlFailed(restored: true)),
            ("Control change failed, and its previous value could not be restored: The amp did not retain these blocks: control.", .controlFailed(restored: false)),
            ("Could not preserve channel volume. Nothing was loaded.", .refused),
            ("This tone is incomplete. No data was sent.", .refused),
            ("Something new.", .other)
        ]
        for (message, expected) in cases {
            XCTAssertEqual(ConnectionIssue(message: message), expected, message)
            XCTAssertTrue(expected.line.contains(" · "), expected.line)
        }
    }

    @MainActor
    func testConnectionNamesTheRestoreToneAndStaysAsleepUntilTheAmpAnswers() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let created = try XCTUnwrap(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 5, hour: 14, minute: 27)))
        let backups = [
            (folder.appendingPathComponent("temporary-1.json"), "5150", created.addingTimeInterval(-600)),
            (folder.appendingPathComponent("temporary-2.json"), "Modern Brown", created)
        ]
        for (url, name, date) in backups {
            try JSONEncoder().encode(KatanaBackup(createdAt: date, name: name, blocks: [])).write(to: url)
        }
        let preferences = try XCTUnwrap(UserDefaults(suiteName: UUID().uuidString))
        let connection = AmpConnection(backupFolder: folder, preferences: preferences)
        XCTAssertEqual(connection.restoreURL?.lastPathComponent, "temporary-2.json")
        XCTAssertEqual(connection.restoreName, "Modern Brown")
        XCTAssertEqual(connection.restoreDate?.timeIntervalSince1970 ?? 0, created.timeIntervalSince1970, accuracy: 0.001)
        XCTAssertEqual(try AmpConnection.backupSummary(at: backups[0].0).name, "5150")
        XCTAssertNil(connection.issue)
        XCTAssertNil(connection.notice)
        XCTAssertFalse(connection.canLoad)
        XCTAssertEqual(connection.stateLine, "Amp not checked")
        XCTAssertEqual(AmpConnection.backupStamp(created, now: created.addingTimeInterval(60)), "14:27")
        XCTAssertEqual(AmpConnection.backupStamp(created, now: created.addingTimeInterval(26 * 3600)), "5 Dec 14:27")
    }

    @MainActor
    func testOriginCatalogFillsRecoveredAndDraftByContentHashAndPersists() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let files: [(String, String)] = [
            ("z-original.tsl", #"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#),
            ("recovered.tsl", #"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["43"]}},{"paramSet":{"UserPatch%PatchName":["44"]}}]]}"#),
            ("draft.tsl", #"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["45"]}}]]}"#)
        ]
        for (name, json) in files {
            try Data(json.utf8).write(to: folder.appendingPathComponent(name))
        }
        func digest(_ json: String) -> String { SHA256.hash(data: Data(json.utf8)).map { String(format: "%02x", $0) }.joined() }
        let catalog = folder.appendingPathComponent("conversion-details.json")
        let entries: [[String: Any]] = [
            ["targetSHA256": digest(files[1].1), "kind": "recovered",
             "tones": [["name": "C", "notes": ["Appended defaults."]], ["name": "D", "notes": []]]],
            ["targetSHA256": digest(files[2].1), "kind": "waza-air", "tones": [["name": "E", "notes": ["Amp code mapped."]]]]
        ]
        try JSONSerialization.data(withJSONObject: entries).write(to: catalog)

        let destination = folder.appendingPathComponent("library")
        let store = LibraryStore(folder: destination, originCatalog: catalog)
        store.importFiles(files.map { folder.appendingPathComponent($0.0) })
        let byFile = Dictionary(uniqueKeysWithValues: store.livesets.map { ($0.filename, $0) })
        XCTAssertNil(byFile["z-original.tsl"]?.origin)
        XCTAssertEqual(byFile["recovered.tsl"]?.origin, .recovered)
        XCTAssertEqual(byFile["recovered.tsl"]?.originNote(at: 0), "Appended defaults.")
        XCTAssertNil(byFile["recovered.tsl"]?.originNote(at: 1))
        XCTAssertEqual(byFile["draft.tsl"]?.origin, .draft(from: "WAZA-AIR"))
        XCTAssertEqual(store.sortedLivesets().map(\.filename), ["z-original.tsl", "recovered.tsl", "draft.tsl"])
        XCTAssertEqual(store.sortedTones().map { store.source(for: $0)!.toneNames[$0.index] }, ["A", "B", "C", "D", "E"])

        let reopened = LibraryStore(folder: destination, originCatalog: nil)
        XCTAssertEqual(reopened.livesets, store.livesets)
        XCTAssertEqual(reopened.sortedLivesets().map(\.originRank), [0, 1, 2])

        let legacy = folder.appendingPathComponent("legacy")
        try FileManager.default.createDirectory(at: legacy, withIntermediateDirectories: true)
        let bytes = Data(#"{"livesets":[{"id":"old","filename":"Old.tsl","device":"KATANA MkII","toneNames":["Lead"],"importedAt":0}]}"#.utf8)
        try bytes.write(to: legacy.appendingPathComponent("library.json"))
        let old = LibraryStore(folder: legacy, originCatalog: catalog)
        XCTAssertEqual(old.livesets.first?.origin, nil)
        XCTAssertEqual(old.livesets.first?.toneNames, ["Lead"])
        XCTAssertEqual(try Data(contentsOf: legacy.appendingPathComponent("library.json")), bytes)
    }

    func testMetalIsItsOwnStoredCategoryAndOnlyDisplayTitlesChange() throws {
        XCTAssertTrue(ToneCategory.primaryCases.contains(.delay))
        XCTAssertEqual(ToneCategory(rawValue: "Reverb & Delay")?.title, "Ambient · review")
        XCTAssertEqual(ToneCategory(rawValue: "Octave & Pitch")?.title, "Octave")
        let stored = try JSONDecoder().decode([ToneCategory].self, from: Data(#"["Distortion","Reverb & Delay","Fuzz","Clean","Octave & Pitch","Metal"]"#.utf8))
        XCTAssertEqual(stored, [.distortion, .ambient, .fuzz, .clean, .octave, .metal])
        let item = ImportedLiveset(id: "x", filename: "High Gain Tones.tsl", device: "KATANA MkII",
                                   toneNames: ["METAL DRIVE", "5150", "Plexi Distortion", "High gain rock"], importedAt: Date())
        XCTAssertEqual(item.toneNames.indices.map { ToneCategory.suggested(for: item, index: $0) }, [.distortion, .distortion, .distortion, .distortion])
    }

    func testToneTagHas12ExpectedEffects() {
        XCTAssertEqual(ToneTag.allCases.count, 12)
        XCTAssertEqual(ToneTag.allCases.map(\.rawValue), ["Distortion", "Overdrive", "Fuzz", "Reverb", "Delay", "Chorus", "Phaser", "Flanger", "Tremolo", "Wah", "Compressor", "Octave"])
    }

    func testPlaybackHistoryPromotesReplaysAndEvictsOldest() {
        var history = PlaybackHistory()
        for number in 0...100 { history.record(String(number)) }
        history.record("12")
        XCTAssertEqual(Array(history.ids.prefix(3)), ["12", "100", "99"])
        XCTAssertEqual(Set(history.ids).count, 100)
        XCTAssertEqual(history.ids.count, 100)
        XCTAssertFalse(history.ids.contains("0"))
    }

    func testReleaseTickerUsesSemanticVersion() {
        XCTAssertEqual(Release.version, "1.5.0")
        XCTAssertEqual(Release.ticker, "v1.5.0")
        XCTAssertEqual(Release.windowTitle, "KatanaWorkbench v1.5.0")
        XCTAssertNotNil(Release.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression))
        XCTAssertEqual(LibraryStore.deviceTitle("gen3"), "Gen 3")
        XCTAssertEqual(LibraryStore.deviceTitle("waza-air"), "WAZA-AIR")
    }
}
