import Foundation
import CoreMIDI

private final class MIDIReplies {
    private let lock = NSLock()
    private var fragment: [UInt8] = []
    private var messages: [[UInt8]] = []
    func receive(_ list: UnsafePointer<MIDIPacketList>) {
        lock.lock(); defer { lock.unlock() }
        let offset = MemoryLayout<MIDIPacketList>.offset(of: \MIDIPacketList.packet)!
        var pointer = UnsafeRawPointer(list).advanced(by:offset).assumingMemoryBound(to:MIDIPacket.self)
        for index in 0..<list.pointee.numPackets {
            let dataOffset = MemoryLayout<MIDIPacket>.offset(of: \MIDIPacket.data)!
            let bytes = UnsafeRawBufferPointer(start:UnsafeRawPointer(pointer).advanced(by:dataOffset),count:Int(pointer.pointee.length))
            for byte in bytes {
                if byte >= 0xF8 { continue }
                if byte == 0xF0 { fragment = [byte] }
                else if !fragment.isEmpty {
                    fragment.append(byte)
                    if byte == 0xF7 { messages.append(fragment); fragment = [] }
                    else if fragment.count > 4096 { fragment = [] }
                }
            }
            if index + 1 < list.pointee.numPackets { pointer = UnsafePointer(MIDIPacketNext(pointer)) }
        }
    }
    func drain() -> [[UInt8]] {
        lock.lock(); defer { lock.unlock() }
        let result = messages; messages = []; return result
    }
}

protocol KatanaDeviceIO {
    func writeTemporary(_ blocks: [KatanaBlock]) throws
    func verify(_ blocks: [KatanaBlock]) throws
}

/// Saved-channel access. Kept apart from `KatanaDeviceIO` so a saved-channel write can
/// never pass the temporary-write guard, or lean on it.
protocol KatanaSlotIO: AnyObject {
    /// Throws unless the connected amp is a Katana-50 MkII.
    func confirmSlotDevice() throws
    func read(address: Int, count: Int) throws -> [UInt8]
    func writeSlot(_ blocks: [KatanaBlock], to slot: AmpSlot) throws
}

final class KatanaTransport: KatanaDeviceIO, KatanaSlotIO {
    private var client = MIDIClientRef()
    private var output = MIDIPortRef()
    let source: MIDIEndpointRef
    let destination: MIDIEndpointRef
    private(set) var identified = false
    private let replies = MIDIReplies()
    private(set) var device: UInt8 = 0

    static func mainEndpoints() throws -> (source: MIDIEndpointRef, destination: MIDIEndpointRef) {
        let sources = (0..<MIDIGetNumberOfSources()).map { MIDIGetSource($0) }.filter { name($0) == "KATANA" }
        let destinations = (0..<MIDIGetNumberOfDestinations()).map { MIDIGetDestination($0) }.filter { name($0) == "KATANA" }
        guard let source = sources.first, let destination = destinations.first else {
            throw KatanaError.message("No main KATANA MIDI port. Power on the amp and connect USB.")
        }
        guard sources.count == 1, destinations.count == 1 else {
            throw KatanaError.message("Multiple KATANA MIDI ports found. Connect one Katana at a time.")
        }
        return (source, destination)
    }

