import XCTest
@testable import MTovik

final class UnicodeInjectorTests: XCTestCase {
    func testUnicodeChunkerSplitsLongStringsAndPreservesSurrogatePairs() {
        let longCyrillic = "Привет, это длинная строка для проверки чанкинга кириллицы!"
        let chunks = UnicodeChunker.utf16Chunks(of: longCyrillic, maxUnitsPerChunk: 16)
        XCTAssertGreaterThan(chunks.count, 1)
        for chunk in chunks {
            XCTAssertLessThanOrEqual(chunk.count, 16)
        }

        let reconstructed = chunks.flatMap { $0 }
        XCTAssertEqual(String(utf16CodeUnits: reconstructed, count: reconstructed.count), longCyrillic)
    }

    func testUnicodeChunkerDoesNotSplitSurrogatePairAtBoundary() {
        // 15 ASCII chars + 1 emoji (2 UTF-16 code units = surrogate pair) -> must split before emoji
        let text = String(repeating: "a", count: 15) + "🚀b"
        let chunks = UnicodeChunker.utf16Chunks(of: text, maxUnitsPerChunk: 16)
        XCTAssertEqual(chunks.count, 2)
        XCTAssertEqual(chunks[0].count, 15)
        XCTAssertEqual(chunks[1].count, 3)

        let reconstructed = chunks.flatMap { $0 }
        XCTAssertEqual(String(utf16CodeUnits: reconstructed, count: reconstructed.count), text)
    }
}
