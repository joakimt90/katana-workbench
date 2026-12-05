import Foundation
import XCTest
@testable import KatanaWorkbench

final class SlotTests: XCTestCase {
    private lazy var folder: URL = {
        FileManager.default.temporaryDirectory.appendingPathComponent("katana-slot-tests-" + UUID().uuidString, isDirectory: true)
    }()

    /// A tone as it comes out of a liveset: blocks in temporary memory.
    private func raw(_ name: String) throws -> [KatanaBlock] {
        var params: [String:[String]] = [:]
        for (block,_,sizes) in KatanaProtocol.specifications { params["UserPatch%"+block] = Array(repeating:"00",count:sizes.last!) }
        params["UserPatch%PatchName"] = Array(String(name.prefix(16)).padding(toLength:16,withPad:" ",startingAt:0).utf8).map { String(format:"%02X",$0) }
        params["UserPatch%Patch_0"]![24] = "46"
        let data = try JSONSerialization.data(withJSONObject:["device":"KATANA MkII","data":[[["paramSet":params]]]])
        return try KatanaProtocol.blocks(from:data,tone:0)
    }

    /// The same tone moved into a saved channel.
    private func tone(_ name: String, slot: AmpSlot) throws -> [KatanaBlock] { SlotStore.placing(try raw(name), in: slot) }

    func testSlotsMatchToneStudioPatchAddressesAndNames() {
        // Tone Studio address_map.js: UserPatch(2)…(5) at 10 01 00 00 … 10 04 00 00.
        XCTAssertEqual(KatanaProtocol.packed(AmpSlot.a1.address), [0x10, 0x01, 0x00, 0x00])
        XCTAssertEqual(KatanaProtocol.packed(AmpSlot.a2.address), [0x10, 0x02, 0x00, 0x00])
        XCTAssertEqual(KatanaProtocol.packed(AmpSlot.b1.address), [0x10, 0x03, 0x00, 0x00])
        XCTAssertEqual(KatanaProtocol.packed(AmpSlot.b2.address), [0x10, 0x04, 0x00, 0x00])
        XCTAssertEqual(AmpSlot.window, AmpSlot.a2.address - AmpSlot.a1.address, "a slot ends exactly where the next one starts")
        XCTAssertEqual(AmpSlot.displayOrder.map(\.title), ["Channel 1-A", "Channel 1-B", "Channel 2-A", "Channel 2-B"])
        XCTAssertEqual(AmpSlot.displayOrder.map(\.panel), ["BANK A · CH 1", "BANK B · CH 1", "BANK A · CH 2", "BANK B · CH 2"])
    }

    func testPlacedToneKeepsItsOffsetsInsideTheSlot() throws {
        let blocks = try tone("New Lead", slot: .b2)
        XCTAssertTrue(SlotStore.fits(blocks, in: .b2))
        XCTAssertEqual(blocks.first { $0.key == "UserPatch%PatchName" }?.address, AmpSlot.b2.address)
        for block in blocks {
            let offset = KatanaProtocol.specifications.first { "UserPatch%" + $0.0 == block.key }!.1
            XCTAssertEqual(block.address - AmpSlot.b2.address, KatanaProtocol.address(offset))
        }
        XCTAssertEqual(blocks.map(\.data), try raw("New Lead").map(\.data))
    }

    func testTemporaryWriteGuardStillRefusesSavedChannelBlocks() throws {
        XCTAssertFalse(KatanaTransport.insideTemporary(try tone("Saved", slot: .a1)))
        XCTAssertTrue(KatanaTransport.insideTemporary(try raw("Playing")))
    }

    func testUnmovedToneOrBadBytesAreRefusedBeforeAnythingIsSent() throws {
        let wire = MockSlotAmp()
        let moves: [(String, [KatanaBlock])] = [
            ("still in temporary memory", try raw("New")),
            ("byte above the MIDI range", { var blocks = try! tone("Bad", slot: .a1); blocks[0].data[0] = 200; return blocks }()),
            ("another slot's window", try tone("Elsewhere", slot: .b1))
        ]
        for (why, blocks) in moves {
            XCTAssertThrowsError(try SlotStore.save(blocks, to: .a1, wire: wire, backupFolder: folder), why) { error in
                XCTAssertEqual(error.localizedDescription, "Refused a write outside the selected amp slot.", why)
            }
        }
        XCTAssertTrue(wire.log.isEmpty, "nothing may be sent when the target is not exactly the slot")
        XCTAssertNil(SlotStore.latestBackup(for: .a1, in: folder))
        XCTAssertEqual(AmpSlot.a1.address + AmpSlot.window, AmpSlot.a2.address)
        XCTAssertFalse(SlotStore.fits(try tone("Next door", slot: .a2), in: .a1), "a write may never reach the neighbouring channel")
    }

