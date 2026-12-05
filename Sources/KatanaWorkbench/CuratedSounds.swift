import Foundation

enum SoundStyle: String, CaseIterable, Identifiable {
    case metal = "Metal"
    case fuzz = "Fuzz"
    case distortion = "Distortion"

    var id: String { rawValue.lowercased() }
}

struct SoundPick: Identifiable {
    let id: String
    let title: String
    let creator: String
    let style: SoundStyle
    let note: String
    let keywords: String

    var sourceURL: URL {
        URL(string: "https://bosstoneexchange.com/liveset/\(id)/")!
    }

    var demoURL: URL? { CuratedSounds.demoURLs[id] }

    func matches(_ query: String) -> Bool {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return true }
        return [title, creator, style.rawValue, note, keywords]
            .contains { $0.localizedCaseInsensitiveContains(query) }
    }
}

enum CuratedSounds {
    static func matchingPick(filename: String) -> SoundPick? {
        let stem = (filename as NSString).deletingPathExtension
        let key = normalizedTitle(stem)
        let matches = picks.filter { normalizedTitle($0.title) == key }
        return matches.count == 1 ? matches.first : nil
    }

    static func availablePicks(importedFilenames: [String]) -> [SoundPick] {
        let importedIDs = Set(importedFilenames.compactMap { matchingPick(filename: $0)?.id })
        return picks.filter { !importedIDs.contains($0.id) }
    }

