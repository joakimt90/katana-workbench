import Foundation
import CryptoKit

enum ToneAuditStatus: Equatable {
    case accepted
    case recovered
    case draft(String)
    case blocked(String)

    var title: String {
        switch self {
        case .accepted: "File checks pass"
        case .recovered: "Recovered · amp unverified"
        case .draft(let source): "Draft · \(source)"
        case .blocked: "Blocked by file check"
        }
    }

    var detail: String {
        switch self {
        case .accepted: "MkII file structure and transfer blocks pass. Sound was not tested."
        case .recovered: "Older MkII structure repaired; amp readback has not been recorded."
        case .draft: "Converted settings; amp compatibility is not established."
        case .blocked(let reason): reason
        }
    }
}

struct ToneAuditEntry: Identifiable {
    let id: String
    let livesetName: String
    let filename: String
    let toneName: String
    let status: ToneAuditStatus
    let patch1Hash: String?
    let patch1Block: KatanaBlock?
}

struct TonePatch1Group: Identifiable {
    struct ToneLabel: Equatable {
        let livesetName: String
        let toneName: String
    }

    let payloadHash: String
    let block: KatanaBlock
    let tones: [ToneLabel]

    var id: String { payloadHash }
    var representativeTone: String { tones.first?.toneName ?? "Unknown tone" }
}

struct ToneFileAuditReport {
    let entries: [ToneAuditEntry]
    let failedImports: [FailedImport]
    let groups: [TonePatch1Group]

    var acceptedCount: Int { entries.filter { $0.status == .accepted }.count }
    var recoveredCount: Int { entries.filter { $0.status == .recovered }.count }
    var draftCount: Int { entries.filter { if case .draft = $0.status { return true }; return false }.count }
    var blockedCount: Int { entries.filter { if case .blocked = $0.status { return true }; return false }.count }
}

enum ToneFileAudit {
    static let patch1AuditVersion = 3

    static func scan(
        livesets: [ImportedLiveset],
        failedImports: [FailedImport],
        bytesFor: (ImportedLiveset) -> Data?,
        displayName: (ImportedLiveset) -> String
    ) -> ToneFileAuditReport {
        var entries: [ToneAuditEntry] = []
        for item in livesets {
            let name = displayName(item)
            guard let bytes = bytesFor(item) else {
                appendBlocked(item, livesetName: name, reason: "The Workbench copy is missing. Reimport this liveset.", into: &entries)
                continue
            }
            do {
                _ = try TSLInspector.inspect(bytes)
            } catch {
                appendBlocked(item, livesetName: name, reason: error.localizedDescription, into: &entries)
                continue
            }
            for index in item.toneNames.indices {
                let toneID = item.toneID(at: index)
                do {
                    let blocks = try KatanaProtocol.blocks(from: bytes, tone: index)
                    let patch1 = blocks.first { $0.key == "UserPatch%Patch_1" }
                    let hash = patch1.map { digest($0.data) }
                    let status: ToneAuditStatus
                    switch item.origin {
                    case .draft(let source): status = .draft(source)
                    case .recovered: status = .recovered
                    case nil: status = .accepted
                    }
                    entries.append(ToneAuditEntry(id: toneID, livesetName: name, filename: item.filename,
                        toneName: item.toneNames[index], status: status, patch1Hash: hash, patch1Block: patch1))
                } catch {
                    entries.append(ToneAuditEntry(id: toneID, livesetName: name, filename: item.filename,
                        toneName: item.toneNames[index], status: .blocked(error.localizedDescription),
                        patch1Hash: nil, patch1Block: nil))
                }
            }
        }

        var membersByHash: [String: [(entry: ToneAuditEntry, block: KatanaBlock)]] = [:]
        for entry in entries {
            guard let hash = entry.patch1Hash, let block = entry.patch1Block else { continue }
            membersByHash[hash, default: []].append((entry, block))
        }
        var groups: [TonePatch1Group] = []
        for (hash, members) in membersByHash {
            var labels = members.map { TonePatch1Group.ToneLabel(livesetName: $0.entry.livesetName, toneName: $0.entry.toneName) }
            labels.sort {
                let livesetOrder = $0.livesetName.localizedCaseInsensitiveCompare($1.livesetName)
                return livesetOrder == .orderedSame
                    ? $0.toneName.localizedCaseInsensitiveCompare($1.toneName) == .orderedAscending
                    : livesetOrder == .orderedAscending
            }
            groups.append(TonePatch1Group(payloadHash: hash, block: members[0].block, tones: labels))
        }
        groups.sort { $0.representativeTone.localizedCaseInsensitiveCompare($1.representativeTone) == .orderedAscending }
        let currentFailures = failedImports.map(refreshedFailure)
        return ToneFileAuditReport(entries: entries, failedImports: currentFailures, groups: groups)
    }

    static func digest(_ bytes: [UInt8]) -> String {
        SHA256.hash(data: Data(bytes)).map { String(format: "%02x", $0) }.joined()
    }

    private static func appendBlocked(_ item: ImportedLiveset, livesetName: String, reason: String,
                                      into entries: inout [ToneAuditEntry]) {
        for index in item.toneNames.indices {
            entries.append(ToneAuditEntry(id: item.toneID(at: index), livesetName: livesetName,
                filename: item.filename, toneName: item.toneNames[index], status: .blocked(reason),
                patch1Hash: nil, patch1Block: nil))
        }
    }

    private static func refreshedFailure(_ failure: FailedImport) -> FailedImport {
        let url = URL(fileURLWithPath: failure.id)
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let bytes = try? Data(contentsOf: url) else { return failure }
        do {
            let inspection = try TSLInspector.inspect(bytes)
            for index in inspection.toneNames.indices { _ = try KatanaProtocol.blocks(from: bytes, tone: index) }
            return failure
        } catch {
            return FailedImport(id: failure.id, filename: failure.filename,
                message: error.localizedDescription, attemptedAt: failure.attemptedAt, hidden: failure.hidden)
        }
    }
}