    func testWrongAmpIsRefusedWithoutReadingOrWriting() throws {
        let wire = MockSlotAmp()
        wire.rejectModel = true
        XCTAssertThrowsError(try SlotStore.save(try tone("New", slot: .a2), to: .a2, wire: wire, backupFolder: folder)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("Direct loading is verified only"))
        }
        XCTAssertEqual(wire.log, ["identify"])
    }

    func testSaveBacksUpTheDestinationBeforeWritingAndReadsItBack() throws {
        let wire = MockSlotAmp()
        let old = try tone("Old Lead", slot: .a1)
        wire.hold(old)
        wire.folder = folder
        let new = try tone("New Lead", slot: .a1)
        let saved = try SlotStore.save(new, to: .a1, wire: wire, backupFolder: folder, now: Date(timeIntervalSince1970: 1_700_000_000))

        XCTAssertEqual(wire.backupsSeenAtWrite, 1, "the backup file must exist before the first write")
        XCTAssertEqual(wire.writeCount, 1)
        XCTAssertEqual(saved.slot, .a1)
        XCTAssertEqual(saved.previousName, "Old Lead")
        XCTAssertEqual(try SlotStore.name(of: .a1, wire: wire), "New Lead")
        let record = try JSONDecoder().decode(KatanaSlotBackup.self, from: Data(contentsOf: saved.backup))
        XCTAssertEqual(record.name, "Old Lead")
        XCTAssertEqual(record.slot, .a1)
        XCTAssertEqual(record.blocks, old)
        XCTAssertEqual(record.createdAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(SlotStore.latestBackup(for: .a1, in: folder)?.record.blocks, old)
        XCTAssertEqual(try SlotStore.read(old, wire: wire), new, "the slot now holds the new tone, byte for byte")
    }

    func testReadbackMismatchKeepsTheBackupAndNeverRetries() throws {
        let wire = MockSlotAmp()
        wire.ignoreWrites = true
        wire.hold(try tone("Old Lead", slot: .b1))
        XCTAssertThrowsError(try SlotStore.save(try tone("New Lead", slot: .b1), to: .b1, wire: wire, backupFolder: folder)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("Slot save could not be verified"))
            XCTAssertTrue(error.localizedDescription.contains("slot-3-"), "the message names the backup")
        }
        XCTAssertEqual(wire.writeCount, 1, "a persistent write is never repeated on its own")
        XCTAssertEqual(SlotStore.latestBackup(for: .b1, in: folder)?.record.name, "Old Lead")
    }

    func testUnreadableReadbackIsReportedAsUnverified() throws {
        let wire = MockSlotAmp()
        wire.failReadsAfterWrite = true
        wire.hold(try tone("Old Lead", slot: .b1))
        XCTAssertThrowsError(try SlotStore.save(try tone("New Lead", slot: .b1), to: .b1, wire: wire, backupFolder: folder)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("Slot save could not be verified"))
        }
        XCTAssertEqual(wire.writeCount, 1)
        XCTAssertEqual(SlotStore.latestBackup(for: .b1, in: folder)?.record.name, "Old Lead")
    }

    func testWriteFailureIsReportedOnceWithTheBackupPath() throws {
        let wire = MockSlotAmp()
        wire.failWrites = true
        XCTAssertThrowsError(try SlotStore.save(try tone("New Lead", slot: .a2), to: .a2, wire: wire, backupFolder: folder)) { error in
            XCTAssertTrue(error.localizedDescription.hasPrefix("Slot save failed"))
            XCTAssertTrue(error.localizedDescription.contains(folder.path))
        }
        XCTAssertEqual(wire.writeCount, 1, "no automatic second attempt")
        XCTAssertNotNil(SlotStore.latestBackup(for: .a2, in: folder))
    }

    func testUnreadableSlotStopsBeforeAnyWriteOrBackup() throws {
        let wire = MockSlotAmp()
        wire.unreadable = true
        XCTAssertThrowsError(try SlotStore.save(try tone("New", slot: .a1), to: .a1, wire: wire, backupFolder: folder))
        XCTAssertEqual(wire.writeCount, 0)
        XCTAssertNil(SlotStore.latestBackup(for: .a1, in: folder))
    }

    func testReadingNamesChangesNothing() throws {
        let wire = MockSlotAmp()
        XCTAssertEqual(try SlotStore.name(of: .a1, wire: wire), SlotStore.factoryName)
        wire.hold(try tone("Brown Clean", slot: .a1))
        XCTAssertEqual(try SlotStore.name(of: .a1, wire: wire), "Brown Clean")
        XCTAssertEqual(try SlotStore.name(of: .b1, wire: wire), SlotStore.factoryName)
        XCTAssertTrue(wire.log.allSatisfy { $0 == "read" })
    }

    func testSlotGatesKeepSavingOfflineAndBusy() {
        XCTAssertEqual(AmpConnection.slotGate(connected: false, busy: false), .offline)
        XCTAssertEqual(AmpConnection.slotGate(connected: false, busy: true), .busy)
        XCTAssertEqual(AmpConnection.slotGate(connected: true, busy: true), .busy)
        XCTAssertEqual(AmpConnection.slotGate(connected: true, busy: false), .ready)
    }

    func testOnlyTheExplicitConfirmationStartsASave() {
        var flow = SlotSaveFlow()
        XCTAssertFalse(flow.confirm(), "nothing is chosen yet")
        flow.askToConfirm()
        flow.cancel()
        XCTAssertFalse(flow.confirm(), "cancel leaves no request behind")
        flow.askToConfirm()
        XCTAssertTrue(flow.confirm())
        XCTAssertFalse(flow.confirm(), "one confirmation, one write")
        flow.cancel()
        XCTAssertEqual(flow.step, .saving, "a running save cannot be cancelled into a second one")
    }

    func testBackupCanOnlyReturnToItsOwnSlotWithKnownBlocks() throws {
        let blocks = try tone("Keep Me", slot: .b2)
        let url = try SlotStore.store(blocks, slot: .b2, in: folder, now: Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertTrue(url.lastPathComponent.hasPrefix("slot-4-1700000000-"), "slot backups never pose as temporary-tone backups")
        let record = try JSONDecoder().decode(KatanaSlotBackup.self, from: Data(contentsOf: url))
        XCTAssertTrue(SlotStore.usable(record))
        let moved = KatanaSlotBackup(createdAt: record.createdAt, slot: .b2, name: record.name, blocks: SlotStore.placing(blocks, in: .a1))
        XCTAssertFalse(SlotStore.usable(moved))
        let unknown = KatanaSlotBackup(createdAt: record.createdAt, slot: .b2, name: record.name,
                                       blocks: [KatanaBlock(key: "UserPatch%Nope", address: AmpSlot.b2.address, data: [0])])
        XCTAssertFalse(SlotStore.usable(unknown))
    }

    func testSavedChannelVolumeIsThePresetOwnValue() throws {
        let patch = try XCTUnwrap(try tone("Loud", slot: .a1).first { $0.key == "UserPatch%Patch_0" })
        XCTAssertEqual(patch.data[KatanaProtocol.channelVolumeOffset], 0x46)
    }
}

