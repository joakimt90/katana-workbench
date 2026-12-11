import SwiftUI

/// The single tag taxonomy shared by Workbench and Tones.
/// Every tag UI builds from `TagTaxonomy.groups` — never keep a second tag list.
struct TagGroup: Identifiable, Equatable {
    let title: String
    let tags: [ToneTag]
    var id: String { title }
}

enum TagTaxonomy {
    static let maxTagsPerTone = 3

    static let groups: [TagGroup] = [
        TagGroup(title: "Sound", tags: [.clean, .crunch, .heavy, .bright, .warm, .acoustic]),
        TagGroup(title: "Role", tags: [.lead, .rhythm]),
        TagGroup(title: "Effect", tags: [.reverb, .delay, .chorus, .tremolo, .octave]),
        TagGroup(title: "Genre", tags: [.metal, .doom, .blues, .rock, .jazz, .funk]),
        TagGroup(title: "Mood", tags: [.shoegaze, .ambient, .ethereal, .cinematic, .vintage, .experimental]),
    ]

    static var allTags: [ToneTag] { groups.flatMap(\.tags) }

    /// Faceted filter: a tone passes if, for every group with selected tags,
    /// its tags intersect that group's selection (OR within group, AND across groups).
    static func matches(_ toneTags: [String], selected: [String]) -> Bool {
        let selectedSet = Set(selected.map { $0.lowercased() })
        guard !selectedSet.isEmpty else { return true }
        let toneSet = Set(toneTags.map { $0.lowercased() })
        return groups.allSatisfy { group in
            let groupSelection = group.tags.map { $0.rawValue.lowercased() }.filter { selectedSet.contains($0) }
            return groupSelection.isEmpty || !toneSet.isDisjoint(with: groupSelection)
        }
    }

    /// Suggested tags derived from the tone display name and its category. Capped at `maxTagsPerTone`.
    static func suggestedTags(name: String, category: ToneCategory) -> [String] {
        var found: [ToneTag] = []
        let haystack = name.lowercased()
        for tag in allTags where !found.contains(tag) {
            if haystack.contains(tag.rawValue.lowercased()) { found.append(tag) }
        }
        let categoryTag: ToneTag? = switch category {
        case .metal: .metal
        case .distortion, .fuzz: .heavy
        case .overdrive: .crunch
        case .clean: .clean
        case .ambient: .ambient
        case .delay: .delay
        case .reverb: .reverb
        case .modulation: .chorus
        case .synth: .ethereal
        case .octave: .octave
        case .uncategorized: nil
        }
        if let categoryTag, !found.contains(categoryTag) { found.append(categoryTag) }
        return Array(found.prefix(maxTagsPerTone)).map { $0.rawValue }
    }
}
