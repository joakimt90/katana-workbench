import SwiftUI

struct ToneAuditView: View {
    @ObservedObject var library: LibraryStore
    @ObservedObject var connection: AmpConnection
    @Environment(\.dismiss) private var dismiss
    @State private var report: ToneFileAuditReport?
    @State private var includeChecked = false
    @State private var confirmsAmpCheck = false
    @State private var includeCheckedFullTones = false
    @State private var confirmsFullToneCheck = false

    private var groupsToCheck: [TonePatch1Group] {
        guard let report else { return [] }
        return report.groups.filter {
            includeChecked || library.patch1AuditRecords[$0.payloadHash]?.auditVersion != ToneFileAudit.patch1AuditVersion
        }
    }

    private var fullToneGroupsToCheck: [ToneFullAuditGroup] {
        guard let report else { return [] }
        return report.fullToneGroups.filter {
            includeCheckedFullTones || library.fullToneAuditRecords[$0.payloadHash]?.auditVersion != ToneFileAudit.fullToneAuditVersion
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tone file audit").font(.title2.bold())
                    Text("Local checks first · amp readback is optional")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Rescan") { scan() }
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }

            if let report {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            summaryCard("File checks pass", value: "\(report.entries.count - report.blockedCount)", tint: .green)
                            summaryCard("Drafts · amp unverified", value: "\(report.draftCount)", tint: .orange)
                            summaryCard("Import errors", value: "\(report.failedImports.count)", tint: .red)
                        }
                        Text("File checks validate the MkII device, block names, lengths and MIDI-safe bytes. Full-tone amp readback checks every transferred block with the volume muted, then restores your current tone. Neither check confirms sound quality.")
                            .font(.callout).foregroundStyle(.secondary)

                        DisclosureGroup("Converted drafts · \(report.draftCount)") {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(report.entries.filter { if case .draft = $0.status { return true }; return false }) { entry in
                                    toneRow(entry)
                                }
                            }.padding(.top, 8)
                        }
                        DisclosureGroup("Older MkII layouts · \(report.recoveredCount)") {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(report.entries.filter { $0.status == .recovered }) { entry in
                                    toneRow(entry)
                                }
                            }.padding(.top, 8)
                        }
                        DisclosureGroup("Blocked in this library copy · \(report.blockedCount)") {
                            VStack(alignment: .leading, spacing: 5) {
                                ForEach(report.entries.filter { if case .blocked = $0.status { return true }; return false }) { entry in
                                    toneRow(entry)
                                }
                            }.padding(.top, 8)
                        }
                        DisclosureGroup("Failed imports · \(report.failedImports.count)") {
                            VStack(alignment: .leading, spacing: 8) {
                                ForEach(report.failedImports) { failure in
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(failure.filename).fontWeight(.medium)
                                        Text(failure.message).font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 7))
                                }
                            }.padding(.top, 8)
                        }

                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Full draft transfer · \(report.fullToneGroups.count) unique tones")
                                .font(.headline)
                            Text("Tests every block in each distinct converted draft in temporary memory at channel volume 0, reads it back, then restores the original tone and volume. Saved channels are never written; this does not audition the sound.")
                                .font(.caption).foregroundStyle(.secondary)
                            Toggle("Include previously checked full tones", isOn: $includeCheckedFullTones)
                                .toggleStyle(.checkbox)
                            HStack {
                                Button("Check \(fullToneGroupsToCheck.count) full-tone drafts on amp") {
                                    confirmsFullToneCheck = true
                                }
                                .buttonStyle(.borderedProminent)
                                .disabled(!connection.canLoad || fullToneGroupsToCheck.isEmpty)
                                .help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Read back every block in each converted draft")
                                if let progress = connection.fullToneAuditProgress {
                                    ProgressView(progress).controlSize(.small)
                                }
                            }
                            DisclosureGroup("Full-tone transfer results") {
                                VStack(alignment: .leading, spacing: 5) {
                                    ForEach(report.fullToneGroups) { group in
                                        fullToneGroupRow(group)
                                    }
                                }.padding(.top, 8)
                            }
                        }

                        Divider()
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Patch_1 amp readback · \(report.groups.count) unique payloads")
                                    .font(.headline)
                                Text("Tests only this block. The amp is briefly muted; the current temporary tone and volume are restored. Saved channels are never written.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        Toggle("Include previously checked payloads", isOn: $includeChecked)
                            .toggleStyle(.checkbox)
                        HStack {
                            Button("Check \(groupsToCheck.count) Patch_1 payloads on amp") {
                                confirmsAmpCheck = true
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(!connection.canLoad || groupsToCheck.isEmpty)
                            .help(connection.currentName == nil ? "Connect amp to enable" : connection.checking ? "Amp is busy" : "Check unique Patch_1 byte payloads")
                            if let progress = connection.patch1AuditProgress {
                                ProgressView(progress).controlSize(.small)
                            } else if !connection.canLoad {
                                Text("Connect and check the Katana first.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(report.groups) { group in
                                patchGroupRow(group)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 2)
                }
            } else {
                ProgressView("Scanning imported livesets…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(18)
        .frame(minWidth: 720, minHeight: 600)
        .onAppear { scan() }
        .onChange(of: connection.patch1AuditRecords) { _, records in
            library.recordPatch1Audit(records)
        }
        .onChange(of: connection.fullToneAuditRecords) { _, records in
            library.recordFullToneAudit(records)
        }
        .confirmationDialog("Check Patch_1 payloads on the Katana?", isPresented: $confirmsAmpCheck, titleVisibility: .visible) {
            Button("Mute, check and restore", role: .destructive) { connection.auditPatch1(groupsToCheck) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Workbench will briefly mute the temporary channel, test each distinct Patch_1 block, then restore and verify the current tone and volume. It will not change saved channels. Keep USB connected until the check finishes.")
        }
        .confirmationDialog("Check complete converted tones on the Katana?", isPresented: $confirmsFullToneCheck, titleVisibility: .visible) {
            Button("Mute, transfer and restore", role: .destructive) { connection.auditFullTones(fullToneGroupsToCheck) }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Workbench will test each distinct converted preset in temporary memory with channel volume set to zero, read back all preset blocks, and restore and verify your current tone and volume after each one. It will not audition sounds or change saved channels. Keep USB connected until the check finishes.")
        }
    }

    private func scan() {
        report = ToneFileAudit.scan(livesets: library.livesets, failedImports: library.failedImports,
            bytesFor: { library.originalURL(for: $0).flatMap { try? Data(contentsOf: $0) } },
            displayName: library.displayName(for:))
    }

    private func summaryCard(_ title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(value).font(.title2.bold()).foregroundStyle(tint)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .padding(10)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))
    }

    private func toneRow(_ entry: ToneAuditEntry) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 7) {
                Text(entry.toneName).fontWeight(.medium)
                Text(entry.status.title).font(.caption).foregroundStyle(.secondary)
            }
            Text("\(entry.livesetName) · \(entry.filename)").font(.caption).foregroundStyle(.secondary)
            if case .blocked(let reason) = entry.status {
                Text(reason).font(.caption).foregroundStyle(.red)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
    }

    private func patchGroupRow(_ group: TonePatch1Group) -> some View {
        let savedResult = library.patch1AuditRecords[group.payloadHash]
        let result = savedResult?.auditVersion == ToneFileAudit.patch1AuditVersion ? savedResult : nil
        let status = result?.status
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: status == .retained ? "checkmark.circle.fill" : status == .notRetained ? "xmark.circle.fill" : "circle.dashed")
                .foregroundStyle(status == .retained ? .green : status == .notRetained ? .red : .secondary)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(group.representativeTone) · \(group.tones.count) tone\(group.tones.count == 1 ? "" : "s") share these bytes")
                    .fontWeight(.medium)
                Text(group.tones.map(\.livesetName).uniqued().joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let result {
                    Text("\(result.status.label) · \(result.testedAt.formatted(date: .abbreviated, time: .shortened)) · \(result.details)")
                        .font(.caption).foregroundStyle(result.status == .notRetained ? .red : .secondary).lineLimit(3)
                } else if savedResult != nil {
                    Text("Previous result needs recheck after compatibility correction")
                        .font(.caption).foregroundStyle(.orange)
                } else {
                    Text("Not checked on amp").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
    }

    private func fullToneGroupRow(_ group: ToneFullAuditGroup) -> some View {
        let savedResult = library.fullToneAuditRecords[group.payloadHash]
        let result = savedResult?.auditVersion == ToneFileAudit.fullToneAuditVersion ? savedResult : nil
        let color: Color = result?.status == .verified ? .green : result?.status == .rejected ? .red : .secondary
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: result?.status == .verified ? "checkmark.circle.fill" : result?.status == .rejected ? "xmark.circle.fill" : "circle.dashed")
                .foregroundStyle(color).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                Text("\(group.representativeTone) · \(group.tones.count) tone\(group.tones.count == 1 ? "" : "s")")
                    .fontWeight(.medium)
                Text(group.tones.map(\.livesetName).uniqued().joined(separator: ", "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                if let result {
                    Text("\(fullToneStatusLabel(result.status)) · \(result.testedAt.formatted(date: .abbreviated, time: .shortened)) · \(result.details)")
                        .font(.caption).foregroundStyle(color).lineLimit(3)
                } else if savedResult != nil {
                    Text("Previous result needs recheck after transfer changes")
                        .font(.caption).foregroundStyle(.orange)
                } else {
                    Text("Not checked on amp").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(8)
        .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 7))
    }

    private func fullToneStatusLabel(_ status: FullToneAuditRecord.Status) -> String {
        switch status {
        case .verified: "Full transfer verified"
        case .rejected: "Amp did not retain all blocks"
        case .inconclusive: "Inconclusive"
        }
    }
}

private extension Patch1AuditRecord.Status {
    var label: String {
        switch self {
        case .retained: "Retained"
        case .notRetained: "Not retained"
        case .inconclusive: "Inconclusive"
        }
    }
}

private extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0).inserted }
    }
}
