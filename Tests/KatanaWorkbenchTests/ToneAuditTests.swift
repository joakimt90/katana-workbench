import Foundation
import XCTest
@testable import KatanaWorkbench

final class ToneAuditTests: XCTestCase {
    func testStaticAuditSeparatesDraftsAndGroupsExactPatch1Payloads() throws {
        let data = try liveset(names: ["Metal", "Clean"])
        let normal = ImportedLiveset(id: "normal", filename: "normal.tsl", device: "KATANA MkII",
            toneNames: ["Metal", "Clean"], importedAt: Date())
        let draft = ImportedLiveset(id: "draft", filename: "draft.tsl", device: "KATANA MkII",
            toneNames: ["Metal", "Clean"], importedAt: Date(), origin: .draft(from: "Gen3"))
        let failed = FailedImport(id: "/tmp/other.tsl", filename: "other.tsl", message: "Wrong device", attemptedAt: Date(), hidden: false)
        let report = ToneFileAudit.scan(livesets: [normal, draft], failedImports: [failed],
            bytesFor: { _ in data }, displayName: { $0.filename })

        XCTAssertEqual(report.entries.count, 4)
        XCTAssertEqual(report.acceptedCount, 2)
        XCTAssertEqual(report.draftCount, 2)
        XCTAssertEqual(report.blockedCount, 0)
        XCTAssertEqual(report.failedImports.count, 1)
        XCTAssertEqual(report.groups.count, 1)
        XCTAssertEqual(report.groups[0].tones.count, 4)
        XCTAssertEqual(report.fullToneGroups.count, 2)
        XCTAssertTrue(report.fullToneGroups.allSatisfy { $0.tones.count == 1 })
    }

    func testStaticAuditReportsShortFxBlockAsLengthError() throws {
        let data = try liveset(names: ["Too Short"], fx1Count: 221)
        let item = ImportedLiveset(id: "short", filename: "short.tsl", device: "KATANA MkII",
            toneNames: ["Too Short"], importedAt: Date())
        let report = ToneFileAudit.scan(livesets: [item], failedImports: [],
            bytesFor: { _ in data }, displayName: { _ in "Short" })
        guard case .blocked(let reason) = try XCTUnwrap(report.entries.first).status else {
            return XCTFail("Short Fx(1) should be blocked by the file check")
        }
        XCTAssertEqual(reason, "Fx(1) has 221 bytes; Katana MkII expects 225.")
        XCTAssertTrue(report.groups.isEmpty)
    }

    func testAmpPatchAuditRestoresToneAndVolumeForAcceptedAndRejectedPayloads() throws {
        let patch0 = KatanaBlock(key: "UserPatch%Patch_0", address: KatanaProtocol.temporary + 16,
            data: Array(repeating: 30, count: 72).enumerated().map { UInt8($0.element) })
        let originalVolume = patch0.data[KatanaProtocol.channelVolumeOffset]
        let patch1Address = KatanaProtocol.temporary + KatanaProtocol.address(0x0540)
        let originalPatch1 = KatanaBlock(key: "UserPatch%Patch_1", address: patch1Address,
            data: Array(repeating: 11, count: 91))
        var acceptedBytes = Array(repeating: UInt8(20), count: 91)
        acceptedBytes[3] = 21
        acceptedBytes[34] = 1
        let accepted = group("Accepted", acceptedBytes)
        var rejectedBytes = Array(repeating: UInt8(22), count: 91)
        rejectedBytes[5] = 23
        rejectedBytes[34] = 1
        let rejected = group("Rejected", rejectedBytes)
        let rejectedDeviceBlock = KatanaProtocol.adaptedFor50([rejected.block])[0]
        let wire = PatchAuditMemory(blocks: [patch0, originalPatch1], rejectedHashes: [ToneFileAudit.digest(rejectedDeviceBlock.data)])
        var progress: [Int] = []

        let records = try AmpConnection.applyPatch1Audit([accepted, rejected], original: [patch0, originalPatch1],
            wire: wire, backup: URL(fileURLWithPath: "/tmp/patch-audit-backup.json"),
            progress: { current, _ in progress.append(current) })

        XCTAssertEqual(records.map(\.status), [.retained, .notRetained])
        XCTAssertEqual(records.map(\.payloadHash), [accepted.payloadHash, rejected.payloadHash])
        XCTAssertTrue(wire.writes.contains { batch in
            batch.contains { $0.key == "UserPatch%Patch_1" && $0.data[34] == 0 }
        })
        XCTAssertEqual(wire.bytes(at: patch0.address + KatanaProtocol.channelVolumeOffset, count: 1), [originalVolume])
        XCTAssertEqual(wire.bytes(at: originalPatch1.address, count: 91), originalPatch1.data)
        XCTAssertEqual(progress, [1, 2])
        XCTAssertTrue(wire.writes.allSatisfy(KatanaTransport.insideTemporary))
        XCTAssertTrue(records[0].details.contains("block only"))
        XCTAssertTrue(records[1].details.contains("byte"))
        XCTAssertTrue(records.allSatisfy { $0.auditVersion == ToneFileAudit.patch1AuditVersion })
    }

