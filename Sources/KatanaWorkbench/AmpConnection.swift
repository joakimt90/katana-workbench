import Foundation
import CoreMIDI

@MainActor
final class AmpConnection: ObservableObject {
    @Published private(set) var status = "Amp not checked"
    @Published private(set) var detail = "Check the amp before opening Tone Studio. Your local library works without USB."
    @Published private(set) var checking = false
    @Published private(set) var ports: [String] = []
    private var client = MIDIClientRef()
    private var timeout: Task<Void, Never>?
    private var generation = UUID()

    deinit {
        timeout?.cancel()
        if client != 0 { MIDIClientDispose(client) }
    }

    nonisolated static func model(from bytes: [UInt8]) -> String? {
        guard bytes.count >= 15,
              Array(bytes.prefix(2)) == [0xF0, 0x7E],
              Array(bytes[3...9]) == [0x06, 0x02, 0x41, 0x33, 0x03, 0x00, 0x00],
              bytes[14] == 0xF7 else { return nil }
        return [0x05: "Katana-50 MkII", 0x06: "Katana-100 MkII", 0x07: "Katana-100/212 MkII", 0x08: "Katana Head MkII", 0x09: "Katana Artist MkII", 0x0A: "Katana-50 MkII EX", 0x0B: "Katana Artist MkII Head"][Int(bytes[10])]
    }

    func check() {
        guard !checking else { return }
        generation = UUID()
        let attempt = generation
        ports = (0..<MIDIGetNumberOfDestinations()).map { Self.name(MIDIGetDestination($0)) }
            .filter { $0.uppercased().contains("KATANA") }
        guard !ports.isEmpty else {
            status = "No Katana MIDI port"
            detail = "Power on the amp and connect USB, then Check amp again. If it stays missing, check the BOSS driver."
            return
        }
        checking = true
        status = "Checking amp…"
        detail = "Sending a read-only identity request. No tones or saved slots are changed."
        let created = MIDIClientCreateWithBlock("Katana Workbench check" as CFString, &client) { _ in }
        guard created == noErr else { finish("MIDI unavailable", "Could not create a MIDI client (\(created))."); return }
        var input = MIDIPortRef()
        let inputResult = MIDIInputPortCreateWithBlock(client, "Identity reply" as CFString, &input) { [weak self] packets, _ in
            let offset = MemoryLayout<MIDIPacketList>.offset(of: \MIDIPacketList.packet)!
            var pointer = UnsafeRawPointer(packets).advanced(by: offset).assumingMemoryBound(to: MIDIPacket.self)
            for index in 0..<packets.pointee.numPackets {
                let packet = pointer.pointee
                let bytes = withUnsafeBytes(of: packet.data) { Array($0.prefix(Int(packet.length))) }
                if let model = Self.model(from: bytes) {
                    Task { @MainActor [weak self] in
                        guard let self, self.checking, self.generation == attempt else { return }
                        self.finish("\(model) responded", "USB/MIDI communication works. Tone Studio connection and audible playback still need separate verification.")
                    }
                }
                if index + 1 < packets.pointee.numPackets { pointer = UnsafePointer(MIDIPacketNext(pointer)) }
            }
        }
        guard inputResult == noErr else { finish("MIDI input unavailable", "Could not listen for identity replies (\(inputResult))."); return }
        for index in 0..<MIDIGetNumberOfSources() {
            let source = MIDIGetSource(index)
            if Self.name(source).uppercased().contains("KATANA") { MIDIPortConnectSource(input, source, nil) }
        }
        let destinations = (0..<MIDIGetNumberOfDestinations()).map { MIDIGetDestination($0) }
        guard let destination = destinations.first(where: {
            let name = Self.name($0).uppercased()
            return name.contains("KATANA") && !name.contains("DAW")
        }) ?? destinations.first(where: { Self.name($0).uppercased().contains("KATANA") }) else {
            finish("Katana disconnected", "Reconnect USB and Check amp again."); return
        }
        var output = MIDIPortRef()
        let outputResult = MIDIOutputPortCreate(client, "Identity request" as CFString, &output)
        guard outputResult == noErr else { finish("MIDI output unavailable", "Could not send identity request (\(outputResult))."); return }
        var list = MIDIPacketList()
        let request: [UInt8] = [0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
        let result = withUnsafeMutablePointer(to: &list) { pointer -> OSStatus in
            let packet = MIDIPacketListInit(pointer)
            request.withUnsafeBufferPointer { buffer in
                _ = MIDIPacketListAdd(pointer, MemoryLayout<MIDIPacketList>.size, packet, 0, request.count, buffer.baseAddress!)
            }
            return MIDISend(output, destination, pointer)
        }
        guard result == noErr else { finish("MIDI send failed", "Identity request failed (\(result))."); return }
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, let self, self.checking, self.generation == attempt else { return }
            self.finish("Katana port found · no reply", "Check amp power and USB. Quit Tone Studio and retry this check once. A visible MIDI port alone does not prove the amp is responding.")
        }
    }

    private func finish(_ status: String, _ detail: String) {
        self.status = status
        self.detail = detail
        checking = false
        timeout?.cancel()
        timeout = nil
        if client != 0 { MIDIClientDispose(client); client = 0 }
    }

    private static func name(_ object: MIDIObjectRef) -> String {
        var value: Unmanaged<CFString>?
        MIDIObjectGetStringProperty(object, kMIDIPropertyDisplayName, &value)
        return value?.takeRetainedValue() as String? ?? "Unknown"
    }
}
