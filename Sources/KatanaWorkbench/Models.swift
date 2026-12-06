import Foundation

struct ImportedLiveset: Codable, Identifiable, Equatable {
    let id: String
    let filename: String
    let device: String
    let toneNames: [String]
    let importedAt: Date
    var origin: ToneOrigin? = nil
    var originNotes: [String]? = nil

    func toneID(at index: Int) -> String { "tone:\(id):\(index)" }
    var originRank: Int { origin?.rank ?? 0 }
    func originNote(at index: Int) -> String? {
        guard let note = originNotes.flatMap({ $0.indices.contains(index) ? $0[index] : nil }), !note.isEmpty else { return nil }
        return note
    }
}

enum ToneOrigin: Codable, Equatable {
    case recovered
    case draft(from: String)

    var rank: Int {
        switch self {
        case .recovered: 1
        case .draft: 2
        }
    }

    var badge: String {
        switch self {
        case .recovered: "Recovered"
        case .draft(let device): "Draft · \(device)"
        }
    }

    var note: String {
        switch self {
        case .recovered: "An older Katana MkII file repaired to today's format. Your settings are unchanged; missing fields got defaults."
        case .draft(let device): "Converted from a \(device) file. Values are mapped, so it may sound different. Not yet tested on your amp."
        }
    }
}

struct OriginCatalogEntry: Decodable {
    let targetSHA256: String
    let kind: String
    let tones: [Tone]

    struct Tone: Decodable {
        let name: String
        let notes: [String]
    }
}

struct ToneReference: Codable, Hashable {
    let livesetID: String
    let index: Int
}

struct ToneCollection: Codable, Identifiable, Equatable {
    let id: UUID
    let name: String
    let tones: [ToneReference]
}

struct FailedImport: Codable, Identifiable, Equatable {
    let id: String
    let filename: String
    let message: String
    let attemptedAt: Date
    var hidden: Bool
}

struct Patch1AuditRecord: Codable, Equatable, Identifiable {
    enum Status: String, Codable {
        case retained
        case notRetained
        case inconclusive
    }

    let payloadHash: String
    let representativeTone: String
    let status: Status
    let details: String
    let testedAt: Date
    let auditVersion: Int?

    var id: String { payloadHash }
}

struct FullToneAuditRecord: Codable, Equatable, Identifiable {
    enum Status: String, Codable {
        case verified
        case rejected
        case inconclusive
    }

    let payloadHash: String
    let representativeTone: String
    let status: Status
    let details: String
    let testedAt: Date
    let auditVersion: Int?

    var id: String { payloadHash }
}

enum ToneCategory: String, Codable, CaseIterable, Identifiable {
    // Legacy stored values remain decodable so existing library indexes survive migration.
    case metal = "Metal"
    case distortion = "Distortion"
    case overdrive = "Overdrive"
    case fuzz = "Fuzz"
    case clean = "Clean"
    case ambient = "Reverb & Delay"
    case delay = "Delay"
    case reverb = "Reverb"
    case modulation = "Modulation"
    case synth = "Synth"
    case octave = "Octave & Pitch"
    case uncategorized = "Uncategorized"

    var id: Self { self }
    static var primaryCases: [Self] {
        [.distortion, .overdrive, .fuzz, .clean, .delay, .reverb, .modulation, .synth, .octave, .uncategorized]
    }
    var title: String {
        switch self {
        case .ambient: "Ambient · review"
        case .metal: "Metal · review"
        case .octave: "Octave"
        default: rawValue
        }
    }

    var legacySuggestion: Self? {
        switch self {
        case .metal: .distortion
        case .ambient: .reverb
        default: nil
        }
    }

