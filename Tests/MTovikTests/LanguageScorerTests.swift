import XCTest
@testable import MTovik

final class LanguageScorerTests: XCTestCase {
    func testBundleFrequencyStoreLoadsRussianAndEnglishCorpora() {
        let store = BundleFrequencyStore()
        XCTAssertNotNil(store.rank(of: "hello", language: "en"))
        XCTAssertNotNil(store.rank(of: "привет", language: "ru"))
        // е <-> ё normalization
        XCTAssertNotNil(store.rank(of: "еще", language: "ru"))
        XCTAssertNotNil(store.rank(of: "ещё", language: "ru"))
        XCTAssertFalse(store.words(ofLength: 6, language: "ru").isEmpty)
    }

    func testImpossibleCyrillicClustersRejected() {
        XCTAssertTrue(LanguageScorer.hasImpossibleCyrillicCluster("ьаб"))
        XCTAssertTrue(LanguageScorer.hasImpossibleCyrillicCluster("приветъ"))
        XCTAssertTrue(LanguageScorer.hasImpossibleCyrillicCluster("съа"))
        XCTAssertFalse(LanguageScorer.hasImpossibleCyrillicCluster("съезд"))
        XCTAssertFalse(LanguageScorer.hasImpossibleCyrillicCluster("привет"))
    }

    func testBigramModelScoresValidRussianHigherThanGibberish() {
        let scorer = LanguageScorer()
        let good = scorer.bigramAverageScore(of: "привет", language: "ru")
        let bad = scorer.bigramAverageScore(of: "щъфй", language: "ru")
        XCTAssertNotNil(good)
        XCTAssertNotNil(bad)
        if let good, let bad {
            XCTAssertGreaterThan(good, bad)
        }
    }

    func testSpellCheckerDoesNotBlindlyAcceptAllCapsGibberish() {
        let scorer = LanguageScorer()
        XCTAssertFalse(scorer.spellCheckerSaysValid("QZXJKV", language: "en"))
        XCTAssertFalse(scorer.spellCheckerSaysValid("ЩЪФЙЦК", language: "ru"))
    }
}
