import Foundation
import XCTest
@testable import KatanaWorkbench

final class LibraryTests: XCTestCase {
    func testImportPersistsAndExportsExactBytes() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let source = folder.appendingPathComponent("sample.tsl")
        let bytes = Data(#"{"formatRev":"0002","device":"KATANA MkII","name":"Sample Set","data":[[{"memo":"","paramSet":{"UserPatch%PatchName":["43","6C","65","61","6E","00"]}},{"memo":"","paramSet":{"UserPatch%PatchName":["4C","65","61","64","00"]}}]]}"#.utf8)
        try bytes.write(to: source)

        let store = await LibraryStore(folder: folder.appendingPathComponent("library"))
        await store.importFiles([source, source])
        let items = await store.livesets
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.toneNames, ["Clean", "Lead"])

        let reopened = await LibraryStore(folder: folder.appendingPathComponent("library"))
        let restored = await reopened.livesets
        XCTAssertEqual(restored, items)
        let output = folder.appendingPathComponent("exported.tsl")
        await reopened.export(try XCTUnwrap(restored.first), to: output)
        XCTAssertEqual(try Data(contentsOf: output), bytes)
    }

    func testRejectsMalformedFile() throws {
        XCTAssertThrowsError(try TSLInspector.inspect(Data("{}".utf8)))
    }
}