    func testAmpPatchAuditReportsBackupIfOriginalBlockCannotBeRestored() throws {
        let patch0 = KatanaBlock(key: "UserPatch%Patch_0", address: KatanaProtocol.temporary + 16,
            data: Array(repeating: 40, count: 72))
        let originalPatch1 = KatanaBlock(key: "UserPatch%Patch_1",
            address: KatanaProtocol.temporary + KatanaProtocol.address(0x0540), data: Array(repeating: 11, count: 91))
        let candidate = group("Candidate", Array(repeating: 19, count: 91))
        let backup = URL(fileURLWithPath: "/tmp/required-patch-audit-backup.json")
        let wire = PatchAuditMemory(blocks: [patch0, originalPatch1], rejectedHashes: [ToneFileAudit.digest(originalPatch1.data)])

        XCTAssertThrowsError(try AmpConnection.applyPatch1Audit([candidate], original: [patch0, originalPatch1],
            wire: wire, backup: backup)) { error in
            XCTAssertTrue(error.localizedDescription.contains(backup.path))
            XCTAssertTrue(error.localizedDescription.contains("could not restore"))
        }
    }

    func testFullToneAuditVerifiesCompletePayloadsAndRestoresOriginalToneAndVolume() throws {
        let accepted = fullToneGroup("Accepted", seed: 20)
        let rejected = fullToneGroup("Rejected", seed: 30)
        let groups = [accepted, rejected]
        let templates = try AmpConnection.fullToneAuditTemplates(groups)
        var original = templates
        for index in original.indices {
            original[index].data = Array(repeating: 10, count: original[index].data.count)
        }
        original[original.firstIndex(where: { $0.key == "UserPatch%PatchName" })!].data = Array(repeating: 32, count: 16)
        original[original.firstIndex(where: { $0.key == "UserPatch%Patch_0" })!].data[KatanaProtocol.channelVolumeOffset] = 42
        let wire = FullToneMemory(blocks: original, rejectedHashes: [rejected.payloadHash])
        var progress: [Int] = []

        let records = try AmpConnection.applyFullToneAudit(groups, original: original, wire: wire,
            backup: URL(fileURLWithPath: "/tmp/full-tone-audit-backup.json"),
            progress: { current, _ in progress.append(current) })

        XCTAssertEqual(records.map(\.status), [.verified, .rejected])
        XCTAssertEqual(progress, [1, 2])
        XCTAssertTrue(records[0].details.contains("All adapted tone blocks"))
        XCTAssertTrue(records[1].details.contains("Patch_1"))
        XCTAssertEqual(wire.blocks, original)
        XCTAssertTrue(wire.writes.allSatisfy(KatanaTransport.insideTemporary))
        XCTAssertTrue(wire.writes.contains { batch in
            batch.contains { $0.key == "UserPatch%Patch_0" && $0.data.count == 1 && $0.data[0] == 0 }
        })
        XCTAssertTrue(records.allSatisfy { $0.auditVersion == ToneFileAudit.fullToneAuditVersion })
    }

