import XCTest
@testable import MTovik

final class KeyboardLayoutTests: XCTestCase {
    func testEnglishAndRussianLayoutsContainAllExpectedLetters() {
        let en = KeyboardLayout.layout(language: .en, layer: .letters)
        let enChars = Set(en.letterKeys.compactMap { $0.label.first })
        XCTAssertEqual(enChars.count, 26)
        XCTAssertTrue(enChars.contains("q") && enChars.contains("m"))

        let ru = KeyboardLayout.layout(language: .ru, layer: .letters)
        let ruChars = Set(ru.letterKeys.compactMap { $0.label.first })
        XCTAssertEqual(ruChars.count, 32)
        XCTAssertTrue(ruChars.contains("й") && ruChars.contains("ъ") && ruChars.contains("э") && ruChars.contains("ю"))
    }

    func testToKeyboardSpaceMapsSplitYLinearly() {
        let top = KeyboardLayout.toKeyboardSpace(trackpadX: 0.5, trackpadY: 0.65, splitY: 0.65)
        XCTAssertEqual(Double(top.x), 0.5, accuracy: 1e-6)
        XCTAssertEqual(Double(top.y), 1.0, accuracy: 1e-6)

        let mid = KeyboardLayout.toKeyboardSpace(trackpadX: 0.25, trackpadY: 0.325, splitY: 0.65)
        XCTAssertEqual(Double(mid.x), 0.25, accuracy: 1e-6)
        XCTAssertEqual(Double(mid.y), 0.5, accuracy: 1e-6)
    }

    func testSystemLayoutDetectorResolvesLanguages() {
        XCTAssertEqual(SystemLayoutDetector.languageCode(for: "com.apple.keylayout.Russian"), "ru")
        XCTAssertEqual(SystemLayoutDetector.languageCode(for: "com.apple.keylayout.RussianWin"), "ru")
        XCTAssertEqual(SystemLayoutDetector.languageCode(for: "com.apple.keylayout.US"), "en")
        XCTAssertEqual(SystemLayoutDetector.languageCode(for: "com.apple.keylayout.ABC"), "en")
    }
}
