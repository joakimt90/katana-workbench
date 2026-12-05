import Foundation

/// One of the four saved channels of a Katana-50 MkII.
/// Addresses follow BOSS Tone Studio for KATANA MkII 2.1.0 (`config/address_map.js`,
/// `businesslogic/ktn/model_info.js`): patch index 0 is PANEL, the channels follow as
/// A:CH-1, A:CH-2, B:CH-1, B:CH-2, and each patch sits at `0x10 00 00 00 + index * 0x01 00 00`
/// with the same block layout as temporary memory.
enum AmpSlot: Int, CaseIterable, Identifiable, Codable {
    case a1 = 1, a2 = 2, b1 = 3, b2 = 4

    var id: Self { self }
    /// The owner's order: channel first, then bank.
    static let displayOrder: [AmpSlot] = [.a1, .b1, .a2, .b2]
    /// Each patch owns one step of the second address digit: `0x01 00 00` on the wire.
    static let window = 1 << 14

    var title: String {
        switch self {
        case .a1: "Channel 1-A"
        case .a2: "Channel 2-A"
        case .b1: "Channel 1-B"
        case .b2: "Channel 2-B"
        }
    }

    /// How the amp's own BANK and CH buttons show this slot.
    var panel: String {
        switch self {
        case .a1, .a2: "BANK A · CH \(rawValue)"
        case .b1, .b2: "BANK B · CH \(rawValue - 2)"
        }
    }

    var address: Int { KatanaProtocol.userPatch + (rawValue << 14) }
}

/// What a slot held before Workbench overwrote it.
struct KatanaSlotBackup: Codable, Equatable {
    let createdAt: Date
    let slot: AmpSlot
    let name: String
    let blocks: [KatanaBlock]
}

enum SlotStore {
    /// Name Tone Studio shows for a channel that was never saved.
    static let factoryName = "INIT TONE SETTING"

    struct Saved: Equatable {
        let slot: AmpSlot
        let backup: URL
        let previousName: String
    }

    /// True when every byte stays inside the slot's own window and is valid MIDI data.
    static func fits(_ blocks: [KatanaBlock], in slot: AmpSlot) -> Bool {
        !blocks.isEmpty && blocks.allSatisfy { block in
            block.address >= slot.address && block.address + block.data.count <= slot.address + AmpSlot.window
                && block.data.allSatisfy { $0 < 128 }
        }
    }

    /// Moves temporary-area blocks into a slot's window. Offsets inside the tone stay.
    static func placing(_ blocks: [KatanaBlock], in slot: AmpSlot) -> [KatanaBlock] {
        blocks.map { KatanaBlock(key: $0.key, address: $0.address - KatanaProtocol.temporary + slot.address, data: $0.data) }
    }

    static func name(in blocks: [KatanaBlock]) -> String {
        guard let bytes = blocks.first(where: { $0.key == "UserPatch%PatchName" })?.data else { return factoryName }
        let raw = String(decoding: bytes.prefix(while: { $0 != 0 }), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return raw.isEmpty ? factoryName : raw
    }

    /// Reads what the slot holds, in the shape of `template`. Changes nothing on the amp.
    static func read(_ template: [KatanaBlock], wire: KatanaSlotIO) throws -> [KatanaBlock] {
        try template.map { block in
            var data: [UInt8] = []
            for start in stride(from: 0, to: block.data.count, by: 128) {
                data += try wire.read(address: block.address + start, count: min(128, block.data.count - start))
            }
            return KatanaBlock(key: block.key, address: block.address, data: data)
        }
    }

    static func name(of slot: AmpSlot, wire: KatanaSlotIO) throws -> String {
        try name(in: read([KatanaBlock(key: "UserPatch%PatchName", address: slot.address, data: Array(repeating: 0, count: 16))], wire: wire))
    }

    /// Writes a backup file and reads it back. Touches no amp.
    static func store(_ blocks: [KatanaBlock], slot: AmpSlot, in folder: URL, now: Date = Date()) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("slot-\(slot.rawValue)-\(Int(now.timeIntervalSince1970))-\(UUID().uuidString).json")
        let record = KatanaSlotBackup(createdAt: now, slot: slot, name: name(in: blocks), blocks: blocks)
        try JSONEncoder().encode(record).write(to: url, options: .atomic)
        let check = try JSONDecoder().decode(KatanaSlotBackup.self, from: Data(contentsOf: url))
        guard check.blocks == blocks else { throw KatanaError.message("Backup verification failed. Nothing was sent to the slot.") }
        return url
    }

    /// A backup can go back only into the slot it came from, with known blocks.
    static func usable(_ backup: KatanaSlotBackup) -> Bool {
        !backup.blocks.isEmpty && backup.blocks.allSatisfy { block in
            guard let spec = KatanaProtocol.specifications.first(where: { "UserPatch%" + $0.0 == block.key }),
                  block.address == backup.slot.address + KatanaProtocol.address(spec.1), spec.2.contains(block.data.count) else { return false }
            return block.data.allSatisfy { $0 < 128 }
        }
    }

    static func latestBackup(for slot: AmpSlot, in folder: URL) -> (url: URL, record: KatanaSlotBackup)? {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix("slot-\(slot.rawValue)-") && $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .compactMap { url in (try? JSONDecoder().decode(KatanaSlotBackup.self, from: Data(contentsOf: url))).map { (url, $0) } }
            .first { $0.1.slot == slot && usable($0.1) }
    }

    /// The only persistent write. Order is fixed: check, back up, write, read back.
    /// A failed step is reported, never retried.
    static func save(_ blocks: [KatanaBlock], to slot: AmpSlot, wire: KatanaSlotIO, backupFolder: URL, now: Date = Date()) throws -> Saved {
        guard fits(blocks, in: slot) else { throw KatanaError.message("Refused a write outside the selected amp slot.") }
        try wire.confirmSlotDevice()
        let previous = try read(blocks, wire: wire)
        let backup = try store(previous, slot: slot, in: backupFolder, now: now)
        do { try wire.writeSlot(blocks, to: slot) }
        catch {
            throw KatanaError.message("Slot save failed; the slot may be partly written. The previous tone is in the backup at \(backup.path). Nothing was retried. \(error.localizedDescription)")
        }
        let stored = (try? read(blocks, wire: wire)) ?? []
        guard stored == blocks else {
            throw KatanaError.message("Slot save could not be verified by reading the slot back. The previous tone is in the backup at \(backup.path). Nothing was retried.")
        }
        return Saved(slot: slot, backup: backup, previousName: name(in: previous))
    }
}

/// Steps of one save in the save sheet. Only `confirm` lets a write start.
struct SlotSaveFlow: Equatable {
    enum Step: Equatable { case choosing, confirming, saving }
    private(set) var step: Step = .choosing

    mutating func askToConfirm() { if step == .choosing { step = .confirming } }
    mutating func cancel() { if step != .saving { step = .choosing } }
    /// True exactly once, on the explicit confirmation.
    mutating func confirm() -> Bool {
        guard step == .confirming else { return false }
        step = .saving
        return true
    }
}