    func testKnownFailedToneIDsIncludeCurrentFailuresAndIgnoreStaleOrInconclusiveResults() {
        let blocked = ToneAuditEntry(id: "blocked", livesetName: "Bad file", filename: "bad.tsl",
            toneName: "Broken", status: .blocked("Invalid block"), patch1Hash: nil, patch1Block: nil)
        let patchFailed = ToneAuditEntry(id: "patch-failed", livesetName: "Patch failure", filename: "patch.tsl",
            toneName: "Patch", status: .accepted, patch1Hash: "patch-fail", patch1Block: nil)
        let patchStale = ToneAuditEntry(id: "patch-stale", livesetName: "Old patch result", filename: "old.tsl",
            toneName: "Old", status: .accepted, patch1Hash: "patch-stale", patch1Block: nil)
        let fullGroup = ToneFullAuditGroup(payloadHash: "full-rejected", blocks: [],
            tones: [.init(livesetName: "Draft", toneName: "Rejected", toneID: "full-rejected-tone")])
        let inconclusiveGroup = ToneFullAuditGroup(payloadHash: "full-inconclusive", blocks: [],
            tones: [.init(livesetName: "Draft", toneName: "Retry", toneID: "full-retry-tone")])
        let report = ToneFileAuditReport(entries: [blocked, patchFailed, patchStale], failedImports: [], groups: [],
            fullToneGroups: [fullGroup, inconclusiveGroup])
        let patchRecords = [
            "patch-fail": Patch1AuditRecord(payloadHash: "patch-fail", representativeTone: "Patch",
                status: .notRetained, details: "Rejected", testedAt: Date(), auditVersion: ToneFileAudit.patch1AuditVersion),
            "patch-stale": Patch1AuditRecord(payloadHash: "patch-stale", representativeTone: "Old",
                status: .notRetained, details: "Old result", testedAt: Date(), auditVersion: ToneFileAudit.patch1AuditVersion - 1)
        ]
        let fullRecords = [
            "full-rejected": FullToneAuditRecord(payloadHash: "full-rejected", representativeTone: "Rejected",
                status: .rejected, details: "Rejected", testedAt: Date(), auditVersion: ToneFileAudit.fullToneAuditVersion),
            "full-inconclusive": FullToneAuditRecord(payloadHash: "full-inconclusive", representativeTone: "Retry",
                status: .inconclusive, details: "Retry", testedAt: Date(), auditVersion: ToneFileAudit.fullToneAuditVersion)
        ]

        XCTAssertEqual(ToneFileAudit.failedToneIDs(report: report, patch1Records: patchRecords,
            fullToneRecords: fullRecords), ["blocked", "patch-failed", "full-rejected-tone"])
    }

    private func group(_ name: String, _ bytes: [UInt8]) -> TonePatch1Group {
        let block = KatanaBlock(key: "UserPatch%Patch_1",
            address: KatanaProtocol.temporary + KatanaProtocol.address(0x0540), data: bytes)
        return TonePatch1Group(payloadHash: ToneFileAudit.digest(bytes), block: block,
            tones: [.init(livesetName: "Fixture", toneName: name)])
    }

    private func fullToneGroup(_ name: String, seed: UInt8) -> ToneFullAuditGroup {
        let blocks = KatanaProtocol.specifications.map { block, offset, sizes in
            let count = sizes.last!
            let bytes = Array(repeating: seed, count: count)
            return KatanaBlock(key: "UserPatch%" + block,
                address: KatanaProtocol.temporary + KatanaProtocol.address(offset), data: bytes)
        }.map { block in
            var value = block
            if value.key == "UserPatch%PatchName" {
                value.data = Array(name.utf8.prefix(16)) + Array(repeating: 0, count: max(0, 16 - name.utf8.count))
            }
            return value
        }
        let adapted = KatanaProtocol.adaptedFor50(blocks)
        return ToneFullAuditGroup(payloadHash: ToneFileAudit.fullToneDigest(adapted), blocks: adapted,
            tones: [.init(livesetName: "Fixture", toneName: name, toneID: name)])
    }

