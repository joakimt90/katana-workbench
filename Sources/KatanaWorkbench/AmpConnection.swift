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
    @Published private(set) var restoreName: String?
    @Published private(set) var restoreDate: Date?
    @Published private(set) var issue: ConnectionIssue?
    @Published private(set) var notice: String?
    @Published private(set) var slotNames: [AmpSlot: String] = [:]
    @Published private(set) var slotSave: SlotStore.Saved?
    @Published private(set) var slotSaveProven: Bool
    @Published private(set) var patch1AuditProgress: String?
    @Published private(set) var patch1AuditRecords: [Patch1AuditRecord] = []
    @Published private(set) var fullToneAuditProgress: String?
    @Published private(set) var fullToneAuditRecords: [FullToneAuditRecord] = []
    @Published var errorMessage: String?
    @Published var keepVolume: Bool {
        didSet { preferences.set(keepVolume, forKey: "keepChannelVolume") }
    }
    @Published var quietLoad = true
    @Published private(set) var operationLabel: String?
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
        self.slotSaveProven = preferences.bool(forKey: "slotSaveProven")
        let queue = DispatchQueue(label: "KatanaWorkbench.amp.operations")
        self.queue = queue
        self.session = KatanaSession(queue: queue)
        self.backupFolder = backupFolder ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
            .appendingPathComponent("KatanaWorkbench/Backups",isDirectory:true)
        setRestore(Self.latestBackup(in: self.backupFolder))
    }

    deinit { monitorTask?.cancel() }

    var canLoad: Bool { currentName != nil && !checking }

    enum SlotGate: Equatable {
        case ready, offline, busy
        var line: String {
            switch self {
            case .ready: ""
            case .offline: "Connect the amp to use saved channels"
            case .busy: "Working with amp…"
            }
        }
    }
    nonisolated static func slotGate(connected: Bool, busy: Bool) -> SlotGate { busy ? .busy : connected ? .ready : .offline }
    var slotGate: SlotGate { Self.slotGate(connected: currentName != nil, busy: checking) }

    var stateLine: String {
        if checking { return "Working with amp…" }
        if let issue { return issue.line }
        if let notice { return notice }
        return currentName != nil ? "Katana connected" : status
    }

    private func setRestore(_ url: URL?) {
        restoreURL = url
        let summary = url.flatMap { try? Self.backupSummary(at: $0) }
        restoreName = summary?.name
        restoreDate = summary?.createdAt
    }

    nonisolated static func backupSummary(at url: URL) throws -> (name: String, createdAt: Date) {
        let backup = try JSONDecoder().decode(KatanaBackup.self, from: Data(contentsOf: url))
        return (backup.name, backup.createdAt)
    }

    nonisolated static func backupStamp(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.day, .month, .hour, .minute], from: date)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        guard !calendar.isDate(date, inSameDayAs: now) else { return time }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return "\(parts.day ?? 0) \(months[(parts.month ?? 1) - 1]) \(time)"
    }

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
        var notice: String? = nil
        var slots: [AmpSlot: String]? = nil
        var slotSave: SlotStore.Saved? = nil
        var patch1AuditRecords: [Patch1AuditRecord]? = nil
        var fullToneAuditRecords: [FullToneAuditRecord]? = nil
    }
    nonisolated static let effectOffsets: [(String,Int)] = [("Booster",0x10),("MOD",0x100),("FX",0x300),("Delay",0x500),("Reverb",0x540)]
    nonisolated private static func effectState(_ wire: KatanaTransport) throws -> [String:Bool] {
        var values: [String:Bool] = [:]
        for (name,offset) in effectOffsets { values[name] = try wire.read(address:KatanaProtocol.temporary+KatanaProtocol.address(offset),count:1)[0] != 0 }
        return values
    }

    private func perform(
        reportErrors: Bool = true, toneID: String? = nil, automatic: Bool = false, label: String? = nil,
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
            operationLabel = label ?? (toneID == nil ? "Working with amp…" : "Quietly loading tone…")
            errorMessage = nil
            issue = nil
            notice = nil
            status = "Working with amp…"
        }
        let id = operationID
        let session = self.session
        let availablePorts = (0..<MIDIGetNumberOfDestinations()).map { KatanaTransport.name(MIDIGetDestination($0)) }
            .filter { $0.uppercased().contains("KATANA") }
        if ports != availablePorts { ports = availablePorts }
        Task {
            defer {
                if automatic { backgroundRead = false } else {
                    checking = false
                    operationLabel = nil
                    if label != nil {
                        patch1AuditProgress = nil
                        fullToneAuditProgress = nil
                    }
                }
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
                if let url = result.backup { setRestore(url) }
                if let slots = result.slots { slotNames = slots }
                if let save = result.slotSave {
                    slotSave = save
                    slotSaveProven = true
                    preferences.set(true, forKey: "slotSaveProven")
                }
                if let records = result.patch1AuditRecords {
                    patch1AuditRecords = records
                    patch1AuditProgress = nil
                }
                if let records = result.fullToneAuditRecords {
                    fullToneAuditRecords = records
                    fullToneAuditProgress = nil
                }
                if issue != nil { issue = nil }
                if automatic {
                    if !sameTone || result.newConnection { notice = nil }
                } else {
                    notice = result.notice
                }
            } catch {
                guard id == operationID else { return }
                loadedToneID = nil
                currentName = nil
                controls = nil
                effects = [:]
                detail = error.localizedDescription
                notice = nil
                if !automatic { setRestore(Self.latestBackup(in: backupFolder)) }
                let failure = ConnectionIssue(message: error.localizedDescription)
                if issue != failure { issue = failure }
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
        let useQuietLoad = quietLoad
        perform(toneID: toneID) { wire in
            let requested = try KatanaProtocol.blocks(from:bytes,tone:tone)
            let adapted = KatanaProtocol.adaptedFor50(requested)
            _ = try wire.identify()
            let previous = try wire.snapshot(adapted)
            let target = try KatanaProtocol.preservingChannelVolume(adapted, from: previous, enabled: preserveVolume)
            let keptVolume = preserveVolume ? target.first { $0.key == "UserPatch%Patch_0" }!.data[KatanaProtocol.channelVolumeOffset] : nil
            let volumeMessage = keptVolume.map { " Channel volume kept at \($0)." } ?? " Preset channel volume applied."
            let backup = try Self.save(previous,in:folder)
            if useQuietLoad {
                let volume = target.first { $0.key == "UserPatch%Patch_0" }!.data[KatanaProtocol.channelVolumeOffset]
                try Self.applyQuietly(target, previous: previous, finalVolume: volume, wire: wire, backup: backup)
            } else {
                try Self.apply(target,previous:previous,wire:wire,backup:backup)
            }
            let controls = try wire.read(address:KatanaProtocol.temporary+16,count:72)
            return Result(name:KatanaProtocol.name(in:target),controls:controls,
                message:"Loaded into temporary memory and read back successfully." + volumeMessage + " Saved channels are unchanged. Send/Return is off for the Katana-50 MkII.",backup:backup,effects:try Self.effectState(wire),
                notice:keptVolume.map { "Loaded · volume kept at \($0)" } ?? "Loaded · preset volume applied")
        }
    }

    func auditPatch1(_ groups: [TonePatch1Group]) {
        guard canLoad, !groups.isEmpty else { return }
        patch1AuditProgress = "Preparing temporary-tone backup…"
        let progress: (Int, Int) -> Void = { [weak self] current, total in
            Task { @MainActor in self?.patch1AuditProgress = "Checking Patch_1 payload \(current) of \(total)…" }
        }
        let folder = backupFolder
        perform(toneID: loadedToneID, label: "Quietly checking Patch_1…") { wire in
            _ = try wire.identify()
            let templates = [
                KatanaBlock(key: "UserPatch%PatchName", address: KatanaProtocol.temporary, data: Array(repeating: 0, count: 16)),
                KatanaBlock(key: "UserPatch%Patch_0", address: KatanaProtocol.temporary + KatanaProtocol.address(0x0010), data: Array(repeating: 0, count: 72)),
                KatanaBlock(key: "UserPatch%Patch_1", address: KatanaProtocol.temporary + KatanaProtocol.address(0x0540), data: Array(repeating: 0, count: 91))
            ]
            let previous = try wire.snapshot(templates)
            let backup = try Self.save(previous, in: folder)
            let records = try Self.applyPatch1Audit(groups, original: previous, wire: wire, backup: backup, progress: progress)
            let name = try wire.read(address: KatanaProtocol.temporary, count: 16)
            let controls = try wire.read(address: KatanaProtocol.temporary + 16, count: 72)
            let failed = records.filter { $0.status != .retained }.count
            let notRun = groups.count - records.count
            let summary = "Patch_1 readback checked \(records.count) of \(groups.count) unique payloads; \(failed) were not confirmed. The original temporary tone and volume were restored and verified. Saved channels were not changed."
            let detail = notRun == 0 ? summary : "\(summary) \(notRun) payloads were not run after an amp communication problem."
            return Result(name: String(decoding: name, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines),
                controls: controls, message: detail, effects: try Self.effectState(wire),
                notice: notRun == 0 ? "Patch_1 check complete · temporary tone restored" : "Patch_1 check stopped · temporary tone restored",
                patch1AuditRecords: records)
        }
    }

    func auditFullTones(_ groups: [ToneFullAuditGroup]) {
        guard canLoad, !groups.isEmpty else { return }
        fullToneAuditProgress = "Preparing full-tone backup…"
        let progress: (Int, Int) -> Void = { [weak self] current, total in
            Task { @MainActor in self?.fullToneAuditProgress = "Quietly checking full tone \(current) of \(total)…" }
        }
        let folder = backupFolder
        perform(toneID: loadedToneID, label: "Quietly checking full tones…") { wire in
            _ = try wire.identify()
            let templates = try Self.fullToneAuditTemplates(groups)
            let original = try wire.snapshot(templates)
            let backup = try Self.save(original, in: folder)
            let records = try Self.applyFullToneAudit(groups, original: original, wire: wire, backup: backup, progress: progress)
            let name = KatanaProtocol.name(in: original)
            let controls = try wire.read(address: KatanaProtocol.temporary + 16, count: 72)
            let verified = records.filter { $0.status == .verified }.count
            let rejected = records.filter { $0.status == .rejected }.count
            let incomplete = groups.count - records.count
            let summary = "Full-tone readback checked \(records.count) of \(groups.count) unique converted tones: \(verified) verified, \(rejected) not retained. The original temporary tone and volume were restored and verified. Saved channels were not changed."
            let message = incomplete == 0 ? summary : "\(summary) The remaining \(incomplete) tones were not run after an amp communication problem."
            return Result(name: name, controls: controls, message: message, effects: try Self.effectState(wire),
                notice: incomplete == 0 ? "Full-tone check complete · original tone restored" : "Full-tone check stopped · original tone restored",
                fullToneAuditRecords: records)
        }
    }

    /// Reads the four saved names. Changes nothing on the amp.
    func readSlots() {
        perform(toneID: loadedToneID) { wire in
            _ = try wire.confirmSlotDevice()
            var names: [AmpSlot: String] = [:]
            for slot in AmpSlot.allCases { names[slot] = try SlotStore.name(of: slot, wire: wire) }
            return try Self.unchangedResult(wire, message: "Saved channel names read from the amp. Nothing was changed.", notice: nil, slots: names)
        }
    }

    /// Overwrites one saved channel for good. Only the save sheet calls this, after the owner confirms.
    /// The playing tone is not touched and no library tone is marked as heard on the amp.
    /// Returns false, sending nothing, when the amp is offline or busy.
    @discardableResult
    func saveToSlot(_ blocks: [KatanaBlock], slot: AmpSlot) -> Bool {
        guard slotGate == .ready else { return false }
        let folder = backupFolder
        let known = slotNames
        perform(toneID: loadedToneID) { wire in
            let saved = try SlotStore.save(blocks, to: slot, wire: wire, backupFolder: folder)
            var names = known
            names[slot] = SlotStore.name(in: blocks)
            return try Self.unchangedResult(wire,
                message: "Saved to \(slot.title) and read back from the amp. The playing tone is unchanged. The previous tone “\(saved.previousName)” is kept in a backup.",
                notice: "Saved to \(slot.title) · read back", slots: names, slotSave: saved)
        }
        return true
    }

    var slotBackupFolder: URL { backupFolder }

    nonisolated private static func unchangedResult(_ wire: KatanaTransport, message: String, notice: String?,
                                                    slots: [AmpSlot: String]? = nil, slotSave: SlotStore.Saved? = nil) throws -> Result {
        let name = try wire.read(address: KatanaProtocol.temporary, count: 16)
        let controls = try wire.read(address: KatanaProtocol.temporary + 16, count: 72)
        return Result(name: String(decoding: name, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines), controls: controls,
                      message: message, effects: try effectState(wire), notice: notice, slots: slots, slotSave: slotSave)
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
            return Result(name:backup.name,controls:controls,message:"Previous temporary tone restored and verified. Saved channels are unchanged.",backup:undo,effects:try Self.effectState(wire),notice:"Previous tone restored")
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

    nonisolated static func applyQuietly(_ target: [KatanaBlock], previous: [KatanaBlock], finalVolume: UInt8, wire: KatanaDeviceIO, backup: URL) throws {
        guard let patchIndex = target.firstIndex(where: { $0.key == "UserPatch%Patch_0" }),
              target[patchIndex].data.count > KatanaProtocol.channelVolumeOffset,
              previous.contains(where: { $0.key == "UserPatch%Patch_0" }) else {
            throw KatanaError.message("Could not prepare quiet load. Nothing was sent.")
        }
        var quietTarget = target
        quietTarget[patchIndex].data[KatanaProtocol.channelVolumeOffset] = 0
        let address = target[patchIndex].address + KatanaProtocol.channelVolumeOffset
        let silence = KatanaBlock(key: "channel volume", address: address, data: [0])
        let finish = KatanaBlock(key: "channel volume", address: address, data: [finalVolume])
        do {
            try wire.writeTemporary([silence]); try wire.verify([silence])
            try wire.writeTemporary(quietTarget); try wire.verify(quietTarget)
            try wire.writeTemporary([finish]); try wire.verify([finish])
        } catch {
            let failure = error.localizedDescription
            do { try wire.writeTemporary(previous); try wire.verify(previous) }
            catch { throw KatanaError.message("Quiet load failed and automatic restore could not be verified. Reconnect USB and use backup at \(backup.path). \(error.localizedDescription)") }
            throw KatanaError.message("Quiet load failed; the previous tone was restored and verified. \(failure)")
        }
    }

    nonisolated static func applyPatch1Audit(
        _ groups: [TonePatch1Group], original: [KatanaBlock], wire: KatanaDeviceIO,
        backup: URL, now: Date = Date(), progress: ((Int, Int) -> Void)? = nil
    ) throws -> [Patch1AuditRecord] {
        let patch0Key = "UserPatch%Patch_0"
        let patch1Key = "UserPatch%Patch_1"
        let expectedPatch1Address = KatanaProtocol.temporary + KatanaProtocol.address(0x0540)
        guard let originalPatch0 = original.first(where: { $0.key == patch0Key }),
              originalPatch0.data.count == 72,
              originalPatch0.address == KatanaProtocol.temporary + 16,
              let originalPatch1 = original.first(where: { $0.key == patch1Key }),
              originalPatch1.data.count == 91,
              originalPatch1.address == expectedPatch1Address,
              originalPatch0.data[KatanaProtocol.channelVolumeOffset] <= 100,
              !groups.isEmpty,
              Set(groups.map(\.payloadHash)).count == groups.count,
              groups.allSatisfy({ $0.block.key == patch1Key && $0.block.address == expectedPatch1Address &&
                  $0.block.data.count == 91 && $0.block.data.allSatisfy({ $0 < 128 }) &&
                  ToneFileAudit.digest($0.block.data) == $0.payloadHash }) else {
            throw KatanaError.message("Patch_1 audit inputs failed validation. Nothing was sent.")
        }

        let originalVolume = KatanaBlock(key: patch0Key,
            address: originalPatch0.address + KatanaProtocol.channelVolumeOffset,
            data: [originalPatch0.data[KatanaProtocol.channelVolumeOffset]])
        let silentVolume = KatanaBlock(key: patch0Key, address: originalVolume.address, data: [0])
        do {
            try wire.writeTemporary([silentVolume])
            try wire.verify([silentVolume])
        } catch {
            let failure = error.localizedDescription
            do { try wire.writeTemporary([originalVolume]); try wire.verify([originalVolume]) }
            catch { throw KatanaError.message("Could not mute the amp for the Patch_1 check or restore its volume. Use backup at \(backup.path). \(error.localizedDescription)") }
            throw KatanaError.message("Patch_1 check did not start; the original volume was restored. \(failure)")
        }

        var records: [Patch1AuditRecord] = []
        for (index, group) in groups.enumerated() {
            progress?(index + 1, groups.count)
            var candidateError: String?
            let deviceBlock = KatanaProtocol.adaptedFor50([group.block])[0]
            do {
                try wire.writeTemporary([deviceBlock])
                try wire.verify([deviceBlock])
            } catch {
                candidateError = error.localizedDescription
            }

            do {
                try wire.writeTemporary([originalPatch1])
                try wire.verify([originalPatch1])
            } catch {
                throw KatanaError.message("Patch_1 check could not restore the original tone. Use backup at \(backup.path). \(error.localizedDescription)")
            }

            if let candidateError {
                let isMismatch = candidateError.hasPrefix("The amp did not retain these blocks: Patch_1")
                let status: Patch1AuditRecord.Status = isMismatch ? .notRetained : .inconclusive
                records.append(Patch1AuditRecord(payloadHash: group.payloadHash,
                    representativeTone: group.representativeTone, status: status,
                    details: candidateError, testedAt: now, auditVersion: ToneFileAudit.patch1AuditVersion))
                if !isMismatch { break }
            } else {
                records.append(Patch1AuditRecord(payloadHash: group.payloadHash,
                    representativeTone: group.representativeTone, status: .retained,
                    details: "The amp retained all 91 Katana-50-adjusted Patch_1 bytes. This checks the block only, not the full tone or its sound.",
                    testedAt: now, auditVersion: ToneFileAudit.patch1AuditVersion))
            }
        }

        do {
            try wire.writeTemporary([originalPatch1])
            try wire.verify([originalPatch1])
            try wire.writeTemporary([originalVolume])
            try wire.verify([originalVolume])
        } catch {
            throw KatanaError.message("Patch_1 check could not restore and verify the original temporary tone and volume. Use backup at \(backup.path). \(error.localizedDescription)")
        }
        return records
    }

    nonisolated static func fullToneAuditTemplates(_ groups: [ToneFullAuditGroup]) throws -> [KatanaBlock] {
        var byKey: [String: KatanaBlock] = [:]
        for group in groups {
            let adapted = KatanaProtocol.adaptedFor50(group.blocks)
            guard !adapted.isEmpty, ToneFileAudit.fullToneDigest(adapted) == group.payloadHash,
                  Set(adapted.map(\.key)).count == adapted.count else {
                throw KatanaError.message("Full-tone audit inputs failed validation. Nothing was sent.")
            }
            for block in adapted {
                let name = block.key.replacingOccurrences(of: "UserPatch%", with: "")
                guard let spec = KatanaProtocol.specifications.first(where: { $0.0 == name }),
                      block.address == KatanaProtocol.temporary + KatanaProtocol.address(spec.1),
                      spec.2.contains(block.data.count), block.data.allSatisfy({ $0 < 128 }) else {
                    throw KatanaError.message("Full-tone audit inputs failed validation. Nothing was sent.")
                }
                if let prior = byKey[block.key] {
                    guard prior.address == block.address else {
                        throw KatanaError.message("Full-tone audit inputs contain conflicting block addresses. Nothing was sent.")
                    }
                    if prior.data.count < block.data.count {
                        byKey[block.key] = KatanaBlock(key: block.key, address: block.address,
                            data: Array(repeating: 0, count: block.data.count))
                    }
                } else {
                    byKey[block.key] = KatanaBlock(key: block.key, address: block.address,
                        data: Array(repeating: 0, count: block.data.count))
                }
            }
        }
        guard byKey["UserPatch%PatchName"] != nil, byKey["UserPatch%Patch_0"]?.data.count == 72 else {
            throw KatanaError.message("Full-tone audit is missing required baseline blocks. Nothing was sent.")
        }
        return byKey.values.sorted { $0.address < $1.address }
    }

    nonisolated static func applyFullToneAudit(
        _ groups: [ToneFullAuditGroup], original: [KatanaBlock], wire: KatanaDeviceIO,
        backup: URL, now: Date = Date(), progress: ((Int, Int) -> Void)? = nil
    ) throws -> [FullToneAuditRecord] {
        let patch0Key = "UserPatch%Patch_0"
        guard !groups.isEmpty, Set(groups.map(\.payloadHash)).count == groups.count,
              Set(original.map(\.key)).count == original.count,
              let originalPatch0 = original.first(where: { $0.key == patch0Key }),
              originalPatch0.address == KatanaProtocol.temporary + 16,
              originalPatch0.data.count == 72,
              originalPatch0.data[KatanaProtocol.channelVolumeOffset] <= 100,
              groups.allSatisfy({ group in
                  let adapted = KatanaProtocol.adaptedFor50(group.blocks)
                  return !adapted.isEmpty && ToneFileAudit.fullToneDigest(adapted) == group.payloadHash &&
                      adapted.contains(where: { $0.key == "UserPatch%PatchName" }) &&
                      adapted.contains(where: { $0.key == patch0Key && $0.data.count == 72 })
              }) else {
            throw KatanaError.message("Full-tone audit inputs failed validation. Nothing was sent.")
        }

        let originalVolume = KatanaBlock(key: patch0Key,
            address: originalPatch0.address + KatanaProtocol.channelVolumeOffset,
            data: [originalPatch0.data[KatanaProtocol.channelVolumeOffset]])
        var quietOriginal = original
        guard let originalPatchIndex = quietOriginal.firstIndex(where: { $0.key == patch0Key }) else {
            throw KatanaError.message("Full-tone audit baseline is missing channel volume. Nothing was sent.")
        }
        quietOriginal[originalPatchIndex].data[KatanaProtocol.channelVolumeOffset] = 0

        func restoreOriginal() throws {
            try wire.writeTemporary(quietOriginal)
            try wire.verify(quietOriginal)
            try wire.writeTemporary([originalVolume])
            try wire.verify([originalVolume])
        }

        var records: [FullToneAuditRecord] = []
        for (index, group) in groups.enumerated() {
            progress?(index + 1, groups.count)
            var target = KatanaProtocol.adaptedFor50(group.blocks)
            guard let patchIndex = target.firstIndex(where: { $0.key == patch0Key }),
                  target[patchIndex].data.count == 72 else {
                throw KatanaError.message("Full-tone audit inputs are missing channel volume. Nothing was sent.")
            }
            target[patchIndex].data[KatanaProtocol.channelVolumeOffset] = 0
            let silentVolume = KatanaBlock(key: patch0Key,
                address: originalVolume.address, data: [0])
            var candidateError: String?
            do {
                try wire.writeTemporary([silentVolume])
                try wire.verify([silentVolume])
                try wire.writeTemporary(target)
                try wire.verify(target)
            } catch {
                candidateError = error.localizedDescription
            }

            do { try restoreOriginal() }
            catch {
                throw KatanaError.message("Full-tone check could not restore the original temporary tone and volume. Use backup at \(backup.path). \(error.localizedDescription)")
            }

            if let candidateError {
                let mismatch = candidateError.hasPrefix("The amp did not retain these blocks:")
                let status: FullToneAuditRecord.Status = mismatch ? .rejected : .inconclusive
                records.append(FullToneAuditRecord(payloadHash: group.payloadHash,
                    representativeTone: group.representativeTone, status: status, details: candidateError,
                    testedAt: now, auditVersion: ToneFileAudit.fullToneAuditVersion))
                if !mismatch { break }
            } else {
                records.append(FullToneAuditRecord(payloadHash: group.payloadHash,
                    representativeTone: group.representativeTone, status: .verified,
                    details: "All adapted tone blocks were retained by the amp. This does not confirm sound quality.",
                    testedAt: now, auditVersion: ToneFileAudit.fullToneAuditVersion))
            }
        }
        return records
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

enum ConnectionIssue: Equatable {
    case unplugged, multipleAmps, wrongModel, noAnswer, midi, refused, other
    case loadFailed(restored: Bool), controlFailed(restored: Bool), slotSaveFailed

    init(message: String) {
        let rules: [(String, Self)] = [
            ("Slot save failed", .slotSaveFailed), ("Slot save could not be verified", .slotSaveFailed),
            ("Slot saving needs a Katana", .refused),
            ("Transfer failed and automatic restore could not be verified", .loadFailed(restored: false)),
            ("Transfer failed", .loadFailed(restored: true)),
            ("Control change failed", .controlFailed(restored: false)),
            ("Effect change failed", .controlFailed(restored: false)),
            ("Patch_1 check could not restore", .loadFailed(restored: false)),
            ("Patch_1 audit inputs", .refused),
            ("Fx(1) has", .refused),
            ("The amp did not retain", .controlFailed(restored: true)),
            ("Could not preserve channel volume", .refused), ("Backup verification failed", .refused),
            ("Empty backup", .refused), ("Backup contains invalid", .refused), ("Refused a write outside", .refused),
            ("Load requires a Katana", .refused), ("The selected tone is missing", .refused),
            ("This preset contains unsupported", .refused), ("Invalid parameter bytes", .refused),
            ("This tone is incomplete", .refused),
            ("No main KATANA MIDI port", .unplugged), ("Multiple KATANA MIDI ports", .multipleAmps),
            ("Direct loading is verified only", .wrongModel),
            ("The Katana did not answer", .noAnswer), ("Amp read timed out", .noAnswer),
            ("The MIDI send failed", .noAnswer), ("The amp returned a bad MIDI checksum", .noAnswer),
            ("Cannot open MIDI", .midi), ("Cannot listen", .midi), ("Cannot connect to the KATANA", .midi)
        ]
        self = rules.first { message.hasPrefix($0.0) }?.1 ?? .other
    }

    var line: String {
        switch self {
        case .unplugged: "Amp not found · plug in USB and switch the amp on"
        case .multipleAmps: "Two KATANA devices found · connect one"
        case .wrongModel: "Wrong amp · Workbench loads only on a Katana-50 MkII"
        case .noAnswer: "Amp not answering · close Tone Studio, then re-plug USB"
        case .midi: "MIDI problem · quit and reopen Workbench, then re-plug USB"
        case .refused: "Nothing was sent · open Connection for details"
        case .loadFailed(true): "Load failed · previous tone restored"
        case .loadFailed(false): "Load failed · restore not verified · open Connection for the backup"
        case .controlFailed(true): "Change failed · previous value restored"
        case .controlFailed(false): "Change failed · restore not verified · open Connection"
        case .slotSaveFailed: "Slot save failed · open Slots & FS-6 for the backup"
        case .other: "Amp problem · open Connection for details"
        }
    }
}
