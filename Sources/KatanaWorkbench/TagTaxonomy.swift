import SwiftUI

/// The single tag taxonomy shared by Workbench and Tones.
/// Every tag UI builds from `TagTaxonomy.groups` — never keep a second tag list.
struct TagGroup: Identifiable, Equatable {
    let title: String
    let tags: [ToneTag]
    var id: String { title }
}

enum TagTaxonomy {
    static let maxEffectsPerTone = 2

    // The order follows a familiar signal chain: drive, space, modulation, then tone and pitch.
    // It is presentation structure, not another filter taxonomy.
    static let effectRows: [[ToneTag]] = [
        [.distortion, .overdrive, .fuzz],
        [.reverb, .delay],
        [.chorus, .phaser, .flanger, .tremolo],
        [.wah, .compressor, .octave],
    ]

    static let groups: [TagGroup] = [
        TagGroup(title: "Effects", tags: effectRows.flatMap { $0 }),
    ]

    /// Heavy was the old broad gain tag; it maps to the closest effect replacement.
    /// Other old descriptive tags remain readable as unclassified legacy strings.
    static let legacyAliases: [String: String] = ["Heavy": ToneTag.distortion.rawValue]

    static var allTags: [ToneTag] { groups.flatMap(\.tags) }

    /// SF Symbols keep the effect language legible at a glance without making
    /// the buttons depend on a second image asset catalog.
    static func symbolName(for tag: ToneTag) -> String {
        switch tag {
        case .distortion: return "waveform"
        case .overdrive: return "bolt.fill"
        case .fuzz: return "flame.fill"
        case .reverb: return "dot.radiowaves.left.and.right"
        case .delay: return "clock.arrow.circlepath"
        case .chorus: return "waveform.path.ecg"
        case .phaser: return "circle.dotted"
        case .flanger: return "wind"
        case .tremolo: return "repeat"
        case .wah: return "arrow.up.and.down"
        case .compressor: return "arrow.left.and.right"
        case .octave: return "music.note"
        }
    }

    /// Canonicalizes effects while preserving their ranked order.
    static func orderedEffects(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            let effect = canonicalName(for: value)
            guard !effect.isEmpty, seen.insert(effect.lowercased()).inserted else { return nil }
            return effect
        }
    }

    static func canonicalName(for value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        if let tag = allTags.first(where: { $0.rawValue.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return tag.rawValue
        }
        if let alias = legacyAliases.first(where: { $0.key.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return alias.value
        }
        return trimmed
    }

    static func canonicalizedTags(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.compactMap { value in
            let tag = canonicalName(for: value)
            guard !tag.isEmpty, seen.insert(tag.lowercased()).inserted else { return nil }
            return tag
        }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// Flat effect filter: a tone passes when it has at least one selected effect.
    static func matches(_ toneTags: [String], selected: [String]) -> Bool {
        let selectedSet = Set(canonicalizedTags(selected).map { $0.lowercased() })
        guard !selectedSet.isEmpty else { return true }
        let toneSet = Set(canonicalizedTags(toneTags).map { $0.lowercased() })
        return groups.allSatisfy { group in
            let groupSelection = group.tags.map { $0.rawValue.lowercased() }.filter { selectedSet.contains($0) }
            return groupSelection.isEmpty || !toneSet.isDisjoint(with: groupSelection)
        }
    }

    static func primaryMatches(_ effects: [String], selected: [String]) -> Bool {
        let selectedSet = Set(orderedEffects(selected).map { $0.lowercased() })
        guard !selectedSet.isEmpty else { return true }
        guard let primary = orderedEffects(effects).first else { return false }
        return selectedSet.contains(primary.lowercased())
    }

    /// Suggested effects derived from the tone display name and its category. Capped at two ranked effects.
    static func suggestedTags(name: String, category: ToneCategory) -> [String] {
        var found: [ToneTag] = []
        let haystack = name.lowercased()
        for tag in allTags where !found.contains(tag) {
            if haystack.contains(tag.rawValue.lowercased()) { found.append(tag) }
        }
        if haystack.contains("heavy"), !found.contains(.distortion) { found.append(.distortion) }
        if haystack.contains("drive"), !found.contains(.overdrive) { found.append(.overdrive) }
        let categoryTag: ToneTag? = switch category {
        case .metal, .distortion: .distortion
        case .fuzz: .fuzz
        case .overdrive: .overdrive
        case .clean: nil
        case .ambient: .reverb
        case .delay: .delay
        case .reverb: .reverb
        case .modulation: .chorus
        case .synth: nil
        case .octave: .octave
        case .uncategorized: nil
        }
        if let categoryTag, !found.contains(categoryTag) { found.append(categoryTag) }
        return Array(found.prefix(maxEffectsPerTone)).map { $0.rawValue }
    }
}
