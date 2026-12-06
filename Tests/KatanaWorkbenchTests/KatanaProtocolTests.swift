import Foundation
import XCTest
@testable import KatanaWorkbench

final class KatanaProtocolTests: XCTestCase {
    func fixture() throws -> Data {
        var params: [String:[String]] = [:]
        for (name,_,sizes) in KatanaProtocol.specifications { params["UserPatch%"+name] = Array(repeating:"00",count:sizes.last!) }
        params["UserPatch%PatchName"] = Array("TEST METAL      ".utf8).map { String(format:"%02X",$0) }
        params["UserPatch%Patch_1"]![34] = "01"
        params["UserPatch%Patch_1"]![64] = "0B"
        params["UserPatch%Patch_1"]![90] = "32"
        params["UserPatch%Status"] = Array(repeating:"00",count:18)
        return try JSONSerialization.data(withJSONObject:["device":"KATANA MkII","data":[[["paramSet":params]]]])
    }
    func testChecksumAndSevenBitAddressRoundTrip() throws {
        let address = KatanaProtocol.temporary+127
        let data: [UInt8] = [0,50,100,127]
        let message = KatanaProtocol.message(device:0,command:0x12,address:address,data:data)
        let result = try XCTUnwrap(KatanaProtocol.response(message,device:0))
        XCTAssertEqual(result.0,address)
        XCTAssertEqual(result.1,data)
        XCTAssertEqual(KatanaProtocol.packed(address+1),[0x60,0,1,0])
        var broken = message; broken[12] = 1
        XCTAssertThrowsError(try KatanaProtocol.response(broken,device:0))
        XCTAssertNil(try KatanaProtocol.response(message,device:1))
    }
    func testLivesetValidationAndOnlyHardwareNormalization() throws {
        let data = try fixture()
        let blocks = try KatanaProtocol.blocks(from:data,tone:0)
        XCTAssertFalse(blocks.contains { $0.key.hasSuffix("Status") })
        XCTAssertEqual(KatanaProtocol.name(in:blocks),"TEST METAL")
        let adapted = KatanaProtocol.adaptedFor50(blocks)
        let original = try XCTUnwrap(blocks.first { $0.key == "UserPatch%Patch_1" })
        let modified = try XCTUnwrap(adapted.first { $0.key == original.key })
        XCTAssertEqual(original.data[34],1)
        XCTAssertEqual(modified.data[34],0)
        XCTAssertEqual(original.data[64],11)
        XCTAssertEqual(modified.data[64],0)
        XCTAssertEqual(original.data[90],50)
        XCTAssertEqual(modified.data[90],50)
        XCTAssertTrue(KatanaProtocol.katana50Patch1Padding.allSatisfy { modified.data[$0] == 0 })
        XCTAssertEqual(zip(original.data,modified.data).filter { $0 != $1 }.count,2)
        XCTAssertThrowsError(try KatanaProtocol.blocks(from:data,tone:1))
        var root = try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        root["device"] = "KATANA Gen3"
        XCTAssertThrowsError(try KatanaProtocol.blocks(from:JSONSerialization.data(withJSONObject:root),tone:0))
    }
    func testKeepVolumeChangesOnlyVolumeAndCanBeDisabled() throws {
        let target = try KatanaProtocol.blocks(from: fixture(), tone: 0)
        let index = try XCTUnwrap(target.firstIndex { $0.key == "UserPatch%Patch_0" })
        for volume: UInt8 in [0, 37, 100] {
            var previous = target
            previous[index].data = Array(repeating: 99, count: 72)
            previous[index].data[KatanaProtocol.channelVolumeOffset] = volume
            let kept = try KatanaProtocol.preservingChannelVolume(target, from: previous, enabled: true)
            var expected = target
            expected[index].data[KatanaProtocol.channelVolumeOffset] = volume
            XCTAssertEqual(kept, expected)
            XCTAssertEqual(previous[index].data[KatanaProtocol.channelVolumeOffset], volume)
            XCTAssertEqual(try KatanaProtocol.preservingChannelVolume(target, from: previous, enabled: false), target)
        }
        XCTAssertThrowsError(try KatanaProtocol.preservingChannelVolume(target, from: [], enabled: true))
        var invalid = target
        invalid[index].data[KatanaProtocol.channelVolumeOffset] = 101
        XCTAssertThrowsError(try KatanaProtocol.preservingChannelVolume(target, from: invalid, enabled: true))
    }

