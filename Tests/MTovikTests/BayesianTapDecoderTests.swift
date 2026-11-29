import XCTest
@testable import MTovik

private final class MockTextInjector: TextInjecting {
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

final class BayesianTapDecoderTests: XCTestCase {
    private func trackpadCoords(for key: KeySpec, splitY: Double, offsetU: Double = 0, offsetV: Double = 0) -> (x: Double, y: Double) {
        let u = min(0.99, max(0.01, Double(key.center.x) + offsetU))
        let v = min(0.99, max(0.01, Double(key.center.y) + offsetV))
        return (u, v * splitY)
    }

    func testBayesianDecoderCorrectsOffCenterEnglishTapsToHello() {
        let store = InMemoryFrequencyStore(wordsByLanguage: [
            "en": ["the", "hello", "world", "helps", "jello"],
            "ru": ["привет", "мир"]
        ])
        let scorer = LanguageScorer(frequencyStore: store)
        let decoder = BayesianTapDecoder(scorer: scorer)
        let layout = KeyboardLayout.layout(language: .en, layer: .letters)
        let keyMap = layout.characterKeyMap()

        // Tap h-e-l-l-o with slight lateral drift on 'l' toward 'k'
        let taps: [TapSample] = [
            TapSample(u: Double(keyMap["h"]!.center.x), v: Double(keyMap["h"]!.center.y), literalChar: "h"),
            TapSample(u: Double(keyMap["e"]!.center.x), v: Double(keyMap["e"]!.center.y), literalChar: "e"),
            TapSample(u: Double(keyMap["l"]!.center.x), v: Double(keyMap["l"]!.center.y), literalChar: "l"),
            TapSample(u: Double(keyMap["k"]!.center.x) + 0.025, v: Double(keyMap["k"]!.center.y), literalChar: "k"),
            TapSample(u: Double(keyMap["o"]!.center.x), v: Double(keyMap["o"]!.center.y), literalChar: "o")
        ]

        let candidates = decoder.decode(taps: taps, layout: layout, maxResults: 3)
        XCTAssertEqual(candidates.first?.text, "hello")
    }

    func testTypingSessionAutoCorrectsRussianWordOnSpaceAndSupportsLanguageToggle() {
        let store = InMemoryFrequencyStore(wordsByLanguage: [
            "en": ["hello", "world"],
            "ru": ["привет", "пока", "тест"]
        ])
        let scorer = LanguageScorer(frequencyStore: store)
        let decoder = BayesianTapDecoder(scorer: scorer)
        let injector = MockTextInjector()
        let session = TypingSessionController(initialLanguage: .ru, decoder: decoder, injector: injector)

        let splitY = 0.65
        let ruLayout = KeyboardLayout.layout(language: .ru, layer: .letters)
        let ruKeys = ruLayout.characterKeyMap()

        // Tap Shift -> 'п', 'р', 'и', 'а' (miss near 'в'), 'е', 'т' -> Space
        let shiftKey = ruLayout.keys.first { $0.action == .shift }!
        let shiftPt = trackpadCoords(for: shiftKey, splitY: splitY)
        session.handleTap(trackpadX: shiftPt.x, trackpadY: shiftPt.y, splitY: splitY, timestamp: 1.0)

        let sequence: [Character] = ["п", "р", "и", "а", "е", "т"]
        for (idx, ch) in sequence.enumerated() {
            let key = ruKeys[ch]!
            let pt = trackpadCoords(for: key, splitY: splitY)
            session.handleTap(trackpadX: pt.x, trackpadY: pt.y, splitY: splitY, timestamp: 1.1 + Double(idx) * 0.08)
        }
        XCTAssertEqual(injector.text, "Приает")

        let spaceKey = ruLayout.keys.first { $0.action == .space }!
        let spacePt = trackpadCoords(for: spaceKey, splitY: splitY)
        session.handleTap(trackpadX: spacePt.x, trackpadY: spacePt.y, splitY: splitY, timestamp: 2.0)

        XCTAssertEqual(injector.text, "Привет ")

        // Switch language to EN via globe key and type "hi"
        let langKey = ruLayout.keys.first { $0.action == .switchLanguage }!
        let langPt = trackpadCoords(for: langKey, splitY: splitY)
        session.handleTap(trackpadX: langPt.x, trackpadY: langPt.y, splitY: splitY, timestamp: 2.2)
        XCTAssertEqual(session.language, .en)

        let enKeys = KeyboardLayout.layout(language: .en, layer: .letters).characterKeyMap()
        for ch in [Character("h"), Character("i")] {
            let pt = trackpadCoords(for: enKeys[ch]!, splitY: splitY)
            session.handleTap(trackpadX: pt.x, trackpadY: pt.y, splitY: splitY, timestamp: 2.4)
        }
        XCTAssertEqual(injector.text, "Привет hi")
    }

    func testBackspaceRemovesCharacterAndUpdatesCandidates() {
        let store = InMemoryFrequencyStore(wordsByLanguage: [
            "en": ["cat", "car"],
            "ru": []
        ])
        let scorer = LanguageScorer(frequencyStore: store)
        let injector = MockTextInjector()
        let session = TypingSessionController(initialLanguage: .en, decoder: BayesianTapDecoder(scorer: scorer), injector: injector)

        let splitY = 0.65
        let enLayout = KeyboardLayout.layout(language: .en, layer: .letters)
        let keys = enLayout.characterKeyMap()

        for ch in [Character("c"), Character("a"), Character("x")] {
            let pt = trackpadCoords(for: keys[ch]!, splitY: splitY)
            session.handleTap(trackpadX: pt.x, trackpadY: pt.y, splitY: splitY, timestamp: 1.0)
        }
        XCTAssertEqual(injector.text, "cax")

        let bsKey = enLayout.keys.first { $0.action == .backspace }!
        let bsPt = trackpadCoords(for: bsKey, splitY: splitY)
        session.handleTap(trackpadX: bsPt.x, trackpadY: bsPt.y, splitY: splitY, timestamp: 1.2)
        XCTAssertEqual(injector.text, "ca")
        XCTAssertEqual(session.currentTaps.count, 2)
    }
}
