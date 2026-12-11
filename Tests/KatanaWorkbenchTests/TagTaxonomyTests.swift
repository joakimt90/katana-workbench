import XCTest
@testable import KatanaWorkbench

final class TagTaxonomyTests: XCTestCase {
    func testTaxonomyHasExactGroupsAndTags() {
        XCTAssertEqual(TagTaxonomy.groups.count, 5)
        XCTAssertEqual(TagTaxonomy.groups.map(\.title), ["Sound", "Role", "Effect", "Genre", "Mood"])
        XCTAssertEqual(TagTaxonomy.groups.map { $0.tags.map(\.rawValue) }, [
            ["Clean", "Crunch", "Heavy", "Bright", "Warm", "Acoustic"],
            ["Lead", "Rhythm"],
            ["Reverb", "Delay", "Chorus", "Tremolo", "Octave"],
            ["Metal", "Doom", "Blues", "Rock", "Jazz", "Funk"],
            ["Shoegaze", "Ambient", "Ethereal", "Cinematic", "Vintage", "Experimental"],
        ])
        let all = TagTaxonomy.allTags
        XCTAssertEqual(all.count, 25)
        XCTAssertEqual(Set(all).count, 25, "duplicate tags in taxonomy")
        XCTAssertEqual(Set(all), Set(ToneTag.allCases), "taxonomy must cover every ToneTag case with no extras")
    }

    func testFacetFilterOrWithinGroupAndAcrossGroups() {
        // (Metal OR Rock) AND Warm
        XCTAssertTrue(TagTaxonomy.matches(["Metal", "Warm"], selected: ["Metal", "Rock", "Warm"]))
        XCTAssertTrue(TagTaxonomy.matches(["Rock", "Warm"], selected: ["Metal", "Rock", "Warm"]))
        XCTAssertFalse(TagTaxonomy.matches(["Rock"], selected: ["Metal", "Rock", "Warm"]), "Genre hits but missing the Warm AND leg")
        XCTAssertFalse(TagTaxonomy.matches(["Warm", "Clean"], selected: ["Metal", "Rock", "Warm"]), "Warm hits but missing the Genre AND leg")
        // Empty selection matches everything; case-insensitive.
        XCTAssertTrue(TagTaxonomy.matches([], selected: []))
        XCTAssertTrue(TagTaxonomy.matches(["metal"], selected: ["METAL"]))
        XCTAssertFalse(TagTaxonomy.matches(["Metal"], selected: ["Doom"]))
    }

    func testSuggestedTagsAreCappedAtMaxThree() {
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Heavy Bright Warm Clean Metal", category: .uncategorized).count, 3)
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Doom Metal Riff", category: .clean), ["Metal", "Doom", "Clean"])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Warm Clean Pad", category: .reverb), ["Clean", "Warm", "Reverb"])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Plain Tone", category: .uncategorized), [])
        XCTAssertEqual(TagTaxonomy.suggestedTags(name: "Synth Cloud", category: .synth), ["Ethereal"])
    }

    @MainActor
    func testStoreRejectsFourthTagButAllowsSwapAndShrink() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Tags.tsl")
        try Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}},{"paramSet":{"UserPatch%PatchName":["42"]}}]]}"#.utf8).write(to: source)
        let store = LibraryStore(folder: folder.appendingPathComponent("library"))
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let ref = ToneReference(livesetID: item.id, index: 0)

        XCTAssertTrue(store.setTags(["Doom", "Warm", "Lead"], for: ref))
        XCTAssertFalse(store.setTags(["Doom", "Warm", "Lead", "Metal"], for: ref), "store must refuse to grow a tone to 4 tags")
        XCTAssertEqual(store.tags(for: item, index: 0), ["Doom", "Lead", "Warm"])
        XCTAssertTrue(store.setTags(["Doom", "Metal"], for: ref), "removing one allows adding another")
        XCTAssertTrue(store.setTags(["Doom", "Metal", "Funk"], for: ref))
        XCTAssertFalse(store.setTags(["Doom", "Metal", "Funk", "Jazz", "Rock"], for: ref))
        XCTAssertEqual(store.tags(for: item, index: 0), ["Doom", "Funk", "Metal"])
    }

    @MainActor
    func testLegacyToneWithMoreThanThreeTagsKeepsWorking() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("Legacy.tsl")
        try Data(#"{"device":"KATANA MkII","data":[[{"paramSet":{"UserPatch%PatchName":["41"]}}]]}"#.utf8).write(to: source)
        let store = LibraryStore(folder: folder.appendingPathComponent("library"))
        store.importFiles([source])
        let item = try XCTUnwrap(store.livesets.first)
        let ref = ToneReference(livesetID: item.id, index: 0)

        // Simulate legacy data saved before the max-3 rule: 4 tags in library.json.
        let indexURL = folder.appendingPathComponent("library").appendingPathComponent("library.json")
        var index = try JSONDecoder().decode(LibraryIndex.self, from: Data(contentsOf: indexURL))
        index.toneTags[item.toneID(at: 0)] = ["Metal", "Doom", "Warm", "Ambient"]
        try JSONEncoder().encode(index).write(to: indexURL, options: .atomic)

        let reopened = LibraryStore(folder: folder.appendingPathComponent("library"))
        let restored = try XCTUnwrap(reopened.livesets.first)
        XCTAssertEqual(reopened.tags(for: restored, index: 0).count, 4, "legacy >3 tags must not be truncated on load")
        XCTAssertTrue(reopened.setTags(["Metal", "Doom", "Warm", "Ambient"], for: ref), "saving the same >3 set unchanged is allowed")
        XCTAssertFalse(reopened.setTags(["Metal", "Doom", "Warm", "Ambient", "Funk"], for: ref), ">3 sets can never grow")
        XCTAssertTrue(reopened.setTags(["Metal", "Doom"], for: ref), "shrinking below the cap is allowed")
    }
}