    private static func normalizedTitle(_ title: String) -> String {
        title.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined()
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    static let demoURLs: [String: URL] = [
        "1799d0d0-b87f-4b14-b7eb-33690ec61cb6": URL(string: "https://youtu.be/FxPbP1uHRXk")!,
        "9dec4673-16d1-49c4-b5ed-b60533e443dc": URL(string: "https://youtu.be/iTl4jxkh47A")!,
        "861b2a65-2455-4f5e-bb63-298e64136628": URL(string: "https://youtu.be/Vn-hdnTZ0xM")!,
        "18c5d411-6a05-47ac-b6dd-19c352404dc2": URL(string: "https://youtu.be/xVfvtjTjkzM")!,
        "0ce47f3f-47f9-4fa2-8e97-e8900a8bd511": URL(string: "https://youtu.be/1WrF5fTL06E?t=488")!,
        "02c662f3-9862-4bd3-ba02-831b0cb0ac09": URL(string: "https://youtu.be/1WrF5fTL06E?t=356")!,
        "ce4c6731-95a5-4d9d-96f1-6d19c69a2069": URL(string: "https://youtu.be/b2SCaLE7wuA")!,
        "972967ba-e3e0-450c-8e5e-213c57839fbb": URL(string: "https://youtu.be/ozJntG84SsQ")!,
        "abaa58b6-8321-4ec2-963d-87f75e2a1e49": URL(string: "https://youtu.be/aUGc0-Poun8")!,
        "c5ccfba1-f07b-43b8-9fcc-8b7621d34e24": URL(string: "https://youtu.be/sMkoFn-r12s")!
    ]

    static let picks: [SoundPick] = [
        .init(id: "3ca0d192-efce-4539-a1d5-12feb32b485c", title: "High Gain Tones", creator: "UnfixedCrayfish", style: .metal, note: "Eight high gain options to compare for metal rhythm and lead.", keywords: "high gain rhythm lead"),
        .init(id: "1799d0d0-b87f-4b14-b7eb-33690ec61cb6", title: "Modern Metal", creator: "Guitarnivore", style: .metal, note: "A range of modern metal sounds from an active MkII creator.", keywords: "modern chug rhythm"),
        .init(id: "c0f2eb93-ab2b-4c76-9248-9b58500eb8f9", title: "Classic Metal Tones", creator: "Lorenzo", style: .metal, note: "Five classic heavy metal sounds, including rhythm, lead and clean.", keywords: "classic heavy metal ds"),
        .init(id: "f44eda88-e54e-425e-9d3b-6daffd0ce5f7", title: "Metalcore Stuff", creator: "ivaylo koritarev", style: .metal, note: "Tight chug focused metalcore tones for bedroom playing.", keywords: "metalcore tight chug"),
        .init(id: "0957993f-d2cd-482d-be04-440b345abb75", title: "Randall RG100ES Metal Tone", creator: "cripim", style: .metal, note: "Aggressive, scooped rhythm and lead inspired by the RG100ES.", keywords: "scooped thrash rhythm lead"),
        .init(id: "73928d52-0334-4d47-835c-090d6388c815", title: "Brutal Death Metal", creator: "Pavel Z", style: .metal, note: "A very high gain death metal set.", keywords: "death brutal extreme"),
        .init(id: "05460916-1480-41ad-a456-95a81c660807", title: "BLACK METAL!!", creator: "Prophetovtorture", style: .metal, note: "Several black metal sounds from one MkII user.", keywords: "black extreme"),
        .init(id: "9dec4673-16d1-49c4-b5ed-b60533e443dc", title: "Nu Metal", creator: "0826man", style: .metal, note: "A MkII set aimed at nu metal sounds, with a demo video.", keywords: "nu metal"),
        .init(id: "4db387d5-4d04-468e-9a69-948a5bf325b3", title: "Ride the Lightning", creator: "Lambchopper678", style: .metal, note: "A Metallica inspired set aimed at Ride the Lightning tones.", keywords: "metallica thrash"),
        .init(id: "9093eb0a-cbea-495f-bb1f-5da1f12612cc", title: "Metal \\m/", creator: "Ghostwalker8", style: .metal, note: "A broad set inspired by several modern heavy bands.", keywords: "gojira lamb of god deftones korn"),

        .init(id: "861b2a65-2455-4f5e-bb63-298e64136628", title: "Orange Amps", creator: "Guitarnivore", style: .fuzz, note: "Eight Orange inspired sounds spanning clean, heavy gain and fuzz.", keywords: "orange stoner high gain"),
        .init(id: "18c5d411-6a05-47ac-b6dd-19c352404dc2", title: "Fuzz Tones", creator: "0826man", style: .fuzz, note: "Three dedicated MkII fuzz tones with a demo video.", keywords: "fuzz three"),
        .init(id: "06deaac5-bd06-4b1e-afb1-491b46cb55c0", title: "Diverse Metal Tones (High gain, Low Gain, Mid Range, Scooped, Fuzz)", creator: "BeardedButtCrack", style: .fuzz, note: "High gain, scooped and fuzz variations in one set.", keywords: "metal high gain scooped fuzz"),
        .init(id: "343e7b79-5749-47b3-a8df-9e9e9831c7a1", title: "Doom/Stoner Rock", creator: "MattyIce", style: .fuzz, note: "Fuzz and treble boost sounds, including a Sword inspired tone.", keywords: "doom stoner sword treble boost"),
        .init(id: "8ff74ac0-05e8-4165-9995-ef491bbfbcc7", title: "Doom/Stoner Patch v.1", creator: "_63coop", style: .fuzz, note: "Heavy 1970s and doom inspired sounds.", keywords: "sabbath sleep electric wizard doom"),
        .init(id: "0ce47f3f-47f9-4fa2-8e97-e8900a8bd511", title: "Fu Manchu - Inspired Tone", creator: "Vibe Alchemy", style: .fuzz, note: "Stoner rock sound inspired by Fu Manchu.", keywords: "stoner desert rock fuzz"),
        .init(id: "f52ef0be-650f-4012-81e9-1ff74d11900e", title: "Shoegaze/ My bloody Valentine", creator: "James", style: .fuzz, note: "Clean and dense fuzz wall with a large reverb tail.", keywords: "shoegaze wall ambient reverb"),
        .init(id: "02c662f3-9862-4bd3-ba02-831b0cb0ac09", title: "Nirvana - Inspired Tone", creator: "Vibe Alchemy", style: .fuzz, note: "Two clean and two fuzz tones for grunge contrast.", keywords: "nirvana grunge clean"),

        .init(id: "ce4c6731-95a5-4d9d-96f1-6d19c69a2069", title: "The Only 4 Tones You'll Need", creator: "NasiNas123", style: .distortion, note: "A compact set with tight distortion and overdrive options.", keywords: "tight metal overdrive"),
        .init(id: "ad049a65-7b9a-4d27-b6c6-c4fa3ad746f9", title: "Ultimate Katana HIGH GAIN sounds", creator: "Majkey", style: .distortion, note: "Several aggressive high gain voicings for comparison.", keywords: "high gain chug scooped"),
        .init(id: "8d030c34-26ec-47d3-8a87-66be56e53a7d", title: "Extreme Metal Version 2", creator: "NoisySilence", style: .distortion, note: "Seven extreme metal settings in one liveset.", keywords: "extreme seven"),
        .init(id: "39ad45c2-b230-4f7d-9e1e-0176e821d36e", title: "Tight and Dark", creator: "TM in AT", style: .distortion, note: "Shaped overdrive and distortion with darker voicings.", keywords: "dark tight overdrive"),
        .init(id: "972967ba-e3e0-450c-8e5e-213c57839fbb", title: "Snarly Distortion", creator: "Guitarnivore", style: .distortion, note: "A raw, biting distortion option.", keywords: "raw snarl"),
        .init(id: "abaa58b6-8321-4ec2-963d-87f75e2a1e49", title: "Enter Sandguy", creator: "Marty_Music", style: .distortion, note: "Clean and distorted parts in a Metallica inspired set.", keywords: "metallica clean rhythm"),
        .init(id: "f828a2b6-631b-4df6-a757-292223b4e81f", title: "90s", creator: "BOSS_Ed", style: .distortion, note: "Official creator set with 1990s rock and metal references.", keywords: "90s megadeth rock"),
        .init(id: "c5ccfba1-f07b-43b8-9fcc-8b7621d34e24", title: "Teen Smells", creator: "Marty_Music", style: .distortion, note: "Clean, distortion and solo sounds inspired by Nirvana.", keywords: "nirvana grunge solo")
    ]
}
