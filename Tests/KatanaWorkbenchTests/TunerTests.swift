import XCTest
@testable import KatanaWorkbench

final class TunerTests: XCTestCase {
    func testGuitarStringsAndCents() {
        for expected in [82.41, 110.0, 146.83, 196.0, 246.94, 329.63] {
            let sampleRate = 44100.0
            let samples = (0..<8192).map { index in
                Float(0.25 * sin(2 * .pi * expected * Double(index) / sampleRate))
            }
            guard let measured = PitchDetector.frequency(samples, sampleRate: sampleRate) else {
                XCTFail("No pitch for \(expected) Hz")
                continue
            }
            XCTAssertEqual(measured, expected, accuracy: 1.0)
        }
        XCTAssertEqual(TunerReading.from(frequency: 440)?.note, "A")
        XCTAssertEqual(TunerReading.from(frequency: 440)?.octave, 4)
        XCTAssertEqual(TunerReading.from(frequency: 440 * pow(2, 12.0 / 1200))?.cents, 12)
    }

    func testSilenceAndNoiseAreNotNotes() {
        XCTAssertNil(PitchDetector.frequency(Array(repeating: 0, count: 8192), sampleRate: 44100))
        XCTAssertNil(PitchDetector.frequency(Array(repeating: 0.0001, count: 8192), sampleRate: 44100))
    }
}
