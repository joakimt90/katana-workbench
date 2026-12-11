import XCTest
@testable import KatanaWorkbench

final class TagTaxonomyTests: XCTestCase {
    func testTaxonomyHasExactGroupsAndTags() {
        XCTAssertEqual(TagTaxonomy.groups.count, 1)
        XCTAssertEqual(TagTaxonomy.groups.map(\.title), ["Effects"])
        XCTAssertEqual(TagTaxonomy.groups.map { $0.tags.map(\.rawValue) }, [
            ["Distortion", "Overdrive", "Fuzz", "Reverb", "Delay", "Chorus", "Phaser", "Flanger", "Tremolo", "Wah", "Compressor", "Octave"],
        ])
        let all = TagTaxonomy.allTags
        XCTAssertEqual(all.count, 12)
        XCTAssertEqual(Set(all).count, 12, "duplicate tags in taxonomy")
        XCTAssertEqual(Set(all), Set(ToneTag.allCases), "taxonomy must cover every ToneTag case with no extras")
    }

    func testEffectRowsFollowSignalChainOrder() {
        XCTAssertEqual(TagTaxonomy.effectRows.map { $0.map(\.rawValue) }, [
            ["Distortion", "Overdrive", "Fuzz"],
            ["Reverb", "Delay"],
            ["Chorus", "Phaser", "Flanger", "Tremolo"],
            ["Wah", "Compressor", "Octave"],
        ])
        XCTAssertEqual(TagTaxonomy.effectRows.flatMap { $0 }, TagTaxonomy.allTags)
    }

    func testEveryEffectHasItsOwnIcon() {
        let symbols = ToneTag.allCases.map(TagTaxonomy.symbolName(for:))
        XCTAssertEqual(symbols.count, ToneTag.allCases.count)
        XCTAssertEqual(Set(symbols).count, symbols.count, "effect icons must be distinct")
        XCTAssertTrue(symbols.allSatisfy { !$0.isEmpty })
    }

    func testFacetFilterOrWithinGroupAndAcrossGroups() {
        XCTAssertTrue(TagTaxonomy.matches(["Distortion"], selected: ["Distortion", "Fuzz"]))
        XCTAssertTrue(TagTaxonomy.matches(["Fuzz"], selected: ["Distortion", "Fuzz"]))
        XCTAssertFalse(TagTaxonomy.matches(["Chorus"], selected: ["Distortion", "Fuzz"]))
        // Empty selection matches everything; case-insensitive.
        XCTAssertTrue(TagTaxonomy.matches([], selected: []))
        XCTAssertTrue(TagTaxonomy.matches(["delay"], selected: ["DELAY"]))
        XCTAssertFalse(TagTaxonomy.matches(["Distortion"], selected: ["Fuzz"]))
        XCTAssertTrue(TagTaxonomy.matches(["Heavy"], selected: ["Distortion"]), "legacy Heavy should match Distortion")
    }

    func testSuggestedEffectsAreCappedAtTwo() {
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Heavy Bright Warm Clean Metal", category: .uncategorized), ["Distortion"])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Doom Metal Riff", category: .clean), [])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Warm Clean Pad", category: .reverb), ["Reverb"])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Distortion Overdrive Fuzz", category: .uncategorized), ["Distortion", "Overdrive"])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Plain Tone", category: .uncategorized), [])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Synth Cloud", category: .synth), [])
        XCTAssertEqual(TagTaxonomy.canonicalizedTags(["Heavy", "Distortion", "Acoustic"]), ["Acoustic", "Distortion"])
        XCTAssertEqual(TagTaxonomy.orderedEffects(["Reverb", " delay ", "Reverb"]), ["Reverb", "Delay"])
        XCTAssertTrue(TagTaxonomy.primaryMatches(["Reverb", "Delay"], selected: ["Reverb"]))
        XCTAssertFalse(TagTaxonomy.primaryMatches(["Delay", "Reverb"], selected: ["Reverb"]))
    }

    @MainActor
    func testStoreKeepsOnePrimaryAndOneOptionalSecondary() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Tags.tsl")
        try Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#.utf8).write(to: source)
        let store = LibraryStore(folder: folder.appendingPathComponent("library"))
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let ref = ToneReference(livesetID: item.id, index: 0)

        XCTAssertTrue(store.setEffects(["Doom", "Warm"], for: ref))
        XCTAssertFalse(store.setEffects(["Doom", "Warm", "Lead"], for: ref), "store must refuse a third new effect")
        XCTAssertEqual(store.effects(for: item, index: 0), ["Doom", "Warm"])
        XCTAssertTrue(store.setEffects(["Doom", "Metal"], for: ref), "the secondary effect can be swapped")
        XCTAssertTrue(store.setEffects(["Doom"], for: ref), "the secondary effect can be removed")
        XCTAssertEqual(store.effects(for: item, index: 0), ["Doom"])
    }

    @MainActor
    func testLegacyToneWithMoreThanTwoEffectsKeepsWorking() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Legacy.tsl")
        try Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}}]]}"#.utf8).write(to: source)
        let store = LibraryStore(folder: folder.appendingPathComponent("library"))
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let ref = ToneReference(livesetID: item.id, index: 0)

        // Simulate legacy data saved before the ranked two-effect rule: 4 tags in library.json.
        let indexURL = folder.appendingPathComponent("library").appendingPathComponent("library.json")
        var index = try JSONDecoder().decode(LibraryIndex.self, from: Data(contentsOf: indexURL))
        index.toneTags[item.toneID(at: 0)] = ["Metal", "Doom", "Warm", "Ambient"]
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)

        let reopened = LibraryStore(folder: folder.appendingPathComponent("library"))
        let restored = try XCTUnwrap(reopened.livesets.first)
        XCTAssertEqual(reopened.tags(for: restored, index: 0).count, 4, "legacy >2 effects must not be truncated on load")
        XCTAssertTrue(reopened.setTags(["Metal", "Doom", "Warm", "Ambient"], for: ref), "saving the same legacy set unchanged is allowed")
        XCTAssertFalse(reopened.setTags(["Metal", "Doom", "Warm", "Ambient", "Funk"], for: ref), "legacy sets can never grow")
        XCTAssertTrue(reopened.setTags(["Metal", "Doom"], for: ref), "shrinking below the cap is allowed")
    }
}
