import XCTest
import AppKit
@testable import KatanaWorkbench

final class TitleAssetsTests: XCTestCase {
    func testEveryTitleAssetIsInTheCompiledCatalog() throws {
        let products = Bundle(for: TitleAssetsTests.self).bundleURL.deletingLastPathComponent()
        let resources = try XCTUnwrap(Bundle(url: products.appendingPathComponent("KatanaWorkbench_KatanaWorkbench.bundle")))
        for asset in TitleAsset.allCases {
            XCTAssertNotNil(resources.image(forResource: asset.rawValue), "Missing image set \(asset.rawValue)")
        }
    }
}
