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

    private func group(_ name: String, _ bytes: [UInt8]) -> TonePatch1Group {
        let block = KatanaBlock(key: "UserPatch%Patch_1",
            address: KatanaProtocol.temporary + KatanaProtocol.address(0x0540), data: bytes)
        return TonePatch1Group(payloadHash: ToneFileAudit.digest(bytes), block: block,
            tones: [.init(livesetName: "Fixture", toneName: name)])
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