private final class MockSlotAmp: KatanaSlotIO {
    var memory: [Int: UInt8] = [:]
    var log: [String] = []
    var folder: URL?
    var backupsSeenAtWrite = 0
    var rejectModel = false
    var failWrites = false
    var ignoreWrites = false
    var unreadable = false
    var failReadsAfterWrite = false

    func confirmSlotDevice() throws {
        log.append("identify")
        if rejectModel { throw KatanaError.message("Direct loading is verified only for Katana-50 MkII.") }
    }
    func read(address: Int, count: Int) throws -> [UInt8] {
        log.append("read")
        if unreadable || (failReadsAfterWrite && writeCount > 0) { throw KatanaError.message("Amp read timed out.") }
        return (address..<address + count).map { memory[$0] ?? 0 }
    }
    func writeSlot(_ blocks: [KatanaBlock], to slot: AmpSlot) throws {
        log.append("write")
        if failWrites { throw KatanaError.message("The MIDI send failed. Check USB.") }
        guard SlotStore.fits(blocks, in: slot) else { throw KatanaError.message("Refused a write outside the selected amp slot.") }
        if let folder { backupsSeenAtWrite = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { $0.hasPrefix("slot-") }.count }
        guard !ignoreWrites else { return }
        hold(blocks)
    }
    func hold(_ blocks: [KatanaBlock]) {
        for block in blocks { for (offset, byte) in block.data.enumerated() { memory[block.address + offset] = byte } }
    }
    var writeCount: Int { log.filter { $0 == "write" }.count }
}
