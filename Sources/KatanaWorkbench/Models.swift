import Foundation

struct ImportedLiveset: Codable, Identifiable, Equatable {
    let id: String
    let filename: String
    let device: String
    let toneNames: [String]
    let importedAt: Date

    func toneID(at index: Int) -> String { "tone:\(id):\(index)" }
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

struct LibraryIndex: Codable {
    var livesets: [ImportedLiveset] = []
    var favoriteIDs: Set<String> = []
    var sampleFiles: [String: String] = [:]

    var displayNames: [String: String] = [:]
    var collections: [ToneCollection] = []

    enum CodingKeys: String, CodingKey { case livesets, favoriteIDs, sampleFiles, displayNames, collections }

    init(livesets: [ImportedLiveset] = [], favoriteIDs: Set<String> = [], sampleFiles: [String: String] = [:],
         displayNames: [String: String] = [:], collections: [ToneCollection] = []) {
        self.livesets = livesets
        self.favoriteIDs = favoriteIDs
        self.sampleFiles = sampleFiles
        self.displayNames = displayNames
        self.collections = collections
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        livesets = try container.decode([ImportedLiveset].self, forKey: .livesets)
        favoriteIDs = try container.decodeIfPresent(Set<String>.self, forKey: .favoriteIDs) ?? []
        sampleFiles = try container.decodeIfPresent([String: String].self, forKey: .sampleFiles) ?? [:]
        displayNames = try container.decodeIfPresent([String: String].self, forKey: .displayNames) ?? [:]
        collections = try container.decodeIfPresent([ToneCollection].self, forKey: .collections) ?? []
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
