import Foundation
import CoreMIDI

@MainActor
final class AmpConnection: ObservableObject {
    @Published private(set) var status = "Amp not checked"
    @Published private(set) var detail = "Connect the Katana by USB, then load a downloaded tone directly here."
    @Published private(set) var checking = false
    @Published private(set) var ports: [String] = []
    @Published private(set) var loadedToneID: String?
    @Published private(set) var currentName: String?
    @Published private(set) var controls: [UInt8]?
    @Published private(set) var effects: [String: Bool] = [:]
    @Published private(set) var restoreURL: URL?
    @Published var errorMessage: String?
    @Published var keepVolume: Bool {
        didSet { preferences.set(keepVolume, forKey: "keepChannelVolume") }
    }
    private let preferences: UserDefaults
    private let session: KatanaSession
    private let queue: DispatchQueue
    private let backupFolder: URL
    private var monitorTask: Task<Void, Never>?
    private var backgroundRead = false
    private var operationID = UUID()

    init(backupFolder: URL? = nil, preferences: UserDefaults = .standard) {
        self.preferences = preferences
        self.keepVolume = preferences.object(forKey: "keepChannelVolume") as? Bool ?? true
        let queue = DispatchQueue(label: "KatanaWorkbench.amp.operations")
        self.queue = queue
        self.session = KatanaSession(queue: queue)
        self.backupFolder = backupFolder ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("KatanaWorkbench/Backups",isDirectory:true)
        restoreURL = Self.latestBackup(in:self.backupFolder)
    }

    deinit { monitorTask?.cancel() }

    nonisolated static func model(from bytes: [UInt8]) -> String? {
        guard bytes.count >= 15,
              Array(bytes.prefix(2)) == [0xF0, 0x7E],
              Array(bytes[3...9]) == [0x06, 0x02, 0x41, 0x33, 0x03, 0x00, 0x00],
              bytes[14] == 0xF7 else { return nil }
        return [0x05: "Katana-50 MkII", 0x06: "Katana-100 MkII", 0x07: "Katana-100/212 MkII", 0x08: "Katana Head MkII", 0x09: "Katana Artist MkII", 0x0A: "Katana-50 MkII EX", 0x0B: "Katana Artist MkII Head"][Int(bytes[10])]
    }


    private struct Result {
        let name: String
        let controls: [UInt8]
        let message: String
        var backup: URL?
        var effects: [String: Bool] = [:]
        var newConnection = false
    }
    nonisolated static let effectOffsets: [(String,Int)] = [("Booster",0x10),("MOD",0x100),("FX",0x300),("Delay",0x500),("Reverb",0x540)]
    nonisolated private static func effectState(_ wire: KatanaTransport) throws -> [String:Bool] {
        var values: [String:Bool] = [:]
        for (name,offset) in effectOffsets { values[name] = try wire.read(address:KatanaProtocol.temporary+KatanaProtocol.address(offset),count:1)[0] != 0 }
        return values
    }

    private func perform(
        reportErrors: Bool = true, toneID: String? = nil, automatic: Bool = false,
        _ operation: @escaping (KatanaTransport) throws -> Result
    ) {
        guard !checking else { return }
        if automatic {
            guard !backgroundRead else { return }
            backgroundRead = true
            if status == "Amp not checked" { status = "Looking for Katana…" }
        } else {
            operationID = UUID()
            checking = true
            errorMessage = nil
            status = "Working with amp…"
        }
        let id = operationID
        let session = self.session
        let availablePorts = (0..<MIDIGetNumberOfDestinations()).map { KatanaTransport.name(MIDIGetDestination($0)) }
            .filter { $0.uppercased().contains("KATANA") }
        if ports != availablePorts { ports = availablePorts }
        Task {
            defer {
                if automatic { backgroundRead = false } else { checking = false }
            }
            do {
                let result: Result = try await withCheckedThrowingContinuation { continuation in
                    queue.async {
                        do { continuation.resume(returning: try operation(session.connect())) }
                        catch { session.disconnect(); continuation.resume(throwing: error) }
                    }
                }
                guard id == operationID else { return }
                let sameTone = currentName == result.name && controls == result.controls && effects == result.effects
                if !automatic || !sameTone || result.newConnection {
                    loadedToneID = toneID
                    currentName = result.name
                    controls = result.controls
                    effects = result.effects
                    status = "\(result.name) · verified on amp"
                    detail = result.message
                }
                if let url = result.backup { restoreURL = url }
            } catch {
                guard id == operationID else { return }
                loadedToneID = nil
                currentName = nil
                controls = nil
                effects = [:]
                detail = error.localizedDescription
                if !automatic { restoreURL = Self.latestBackup(in: backupFolder) }
                status = reportErrors ? "Amp operation failed" : "Offline · reconnecting automatically"
                if reportErrors { errorMessage = error.localizedDescription }
            }
        }
    }