    static func suggested(for item: ImportedLiveset, index: Int) -> Self {
        let name = item.toneNames[index]
        func category(in label: String) -> Self? {
            let words = label.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
            func has(_ fragments: [String]) -> Bool {
                fragments.contains { fragment in words.contains { $0.hasPrefix(fragment) } }
            }
            if has(["octav", "octafuzz", "harmonist", "pitch"]) || words.contains("oct") { return .octave }
            if has(["delay", "echo", "slapback"]) { return .delay }
            if has(["shimmer", "ambient", "ethereal", "reverb"]) { return .reverb }
            if has(["chorus", "phaser", "flanger", "tremolo", "vibrato"]) { return .modulation }
            if has(["synth", "synthesizer"]) { return .synth }
            if has(["fuzz", "fuuuuzz", "muff", "chainsaw"]) { return .fuzz }
            if has(["clean", "jazz", "funk"]) || words.contains(where: { $0.contains("clean") }) { return .clean }
            if has(["metal", "chug", "thrash", "downtun", "moderndowntun", "rectifier", "5150", "6505"]) ||
                label.localizedCaseInsensitiveContains("heavy metal") { return .distortion }
            if has(["overdrive"]) || label.localizedCaseInsensitiveContains("over drive") { return .overdrive }
            if has(["distort", "highgain", "growl"]) || label.localizedCaseInsensitiveContains("high gain") { return .distortion }
            return nil
        }
        if let named = category(in: name) { return named }
        if item.filename.localizedCaseInsensitiveContains("octavefuzz") ||
            item.filename.localizedCaseInsensitiveContains("octafuzz") { return .octave }
        return (item.toneNames.count == 1 ? category(in: item.filename) : nil) ?? .uncategorized
    }
}

enum ToneTag: String, CaseIterable {
    case metal = "Metal"
    case ambient = "Ambient"
    case doom = "Doom"
    case shoegaze = "Shoegaze"
    case ethereal = "Ethereal"
    case octave = "Octave"
    case cinematic = "Cinematic"
    case vintage = "Vintage"
    case experimental = "Experimental"
}

struct LibraryIndex: Codable {
    var livesets: [ImportedLiveset] = []
    var favoriteIDs: Set<String> = []
    var sampleFiles: [String: String] = [:]

    var displayNames: [String: String] = [:]
    var collections: [ToneCollection] = []
    var toneCategories: [String: ToneCategory] = [:]
    var toneTags: [String: [String]] = [:]
    var suggestedCategories: [String: ToneCategory] = [:]
    var suggestedTags: [String: [String]] = [:]
    var hiddenLivesetIDs: Set<String> = []
    var hiddenToneIDs: Set<String> = []
    var shownFailedToneIDs: Set<String> = []
    var failedImports: [FailedImport] = []
    var patch1AuditRecords: [String: Patch1AuditRecord] = [:]
    var fullToneAuditRecords: [String: FullToneAuditRecord] = [:]

    enum CodingKeys: String, CodingKey {
        case livesets, favoriteIDs, sampleFiles, displayNames, collections, toneCategories, toneTags, suggestedCategories, suggestedTags
        case hiddenLivesetIDs, hiddenToneIDs, shownFailedToneIDs, failedImports, patch1AuditRecords, fullToneAuditRecords
    }