    @MainActor
    func testKeepVolumeDefaultsOnAndChoicePersists() throws {
        let suite = "KatanaWorkbenchTests." + UUID().uuidString
        let preferences = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { preferences.removePersistentDomain(forName: suite) }
        let controller = AmpConnection(preferences: preferences)
        XCTAssertTrue(controller.keepVolume)
        controller.keepVolume = false
        XCTAssertFalse(AmpConnection(preferences: preferences).keepVolume)
        controller.keepVolume = true
        XCTAssertTrue(AmpConnection(preferences: preferences).keepVolume)
    }

    func testFailedTransferRestoresAndVerifiesPreviousTone() throws {
        let old = KatanaBlock(key:"old",address:KatanaProtocol.temporary,data:[0])
        let target = KatanaBlock(key:"new",address:KatanaProtocol.temporary,data:[1])
        let wire = FakeWire(failAlways:false)
        XCTAssertThrowsError(try AmpConnection.apply([target],previous:[old],wire:wire,backup:URL(fileURLWithPath:"/tmp/test-backup.json"))) { error in
            XCTAssertTrue(error.localizedDescription.contains("restored and verified"))
        }
        XCTAssertEqual(wire.writes,[[target],[old]])
        XCTAssertEqual(wire.checks,2)
    }
    func testQuietLoadMutesTransferThenRestoresChosenVolume() throws {
        let fixture = try KatanaProtocol.blocks(from: fixture(), tone: 0)
        let patch = try XCTUnwrap(fixture.first { $0.key == "UserPatch%Patch_0" })
        var previous = fixture
        let patchIndex = try XCTUnwrap(previous.firstIndex { $0.key == patch.key })
        previous[patchIndex].data[KatanaProtocol.channelVolumeOffset] = 61
        var target = fixture
        let targetIndex = try XCTUnwrap(target.firstIndex { $0.key == patch.key })
        target[targetIndex].data[KatanaProtocol.channelVolumeOffset] = 48
        let wire = FakeWire(failAlways: false, failFirst: false)
        try AmpConnection.applyQuietly(target, previous: previous, finalVolume: 48, wire: wire, backup: URL(fileURLWithPath: "/tmp/quiet-backup.json"))
        XCTAssertEqual(wire.writes.first?.first?.data, [0])
        XCTAssertEqual(wire.writes[1].first { $0.key == patch.key }?.data[KatanaProtocol.channelVolumeOffset], 0)
        XCTAssertEqual(wire.writes.last?.first?.data, [48])
        XCTAssertEqual(wire.checks, 3)
    }
    func testFailedRollbackKeepsBackupLocationInError() throws {
        let wire = FakeWire(failAlways:true)
        let block = KatanaBlock(key:"old",address:KatanaProtocol.temporary,data:[0])
        XCTAssertThrowsError(try AmpConnection.apply([block],previous:[block],wire:wire,backup:URL(fileURLWithPath:"/tmp/recovery.json"))) { error in
            XCTAssertTrue(error.localizedDescription.contains("/tmp/recovery.json"))
            XCTAssertTrue(error.localizedDescription.contains("could not be verified"))
        }
    }
    func testBackupCannotWriteSavedChannelOrUnknownBlocks() throws {
        let invalid = KatanaBackup(createdAt:Date(),name:"bad",blocks:[KatanaBlock(key:"UserPatch%PatchName",address:0x10000000,data:Array(repeating:0,count:16))])
        XCTAssertThrowsError(try AmpConnection.validateBackup(invalid))
    }
}

private final class FakeWire: KatanaDeviceIO {
    var writes: [[KatanaBlock]] = []
    var checks = 0
    let failAlways: Bool
    let failFirst: Bool
    init(failAlways:Bool, failFirst: Bool = true) { self.failAlways = failAlways; self.failFirst = failFirst }
    func writeTemporary(_ blocks:[KatanaBlock]) throws { writes.append(blocks) }
    func verify(_ blocks:[KatanaBlock]) throws {
        checks += 1
        if failAlways || (failFirst && checks == 1) { throw KatanaError.message("simulated readback failure") }
    }
}
