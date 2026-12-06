import XCTest
@testable import KatanaWorkbench

final class OverdriveAndKeysTests: XCTestCase {
    func testOverdriveIsAnAdditiveStoredValueAndOldIndexesStillDecode() throws {
        XCTAssertEqual(ToneCategory(rawValue: "Overdrive"), .overdrive)
        XCTAssertEqual(ToneCategory.overdrive.title, "Overdrive")
        // An index written before Overdrive existed decodes unchanged.
        let old = Data(#"{"livesets":[],"toneCategories":{"a":"Distortion","b":"Reverb & Delay","c":"Octave & Pitch","d":"Metal","e":"Fuzz","f":"Clean","g":"Uncategorized"}}"#.utf8)
        let decoded = try JSONDecoder().decode(LibraryIndex.self, from: old)
        XCTAssertEqual(decoded.toneCategories["a"], .distortion)
        XCTAssertEqual(decoded.toneCategories["b"], .ambient)
        XCTAssertEqual(decoded.toneCategories.count, 7)

        // The new value survives a round trip, and so does every old one.
        var index = decoded
        index.toneCategories["h"] = .overdrive
        let encoded = try JSONEncoder().encode(index)
        let roundTrip = try JSONDecoder().decode(LibraryIndex.self, from: encoded)
        XCTAssertEqual(roundTrip.toneCategories, decoded.toneCategories.merging(["h": .overdrive]) { $1 })
        let raw = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual((raw["toneCategories"] as? [String: String])?["h"], "Overdrive")
        XCTAssertEqual((raw["toneCategories"] as? [String: String])?["b"], "Reverb & Delay")
        XCTAssertEqual(Set(ToneCategory.allCases.map(\.rawValue)).count, ToneCategory.allCases.count, "no two categories share a stored value")
    }

    func testOnlyExplicitOverdriveNamesAreSuggested() {
        let item = ImportedLiveset(id: "x", filename: "Pedals.tsl", device: "KATANA MkII",
            toneNames: ["Overdrive Boost", "Tubescreamer", "OD Rhythm", "Over Drive 2", "Distortion Plus", "od"], importedAt: Date())
        XCTAssertEqual(item.toneNames.indices.map { ToneCategory.suggested(for: item, index: $0) },
                       [.overdrive, .uncategorized, .uncategorized, .overdrive, .distortion, .uncategorized])
    }

    func testNewEffectCategoriesAndOptionalTagsRoundTripWithoutChangingLegacyValues() throws {
        let indexData = Data(#"{"livesets":[],"toneCategories":{"old":"Metal"},"suggestedCategories":{"old":"Distortion"},"suggestedTags":{"old":["Metal"]},"toneTags":{"new":["Doom","Ambient"]}}"#.utf8)
        let index = try JSONDecoder().decode(LibraryIndex.self, from: indexData)
        XCTAssertEqual(index.toneCategories["old"], .metal)
        XCTAssertEqual(index.suggestedCategories["old"], .distortion)
        XCTAssertEqual(index.suggestedTags["old"], ["Metal"])
        XCTAssertEqual(index.toneTags["new"], ["Doom", "Ambient"])
        XCTAssertEqual(ToneCategory.primaryCases, [.distortion, .overdrive, .fuzz, .clean, .delay, .reverb, .modulation, .synth, .octave, .uncategorized])
        let roundTrip = try JSONDecoder().decode(LibraryIndex.self, from: JSONEncoder().encode(index))
        XCTAssertEqual(roundTrip.toneTags, index.toneTags)
        XCTAssertEqual(roundTrip.toneCategories["old"], .metal)
    }

    func testArrowKeysStartOnTheFirstToneAndStopAtTheEnds() {
        let ids = ["a", "b", "c"]
        XCTAssertNil(ToneKeys.moved(current: nil, over: [], downward: true), "no rows, no cursor")
        XCTAssertEqual(ToneKeys.moved(current: nil, over: ids, downward: true), "a")
        XCTAssertEqual(ToneKeys.moved(current: nil, over: ids, downward: false), "a")
        XCTAssertEqual(ToneKeys.moved(current: "a", over: ids, downward: true), "b")
        XCTAssertEqual(ToneKeys.moved(current: "c", over: ids, downward: true), "c")
        XCTAssertEqual(ToneKeys.moved(current: "a", over: ids, downward: false), "a")
        XCTAssertEqual(ToneKeys.moved(current: "gone", over: ids, downward: true), "a", "a stale cursor restarts on the first tone")
    }

    func testReturnAndSpaceNeedACursorOnARowThatIsStillShown() {
        XCTAssertEqual(ToneKeys.action(for: "\r"), .load)
        XCTAssertEqual(ToneKeys.action(for: "\u{3}"), .load)
        XCTAssertEqual(ToneKeys.action(for: " "), .favorite)
        XCTAssertNil(ToneKeys.action(for: "a"), "typing is not a shortcut")
        XCTAssertNil(ToneKeys.action(for: ToneKeys.down))
        XCTAssertNil(ToneKeys.action(for: nil))
        let ids = ["a", "b"]
        XCTAssertNil(ToneKeys.target(current: nil, over: ids), "nothing is loaded before an arrow key picks a tone")
        XCTAssertNil(ToneKeys.target(current: "gone", over: ids), "a filtered-out tone is never loaded by Return")
        XCTAssertEqual(ToneKeys.target(current: "b", over: ids), "b")
    }

    func testKeysStayAwayFromTypingAndFromAFocusedControl() {
        func scope(typing: Bool = false, controlFocused: Bool = false, pointerInside: Bool = false, nothingFocused: Bool = false) -> ToneKeys.Scope {
            ToneKeys.Scope(typing: typing, controlFocused: controlFocused, pointerInside: pointerInside, nothingFocused: nothingFocused)
        }
        XCTAssertTrue(scope(pointerInside: true).arrows, "pointer on the library: arrows move the cursor")
        XCTAssertTrue(scope(nothingFocused: true).arrows, "nothing focused: arrows move the cursor")
        XCTAssertTrue(scope(controlFocused: true, pointerInside: true).arrows, "a focused button still leaves the arrows alone")
        XCTAssertFalse(scope(typing: true, pointerInside: true).arrows, "never while typing")
        XCTAssertFalse(scope().arrows, "pointer elsewhere and a control focused: the sidebar keeps its arrows")
        XCTAssertFalse(scope(controlFocused: true, pointerInside: true).returnAndSpace, "Return belongs to the focused button")
        XCTAssertTrue(scope(pointerInside: true).returnAndSpace)
    }
}