    private func liveset(names: [String], fx1Count: Int = 225) throws -> Data {
        let tones = names.map { name -> [String: Any] in
            var parameters: [String: [String]] = [:]
            for (block, _, sizes) in KatanaProtocol.specifications {
                let count = block == "Fx(1)" ? fx1Count : sizes.last!
                parameters["UserPatch%" + block] = Array(repeating: "00", count: count)
            }
            let patchName = Array(name.utf8.prefix(16)) + Array(repeating: UInt8(0), count: max(0, 16 - name.utf8.count))
            parameters["UserPatch%PatchName"] = patchName.map { String(format: "%02X", $0) }
            return ["paramSet": parameters]
        }
        return try JSONSerialization.data(withJSONObject: ["device": "KATANA MkII", "data": [tones]])
    }
}

private final class PatchAuditMemory: KatanaDeviceIO {
    private var memory: [Int: UInt8] = [:]
    private let rejectedHashes: Set<String>
    private(set) var writes: [[KatanaBlock]] = []

    init(blocks: [KatanaBlock], rejectedHashes: Set<String>) {
        self.rejectedHashes = rejectedHashes
        for block in blocks { writeToMemory(block) }
    }

    func writeTemporary(_ blocks: [KatanaBlock]) throws {
        writes.append(blocks)
        for block in blocks {
            let rejected = block.key == "UserPatch%Patch_1" && rejectedHashes.contains(ToneFileAudit.digest(block.data))
            if !rejected { writeToMemory(block) }
        }
    }

    func verify(_ blocks: [KatanaBlock]) throws {
        for block in blocks {
            let actual = bytes(at: block.address, count: block.data.count)
            guard actual != block.data else { continue }
            let name = block.key.replacingOccurrences(of: "UserPatch%", with: "")
            let differing = zip(actual, block.data).enumerated().compactMap { index, pair in
                pair.0 == pair.1 ? nil : index
            }
            let detail = differing.map(String.init).joined(separator: ", ")
            throw KatanaError.message("The amp did not retain these blocks: \(name) (bytes \(detail)).")
        }
    }

    func bytes(at address: Int, count: Int) -> [UInt8] {
        (address..<address + count).map { memory[$0, default: 0] }
    }

    private func writeToMemory(_ block: KatanaBlock) {
        for (offset, byte) in block.data.enumerated() { memory[block.address + offset] = byte }
    }
}

private final class FullToneMemory: KatanaDeviceIO {
    private let templates: [KatanaBlock]
    private var memory: [Int: UInt8] = [:]
    private let rejectedHashes: Set<String>
    private(set) var writes: [[KatanaBlock]] = []

    var blocks: [KatanaBlock] {
        templates.map { block in
            KatanaBlock(key: block.key, address: block.address,
                data: (block.address..<block.address + block.data.count).map { memory[$0, default: 0] })
        }
    }

    init(blocks: [KatanaBlock], rejectedHashes: Set<String>) {
        self.templates = blocks
        self.rejectedHashes = rejectedHashes
        for block in blocks { writeToMemory(block) }
    }

    func writeTemporary(_ blocks: [KatanaBlock]) throws {
        writes.append(blocks)
        let reject = rejectedHashes.contains(ToneFileAudit.fullToneDigest(blocks))
        for block in blocks {
            if reject && block.key == "UserPatch%Patch_1" { continue }
            writeToMemory(block)
        }
    }

    func verify(_ blocks: [KatanaBlock]) throws {
        for expected in blocks {
            let actual = (expected.address..<expected.address + expected.data.count).map { memory[$0, default: 0] }
            guard actual == expected.data else {
                throw KatanaError.message("The amp did not retain these blocks: \(expected.key.replacingOccurrences(of: "UserPatch%", with: "")).")
            }
        }
    }

    private func writeToMemory(_ block: KatanaBlock) {
        for (offset, byte) in block.data.enumerated() { memory[block.address + offset] = byte }
    }
}
