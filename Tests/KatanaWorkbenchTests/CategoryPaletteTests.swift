import XCTest
import SwiftUI
@testable import KatanaWorkbench

final class CategoryPaletteTests: XCTestCase {
    /// The owner-approved rule-safe palette (6 December 2026): no red, orange or blue-family hues.
    func testCategoryTintsMatchTheApprovedPalette() {
        let approved: [ToneCategory: UInt32] = [
            .metal: 0x58595B, .distortion: 0xFF2D55, .overdrive: 0xFFCC00, .fuzz: 0xAF52DE,
            .clean: 0x28CD41, .ambient: 0x8E8E93, .delay: 0x7D53C6, .reverb: 0xA2845E,
            .modulation: 0xA7C94F, .synth: 0xC7A0F5, .octave: 0xFF9EBD,
        ]
        for category in ToneCategory.allCases {
            guard let hex = approved[category] else {
                XCTAssertEqual(category.tint, Color.secondary, "\(category) must stay secondary")
                continue
            }
            XCTAssertEqual(category.tint, Color(hex: hex), "\(category) drifted from the approved palette")
        }
        XCTAssertEqual(ToneCategory.allCases.count, approved.count + 1, "every category needs an approved entry")
    }
}
