import Foundation

enum KatanaError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let value) = self { return value }; return nil }
}

struct KatanaBlock: Codable, Equatable {
    let key: String
    let address: Int
    var data: [UInt8]
}

struct KatanaBackup: Codable {
    let createdAt: Date
    let name: String
    let blocks: [KatanaBlock]
}

enum KatanaProtocol {
    static let temporary = 0x60 << 21
    /// Saved channels start here. BOSS Tone Studio numbers PANEL as 0 and the channels 1…4,
    /// each 0x01 00 00 apart, with the same block layout as temporary memory.
    static let userPatch = 0x10 << 21
    static let specifications: [(String, Int, [Int])] = [
        ("PatchName",0x0000,[16]), ("Patch_0",0x0010,[72]), ("Eq(2)",0x0060,[24]),
        ("Fx(1)",0x0100,[225]), ("Fx(2)",0x0300,[225]),
        ("Delay(1)",0x0500,[26]), ("Delay(2)",0x0520,[26]),
        ("Patch_1",0x0540,[91]), ("Patch_2",0x0620,[36]),
        ("KnobAsgn",0x0700,[34]), ("ExpPedalAsgn",0x0800,[34]), ("ExpPedalAsgnMinMax",0x0830,[78]),
        ("GafcExp1Asgn",0x0900,[34]), ("GafcExp1AsgnMinMax",0x0930,[78]),
        ("GafcExp2Asgn",0x0A00,[34]), ("GafcExp2AsgnMinMax",0x0A30,[78]),
        ("GafcExp3Asgn",0x0B00,[34]), ("GafcExp3AsgnMinMax",0x0B30,[78]),
        ("GafcExExp1Asgn",0x0C00,[34]), ("GafcExExp1AsgnMinMax",0x0C30,[78]),
        ("GafcExExp2Asgn",0x0D00,[34]), ("GafcExExp2AsgnMinMax",0x0D30,[78]),
        ("GafcExExp3Asgn",0x0E00,[34]), ("GafcExExp3AsgnMinMax",0x0E30,[78]),
        ("CtrlAsgn",0x0F00,[8]), ("FsAsgn",0x0F08,[2]), ("Patch_Mk2V2",0x0F10,[10,22]),
        ("Contour(1)",0x0F30,[2]), ("Contour(2)",0x0F38,[2]), ("Contour(3)",0x0F40,[2])
    ]

    static func packed(_ value: Int) -> [UInt8] { [21,14,7,0].map { UInt8((value >> $0) & 127) } }
    static func number(_ bytes: [UInt8]) -> Int { bytes.reduce(0) { ($0 << 7) | Int($1) } }
    static func address(_ raw: Int) -> Int { number([24,16,8,0].map { UInt8((raw >> $0) & 127) }) }
    static func message(device: UInt8, command: UInt8, address: Int, data: [UInt8]) -> [UInt8] {
        let body = packed(address) + data
        let checksum = UInt8((128 - body.reduce(0) { ($0 + Int($1)) % 128 }) % 128)
        return [0xF0,0x41,device,0,0,0,0x33,command] + body + [checksum,0xF7]
    }
    static func response(_ message: [UInt8], device: UInt8) throws -> (Int, [UInt8])? {
        guard message.count >= 14, Array(message.prefix(8)) == [0xF0,0x41,device,0,0,0,0x33,0x12], message.last == 0xF7 else { return nil }
        guard message[8..<(message.count-1)].reduce(0,{ ($0 + Int($1)) % 128 }) == 0 else { throw KatanaError.message("The amp returned a bad MIDI checksum.") }
        return (number(Array(message[8..<12])), Array(message[12..<(message.count-2)]))
    }

    static func blocks(from bytes: Data, tone: Int) throws -> [KatanaBlock] {
        guard let root = try JSONSerialization.jsonObject(with: bytes) as? [String:Any],
              root["device"] as? String == "KATANA MkII",
              let groups = root["data"] as? [[[String:Any]]] else { throw KatanaError.message("Load requires a Katana MkII liveset.") }
        let patches = groups.flatMap { $0 }
        guard patches.indices.contains(tone), let params = patches[tone]["paramSet"] as? [String:[String]] else { throw KatanaError.message("The selected tone is missing.") }
        let allowed = Set(specifications.map { "UserPatch%" + $0.0 }).union(["UserPatch%Status"])
        guard Set(params.keys).isSubset(of: allowed) else { throw KatanaError.message("This preset contains unsupported parameter blocks. No data was sent.") }
        var blocks: [KatanaBlock] = []
        for (name, offset, sizes) in specifications {
            let key = "UserPatch%" + name
            guard let encoded = params[key] else { continue }
            let data = encoded.compactMap { UInt8($0,radix:16) }
            guard data.count == encoded.count else { throw KatanaError.message("\(name) contains a value that is not valid hexadecimal.") }
            guard sizes.contains(data.count) else {
                let expected = sizes.map(String.init).joined(separator: " or ")
                throw KatanaError.message("\(name) has \(data.count) bytes; Katana MkII expects \(expected).")
            }
            guard data.allSatisfy({ $0 < 128 }) else { throw KatanaError.message("\(name) contains a byte above the 7-bit MIDI range.") }
            blocks.append(KatanaBlock(key:key,address:temporary + address(offset),data:data))
        }
        let required = ["PatchName","Patch_0","Fx(1)","Fx(2)","Delay(1)","Delay(2)","Patch_1","Patch_2"]
        guard required.allSatisfy({ name in blocks.contains { $0.key == "UserPatch%" + name } }) else { throw KatanaError.message("This tone is incomplete. No data was sent.") }
        return blocks
    }

    static let katana50Patch1Padding = 50..<84

    static func adaptedFor50(_ blocks: [KatanaBlock]) -> [KatanaBlock] {
        blocks.map { block in
            var result = block
            if result.key == "UserPatch%Patch_1" {
                result.data[34] = 0
                for index in katana50Patch1Padding where result.data.indices.contains(index) {
                    result.data[index] = 0
                }
            }
            return result
        }
    }
    static let channelVolumeOffset = 24

    static func preservingChannelVolume(_ target: [KatanaBlock], from previous: [KatanaBlock], enabled: Bool) throws -> [KatanaBlock] {
        guard enabled else { return target }
        let key = "UserPatch%Patch_0"
        let expectedAddress = temporary + 16
        guard let old = previous.first(where: { $0.key == key }),
              old.address == expectedAddress, old.data.count == 72,
              old.data[channelVolumeOffset] <= 100,
              let index = target.firstIndex(where: { $0.key == key }),
              target[index].address == expectedAddress, target[index].data.count == 72 else {
            throw KatanaError.message("Could not preserve channel volume. Nothing was loaded.")
        }
        var result = target
        result[index].data[channelVolumeOffset] = old.data[channelVolumeOffset]
        return result
    }

    static func name(in blocks: [KatanaBlock]) -> String {
        guard let bytes = blocks.first(where: { $0.key == "UserPatch%PatchName" })?.data else { return "Unknown tone" }
        return String(decoding:bytes,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
    }
}
