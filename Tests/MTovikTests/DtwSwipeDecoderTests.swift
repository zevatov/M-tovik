import XCTest
import CoreGraphics
@testable import MTovik

private final class SwipeMockTextInjector: TextInjecting {
    var text = ""

    func insertText(_ inserted: String) {
        text.append(inserted)
    }

    func pressBackspace(count: Int) {
        let n = min(count, text.count)
        text.removeLast(n)
    }

    func pressSpace() {
        text.append(" ")
    }

    func pressReturn() {
        text.append("\n")
    }

    func replaceTrailingCharacters(count: Int, with replacement: String) {
        pressBackspace(count: count)
        insertText(replacement)
    }
}

final class DtwSwipeDecoderTests: XCTestCase {
    private func synthesizeSwipePath(
        word: String,
        language: KeyboardLanguage,
        noiseU: Double = 0.012,
        noiseV: Double = 0.015
    ) -> [CGPoint] {
        let layout = KeyboardLayout.layout(language: language, layer: .letters)
        let keyMap = layout.characterKeyMap()
        var anchors: [CGPoint] = []
        for ch in word.lowercased() {
            let mapped: Character = (language == .ru && ch == "ё") ? "е" : ch
            guard let key = keyMap[mapped] else { continue }
            if anchors.last != key.center {
                anchors.append(key.center)
            }
        }
        guard anchors.count >= 2 else { return anchors }

        var path: [CGPoint] = []
        for i in 0..<(anchors.count - 1) {
            let a = anchors[i]
            let b = anchors[i + 1]
            let steps = 5
            for s in 0..<steps {
                let t = Double(s) / Double(steps)
                let jitterSign = ((i + s) % 2 == 0) ? 1.0 : -1.0
                let x = Double(a.x) + (Double(b.x - a.x) * t) + jitterSign * noiseU * 0.5
                let y = Double(a.y) + (Double(b.y - a.y) * t) - jitterSign * noiseV * 0.5
                path.append(CGPoint(x: x, y: y))
            }
        }
        path.append(anchors.last!)
        return path
    }

    func testFullCorpusSwipeDecodingAccuracyAndSub15MsLatency() {
        let scorer = LanguageScorer(frequencyStore: BundleFrequencyStore())
        let decoder = DtwSwipeDecoder(scorer: scorer)
        decoder.preload(languages: [.en, .ru])

        let enWords = ["hello", "world", "people", "system", "night"]
        var totalEnTime: TimeInterval = 0
        for word in enWords {
            let pts = synthesizeSwipePath(word: word, language: .en)
            let t0 = CFAbsoluteTimeGetCurrent()
            let results = decoder.decode(keyboardPoints: pts, language: .en, maxResults: 3)
            let dt = CFAbsoluteTimeGetCurrent() - t0
            totalEnTime += dt
            XCTAssertEqual(results.first?.text, word, "Expected '\(word)', got \(results.map(\.text))")
        }
        let avgEnMs = (totalEnTime / Double(enWords.count)) * 1000.0
        XCTAssertLessThan(avgEnMs, 15.0, "EN swipe decode latency \(avgEnMs) ms exceeded 15 ms")

        let ruWords = ["привет", "время", "работа", "город", "слово"]
        var totalRuTime: TimeInterval = 0
        for word in ruWords {
            let pts = synthesizeSwipePath(word: word, language: .ru)
            let t0 = CFAbsoluteTimeGetCurrent()
            let results = decoder.decode(keyboardPoints: pts, language: .ru, maxResults: 3)
            let dt = CFAbsoluteTimeGetCurrent() - t0
            totalRuTime += dt
            XCTAssertEqual(results.first?.text, word, "Expected '\(word)', got \(results.map(\.text))")
        }
        let avgRuMs = (totalRuTime / Double(ruWords.count)) * 1000.0
        XCTAssertLessThan(avgRuMs, 15.0, "RU swipe decode latency \(avgRuMs) ms exceeded 15 ms")
    }

    func testStreamingSwipeSessionAutoSpacingPunctuationCandidateAndDeleteWord() {
        let store = InMemoryFrequencyStore(wordsByLanguage: [
            "en": ["hello", "world", "helps", "word"],
            "ru": ["привет", "мир"]
        ])
        let scorer = LanguageScorer(frequencyStore: store)
        let swipeDecoder = DtwSwipeDecoder(scorer: scorer)
        let tapDecoder = BayesianTapDecoder(scorer: scorer)
        let injector = SwipeMockTextInjector()
        let session = TypingSessionController(
            initialLanguage: .en,
            decoder: tapDecoder,
            swipeDecoder: swipeDecoder,
            injector: injector
        )

        let splitY = 0.65
        let enLayout = KeyboardLayout.layout(language: .en, layer: .letters)

        // 1. Swipe "hello"
        let helloPts = synthesizeSwipePath(word: "hello", language: .en, noiseU: 0, noiseV: 0)
            .map { CGPoint(x: $0.x, y: $0.y * CGFloat(splitY)) }
        session.handleSwipeCompleted(trackpadPoints: helloPts, splitY: splitY)
        XCTAssertEqual(injector.text, "hello")

        // 2. Swipe "world" -> auto-inserts space between swiped words
        let worldPts = synthesizeSwipePath(word: "world", language: .en, noiseU: 0, noiseV: 0)
            .map { CGPoint(x: $0.x, y: $0.y * CGFloat(splitY)) }
        session.handleSwipeCompleted(trackpadPoints: worldPts, splitY: splitY)
        XCTAssertEqual(injector.text, "hello world")

        // 3. Replace "world" with candidate #2 if available (here "word" is rank 4 and similar shape)
        if session.candidates.count >= 2 {
            let alt = session.candidates[1].text
            session.selectCandidate(at: 1, appendSpace: true)
            XCTAssertEqual(injector.text, "hello \(alt)")
        }

        // 4. Tap period -> attaches tightly without extra space
        let periodKey = enLayout.keys.first { $0.id == "period" }!
        session.handleTap(
            trackpadX: Double(periodKey.center.x),
            trackpadY: Double(periodKey.center.y) * splitY,
            splitY: splitY,
            timestamp: 2.0
        )
        XCTAssertTrue(injector.text.hasSuffix("."))
        XCTAssertFalse(injector.text.hasSuffix(" ."))

        // 5. Switch to RU via Space swipe and swipe "привет"
        session.handleSpaceSwipeLanguageToggle()
        XCTAssertEqual(session.language, .ru)
        let ruPts = synthesizeSwipePath(word: "привет", language: .ru, noiseU: 0, noiseV: 0)
            .map { CGPoint(x: $0.x, y: $0.y * CGFloat(splitY)) }
        session.handleSwipeCompleted(trackpadPoints: ruPts, splitY: splitY)
        XCTAssertTrue(injector.text.hasSuffix("привет"))

        // 6. Backspace swipe left deletes entire "привет"
        session.handleBackspaceSwipeDeleteWord()
        XCTAssertFalse(injector.text.contains("привет"))
    }
}