    init(livesets: [ImportedLiveset] = [], favoriteIDs: Set<String> = [], sampleFiles: [String: String] = [:],
         displayNames: [String: String] = [:], collections: [ToneCollection] = [], toneCategories: [String: ToneCategory] = [:],
         toneTags: [String: [String]] = [:], suggestedCategories: [String: ToneCategory] = [:], suggestedTags: [String: [String]] = [:],
         hiddenLivesetIDs: Set<String> = [], hiddenToneIDs: Set<String> = [], shownFailedToneIDs: Set<String> = [], failedImports: [FailedImport] = [],
         patch1AuditRecords: [String: Patch1AuditRecord] = [:], fullToneAuditRecords: [String: FullToneAuditRecord] = [:]) {
        self.livesets = livesets
        self.favoriteIDs = favoriteIDs
        self.sampleFiles = sampleFiles
        self.displayNames = displayNames
        self.collections = collections
        self.toneCategories = toneCategories
        self.toneTags = toneTags
        self.suggestedCategories = suggestedCategories
        self.suggestedTags = suggestedTags
        self.hiddenLivesetIDs = hiddenLivesetIDs
        self.hiddenToneIDs = hiddenToneIDs
        self.shownFailedToneIDs = shownFailedToneIDs
        self.failedImports = failedImports
        self.patch1AuditRecords = patch1AuditRecords
        self.fullToneAuditRecords = fullToneAuditRecords
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        livesets = try container.decode([ImportedLiveset].self, forKey: .livesets)
        favoriteIDs = try container.decodeIfPresent(Set<String>.self, forKey: .favoriteIDs) ?? []
        sampleFiles = try container.decodeIfPresent([String: String].self, forKey: .sampleFiles) ?? [:]
        displayNames = try container.decodeIfPresent([String: String].self, forKey: .displayNames) ?? [:]
        collections = try container.decodeIfPresent([ToneCollection].self, forKey: .collections) ?? []
        toneCategories = try container.decodeIfPresent([String: ToneCategory].self, forKey: .toneCategories) ?? [:]
        toneTags = try container.decodeIfPresent([String: [String]].self, forKey: .toneTags) ?? [:]
        suggestedCategories = try container.decodeIfPresent([String: ToneCategory].self, forKey: .suggestedCategories) ?? [:]
        suggestedTags = try container.decodeIfPresent([String: [String]].self, forKey: .suggestedTags) ?? [:]
        hiddenLivesetIDs = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenLivesetIDs) ?? []
        hiddenToneIDs = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenToneIDs) ?? []
        shownFailedToneIDs = try container.decodeIfPresent(Set<String>.self, forKey: .shownFailedToneIDs) ?? []
        failedImports = try container.decodeIfPresent([FailedImport].self, forKey: .failedImports) ?? []
        patch1AuditRecords = try container.decodeIfPresent([String: Patch1AuditRecord].self, forKey: .patch1AuditRecords) ?? [:]
        fullToneAuditRecords = try container.decodeIfPresent([String: FullToneAuditRecord].self, forKey: .fullToneAuditRecords) ?? [:]
    }
}

struct CatalogSet: Identifiable {
    let id: String
    let title: String
    let detail: String
    let url: URL

    static let official: [CatalogSet] = [
        .init(id: "james-ryan", title: "James Ryan: Top Ten", detail: "Fuzz, blues, ambience, metal and lead", url: URL(string: "https://bosstonecentral.com/liveset/katana_mk2/katana_mk2_top_ten_by_james_ryan/")!),
        .init(id: "authentic", title: "Authentic Amp Tones", detail: "Amp-focused clean to lead", url: URL(string: "https://bosstonecentral.com/liveset/katana_mk2/katana_mk2_authentic_amp_tones/")!),
        .init(id: "creative", title: "Creative FX Tones", detail: "Unusual effects and textures", url: URL(string: "https://bosstonecentral.com/liveset/detail/katana_mk2_creative_fx_tones/")!),
        .init(id: "thomas", title: "Thomas McRocklin Collection", detail: "Eight tones from clean to high gain", url: URL(string: "https://bosstonecentral.com/liveset/katana_mk2/thomas_mcrocklin_collection_2/")!),
        .init(id: "liquid", title: "Liquid Charlie", detail: "Hard rock, modulation and lead", url: URL(string: "https://bosstonecentral.com/liveset/katana_mk2/liquid_tones_by_liquid_charlie/")!),
        .init(id: "rafael", title: "Rafael Bittencourt: Songwriting", detail: "Acoustic, clean, riff and experimental", url: URL(string: "https://bosstonecentral.com/liveset/katana_mk2/songwriting_collection_by_rafael_bittencourt/")!),
        .init(id: "fernando", title: "Fernando Miyata: Plug and Play", detail: "Studio and live essentials", url: URL(string: "https://bosstonecentral.com/liveset/katana_mk2/plug-and-play_collection_by_fernando_miyata/")!)
    ]
}