    init(source: MIDIEndpointRef, destination: MIDIEndpointRef) throws {
        self.source = source
        self.destination = destination
        let status = MIDIClientCreateWithBlock(("Katana Workbench "+UUID().uuidString) as CFString,&client) { _ in }
        guard status == noErr else { throw KatanaError.message("Cannot open MIDI (\(status)).") }
        var input = MIDIPortRef()
        let buffer = replies
        let inputStatus = MIDIInputPortCreateWithBlock(client,"Katana replies" as CFString,&input) { list,_ in buffer.receive(list) }
        guard inputStatus == noErr else { MIDIClientDispose(client); client = 0; throw KatanaError.message("Cannot listen to the amp.") }
        let connectStatus = MIDIPortConnectSource(input, source, nil)
        let outputStatus = MIDIOutputPortCreate(client, "Katana requests" as CFString, &output)
        guard connectStatus == noErr, outputStatus == noErr else {
            MIDIClientDispose(client)
            client = 0
            throw KatanaError.message("Cannot connect to the KATANA MIDI ports.")
        }
    }
    deinit { if client != 0 { MIDIClientDispose(client) } }
    static func name(_ endpoint: MIDIEndpointRef) -> String {
        var value: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(endpoint,kMIDIPropertyDisplayName,&value)
        return value?.takeRetainedValue() as String? ?? ""
    }
    private func send(_ bytes: [UInt8]) throws {
        guard bytes.count <= 256 else { throw KatanaError.message("MIDI message is too large.") }
        let storage = UnsafeMutableRawPointer.allocate(byteCount:1024,alignment:8)
        defer { storage.deallocate() }
        let list = storage.bindMemory(to:MIDIPacketList.self,capacity:1)
        let packet = MIDIPacketListInit(list)
        bytes.withUnsafeBufferPointer { buffer in
            _ = MIDIPacketListAdd(list,1024,packet,0,bytes.count,buffer.baseAddress!)
        }
        guard MIDISend(output,destination,list) == noErr else { throw KatanaError.message("The MIDI send failed. Check USB.") }
    }
    func identify() throws -> String {
        _ = replies.drain()
        try send([0xF0,0x7E,0x7F,0x06,0x01,0xF7])
        let deadline = Date().addingTimeInterval(3)
        while Date() < deadline {
            Thread.sleep(forTimeInterval:0.02)
            for message in replies.drain() {
                if let model = AmpConnection.model(from:message) {
                    guard message[10] == 5 else { throw KatanaError.message("Direct loading is verified only for Katana-50 MkII.") }
                    device = message[2]
                    identified = true
                    return model
                }
            }
        }
        throw KatanaError.message("The Katana did not answer. Check USB and amp power; close other amp editors and retry.")
    }
    func read(address:Int, count:Int) throws -> [UInt8] {
        guard count > 0, count <= 128 else { throw KatanaError.message("Invalid read length.") }
        _ = replies.drain()
        try send(KatanaProtocol.message(device:device,command:0x11,address:address,data:KatanaProtocol.packed(count)))
        let deadline = Date().addingTimeInterval(2)
        var values: [Int:UInt8] = [:]
        while Date() < deadline {
            Thread.sleep(forTimeInterval:0.02)
            for message in replies.drain() {
                if let (start,data) = try KatanaProtocol.response(message,device:device) {
                    for (offset,value) in data.enumerated() where start+offset >= address && start+offset < address+count { values[start+offset] = value }
                }
            }
            if values.count == count { return (address..<address+count).map { values[$0]! } }
        }
        throw KatanaError.message("Amp read timed out at \(String(address,radix:16)). Check USB before retrying.")
    }
    func snapshot(_ template: [KatanaBlock]) throws -> [KatanaBlock] {
        try template.map { block in
            var data: [UInt8] = []
            for start in stride(from:0,to:block.data.count,by:128) { data += try read(address:block.address+start,count:min(128,block.data.count-start)) }
            return KatanaBlock(key:block.key,address:block.address,data:data)
        }
    }
    nonisolated static func insideTemporary(_ blocks: [KatanaBlock]) -> Bool {
        blocks.allSatisfy { block in
            block.address >= KatanaProtocol.temporary && block.address+block.data.count < KatanaProtocol.temporary+0x10000 && block.data.allSatisfy({ $0 < 128 })
        }
    }
    func writeTemporary(_ blocks: [KatanaBlock]) throws {
        guard Self.insideTemporary(blocks) else { throw KatanaError.message("Refused a write outside temporary tone memory.") }
        try transmit(blocks)
    }
    private func transmit(_ blocks: [KatanaBlock]) throws {
        for block in blocks {
            for start in stride(from:0,to:block.data.count,by:128) {
                let data = Array(block.data[start..<min(start+128,block.data.count)])
                try send(KatanaProtocol.message(device:device,command:0x12,address:block.address+start,data:data))
                Thread.sleep(forTimeInterval:0.08)
            }
        }
    }
    func confirmSlotDevice() throws { _ = try identify() }
    /// Persistent write into one saved channel. Shares nothing with `writeTemporary` but the sender.
    func writeSlot(_ blocks: [KatanaBlock], to slot: AmpSlot) throws {
        guard identified else { throw KatanaError.message("Slot saving needs a Katana-50 MkII. Nothing was sent.") }
        guard SlotStore.fits(blocks, in: slot) else { throw KatanaError.message("Refused a write outside the selected amp slot.") }
        try transmit(blocks)
    }
    func verify(_ blocks: [KatanaBlock]) throws {
        let actual = try snapshot(blocks)
        guard actual == blocks else {
            let differing = zip(actual,blocks).compactMap { readback, expected -> String? in
                guard readback != expected else { return nil }
                let name = expected.key.replacingOccurrences(of: "UserPatch%", with: "")
                let offsets = zip(readback.data, expected.data).enumerated().compactMap { index, pair in
                    pair.0 == pair.1 ? nil : index
                }
                guard name == "Patch_1", !offsets.isEmpty else { return name }
                let details = offsets.prefix(8).map { index in
                    String(format: "%d expected %02X, got %02X", index, expected.data[index], readback.data[index])
                }.joined(separator: "; ")
                let remaining = offsets.count > 8 ? "; and \(offsets.count - 8) more" : ""
                return "Patch_1 (\(details)\(remaining))"
            }
            throw KatanaError.message("The amp did not retain these blocks: \(differing.joined(separator:", ")).")
        }
    }
}