    func startMonitoring() {
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { break }
                self?.readAmp(automatic: true, reportErrors: false, confirmModel: false)
                do { try await Task.sleep(for: .seconds(2)) }
                catch { break }
            }
        }
    }

    func check(reportErrors: Bool = true) {
        readAmp(automatic: false, reportErrors: reportErrors, confirmModel: true)
    }

    private func readAmp(automatic: Bool, reportErrors: Bool, confirmModel: Bool) {
        perform(reportErrors: reportErrors, automatic: automatic) { wire in
            let newConnection = !wire.identified
            if confirmModel || newConnection { _ = try wire.identify() }
            let name = try wire.read(address: KatanaProtocol.temporary, count: 16)
            let controls = try wire.read(address: KatanaProtocol.temporary + 16, count: 72)
            return Result(name: String(decoding: name, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                controls: controls, message: "Read directly from Katana-50 MkII. No settings changed.",
                effects: try Self.effectState(wire), newConnection: newConnection)
        }
    }

    func load(_ bytes: Data, tone: Int, toneID: String) {
        let folder = backupFolder
        let preserveVolume = keepVolume
        perform(toneID: toneID) { wire in
            let requested = try KatanaProtocol.blocks(from:bytes,tone:tone)
            let adapted = KatanaProtocol.adaptedFor50(requested)
            _ = try wire.identify()
            let previous = try wire.snapshot(adapted)
            let target = try KatanaProtocol.preservingChannelVolume(adapted, from: previous, enabled: preserveVolume)
            let volumeMessage = preserveVolume ? " Channel volume kept at \(target.first { $0.key == "UserPatch%Patch_0" }!.data[KatanaProtocol.channelVolumeOffset])." : " Preset channel volume applied."
            let backup = try Self.save(previous,in:folder)
            try Self.apply(target,previous:previous,wire:wire,backup:backup)
            let controls = try wire.read(address:KatanaProtocol.temporary+16,count:72)
            return Result(name:KatanaProtocol.name(in:target),controls:controls,
                message:"Loaded into temporary memory and read back successfully." + volumeMessage + " Saved channels are unchanged. Send/Return is off for the Katana-50 MkII.",backup:backup,effects:try Self.effectState(wire))
        }
    }

    func restore() {
        guard let url = restoreURL else { return }
        let folder = backupFolder
        perform { wire in
            let backup = try JSONDecoder().decode(KatanaBackup.self,from:Data(contentsOf:url))
            try Self.validateBackup(backup)
            _ = try wire.identify()
            let previous = try wire.snapshot(backup.blocks)
            let undo = try Self.save(previous,in:folder)
            try Self.apply(backup.blocks,previous:previous,wire:wire,backup:undo)
            let controls = try wire.read(address:KatanaProtocol.temporary+16,count:72)
            return Result(name:backup.name,controls:controls,message:"Previous temporary tone restored and verified. Saved channels are unchanged.",backup:undo,effects:try Self.effectState(wire))
        }
    }

    func setControl(offset:Int, value:Int) {
        guard [18,20,21,22,23,24].contains(offset), (0...100).contains(value) else { return }
        perform { wire in
            _ = try wire.identify()
            let address = KatanaProtocol.temporary+16+offset
            let old = try wire.read(address:address,count:1)
            let block = KatanaBlock(key:"control",address:address,data:[UInt8(value)])
            do { try wire.writeTemporary([block]); try wire.verify([block]) }
            catch {
                let originalError = error
                do { try wire.writeTemporary([KatanaBlock(key:"control",address:address,data:old)]); try wire.verify([KatanaBlock(key:"control",address:address,data:old)]) }
                catch { throw KatanaError.message("Control change failed, and its previous value could not be restored: \(error.localizedDescription)") }
                throw originalError
            }
            let name = try wire.read(address:KatanaProtocol.temporary,count:16)
            let controls = try wire.read(address:KatanaProtocol.temporary+16,count:72)
            return Result(name:String(decoding:name,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines),controls:controls,message:"Control change read back successfully. This changes only the temporary tone.",effects:try Self.effectState(wire))
        }
    }

    func setEffect(_ name:String, enabled:Bool) {
        guard let offset = Self.effectOffsets.first(where:{$0.0 == name})?.1 else { return }
        perform { wire in
            _ = try wire.identify()
            let address = KatanaProtocol.temporary+KatanaProtocol.address(offset)
            let previous = KatanaBlock(key:name,address:address,data:try wire.read(address:address,count:1))
            let target = KatanaBlock(key:name,address:address,data:[enabled ? 1 : 0])
            do { try wire.writeTemporary([target]); try wire.verify([target]) }
            catch {
                let failure = error
                do { try wire.writeTemporary([previous]); try wire.verify([previous]) }
                catch { throw KatanaError.message("Effect change failed and its previous switch state could not be restored.") }
                throw failure
            }
            let nameBytes = try wire.read(address:KatanaProtocol.temporary,count:16)
            let controls = try wire.read(address:KatanaProtocol.temporary+16,count:72)
            return Result(name:String(decoding:nameBytes,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines),controls:controls,
                message:"Effect switch read back successfully. This changes only the temporary tone.",effects:try Self.effectState(wire))
        }
    }

    nonisolated static func apply(_ target:[KatanaBlock], previous:[KatanaBlock], wire:KatanaDeviceIO, backup:URL) throws {
        do { try wire.writeTemporary(target); try wire.verify(target) }
        catch {
            let failure = error.localizedDescription
            do { try wire.writeTemporary(previous); try wire.verify(previous) }
            catch { throw KatanaError.message("Transfer failed and automatic restore could not be verified. Reconnect USB and use backup at \(backup.path). \(error.localizedDescription)") }
            throw KatanaError.message("Transfer failed; the previous tone was restored and verified. \(failure)")
        }
    }

    nonisolated private static func save(_ blocks:[KatanaBlock], in folder:URL) throws -> URL {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        let url = folder.appendingPathComponent("temporary-"+String(Int(Date().timeIntervalSince1970))+"-"+UUID().uuidString+".json")
        let backup = KatanaBackup(createdAt:Date(),name:KatanaProtocol.name(in:blocks),blocks:blocks)
        try JSONEncoder().encode(backup).write(to:url,options:.atomic)
        let check = try JSONDecoder().decode(KatanaBackup.self,from:Data(contentsOf:url))
        guard check.blocks == blocks else { throw KatanaError.message("Backup verification failed. Nothing was loaded.") }
        return url
    }

    nonisolated static func validateBackup(_ backup:KatanaBackup) throws {
        guard !backup.blocks.isEmpty, Set(backup.blocks.map(\.key)).count == backup.blocks.count else { throw KatanaError.message("Empty backup.") }
        for block in backup.blocks {
            guard let spec = KatanaProtocol.specifications.first(where:{ "UserPatch%"+$0.0 == block.key }),
                  block.address == KatanaProtocol.temporary+KatanaProtocol.address(spec.1),
                  spec.2.contains(block.data.count), block.data.allSatisfy({ $0 < 128 }) else { throw KatanaError.message("Backup contains invalid parameters. Nothing was sent.") }
        }
    }

    nonisolated private static func latestBackup(in folder:URL) -> URL? {
        guard let urls = try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:[.contentModificationDateKey]) else { return nil }
        return urls.filter { $0.lastPathComponent.hasPrefix("temporary-") && $0.pathExtension == "json" }
            .sorted {
                let first = (try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let second = (try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                return first > second
            }.first
    }
}

private final class KatanaSession: @unchecked Sendable {
    private let queue: DispatchQueue
    private var transport: KatanaTransport?
    init(queue: DispatchQueue) { self.queue = queue }
    func connect() throws -> KatanaTransport {
        dispatchPrecondition(condition: .onQueue(queue))
        let endpoints = try KatanaTransport.mainEndpoints()
        if let transport, transport.source == endpoints.source, transport.destination == endpoints.destination {
            return transport
        }
        transport = nil
        let connection = try KatanaTransport(source: endpoints.source, destination: endpoints.destination)
        transport = connection
        return connection
    }
    func disconnect() {
        dispatchPrecondition(condition: .onQueue(queue))
        transport = nil
    }
}
