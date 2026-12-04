import XCTest
import CoreGraphics
@testable import MTovik

final class CoreMLSwipeDecoderTests: XCTestCase {
    private func synthesizeRealisticTimedSwipe(
        word: String,
        language: KeyboardLanguage,
        splitY: Double = 0.65,
        seed: UInt64
    ) -> [TimedTouchSample] {
        let layout = KeyboardLayout.layout(language: language, layer: .letters)
        let keyMap = layout.characterKeyMap()
        var anchors: [CGPoint] = []
        for ch in word.lowercased() {
            let mapped: Character = (language == .ru && ch == "ё") ? "е" : ch
            guard let key = keyMap[mapped] else { continue }
            anchors.append(key.center)
        }
        guard anchors.count >= 2 else { return [] }

        // Deterministic PRNG for reproducible benchmark
        var state = seed &+ 1
        func nextUnit() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double((state >> 33) & 0x7FFF_FFFF) / Double(0x7FFF_FFFF)
        }
        func nextSigned() -> Double { (nextUnit() * 2.0) - 1.0 }

        var samples: [TimedTouchSample] = []
        var t: TimeInterval = 1.0
        for i in 0..<(anchors.count - 1) {
            let a = anchors[i]
            let b = anchors[i + 1]
            let steps = 5
            for s in 0..<steps {
                let frac = Double(s) / Double(steps)
                let eased = frac * frac * (3.0 - 2.0 * frac)
                let jx = nextSigned() * 0.016
                let jy = nextSigned() * 0.018
                let u = min(0.99, max(0.01, Double(a.x) + Double(b.x - a.x) * eased + jx))
                let v = min(0.99, max(0.01, Double(a.y) + Double(b.y - a.y) * eased + jy))
                t += (s == 0 ? 0.032 : 0.014)
                samples.append(TimedTouchSample(x: u, y: v * splitY, timestamp: t))
            }
        }
        let last = anchors.last!
        samples.append(TimedTouchSample(x: Double(last.x), y: Double(last.y) * splitY, timestamp: t + 0.03))
        return samples
    }

    func testSwipeKinematicsDetectsTurningCurvatureAndDwellSpeed() {
        // L-shaped swipe: right then up, slowing down at corner
        let samples = [
            TimedTouchSample(x: 0.1, y: 0.2 * 0.65, timestamp: 0.00),
            TimedTouchSample(x: 0.3, y: 0.2 * 0.65, timestamp: 0.02),
            TimedTouchSample(x: 0.5, y: 0.2 * 0.65, timestamp: 0.08), // dwell at corner
            TimedTouchSample(x: 0.5, y: 0.5 * 0.65, timestamp: 0.15),
            TimedTouchSample(x: 0.5, y: 0.8 * 0.65, timestamp: 0.18)
        ]
        let feats = SwipeKinematics.extractFeatures(from: samples, splitY: 0.65)
        XCTAssertEqual(feats.tensorData.count, 48 * 6)
        let peakCurvature = feats.curvature.max() ?? 0
        XCTAssertGreaterThan(peakCurvature, 0.35, "Expected sharp 90-deg corner curvature peak")
    }

    func testCoreMLModelsLoadAndOutperformOrMatchDTWWithSub10MsLatency() {
        let scorer = LanguageScorer(frequencyStore: BundleFrequencyStore())
        let dtw = DtwSwipeDecoder(scorer: scorer)
        let coreML = CoreMLSwipeDecoder(scorer: scorer, dtwFallback: dtw)
        coreML.preload(languages: [.en, .ru])

        XCTAssertTrue(coreML.isModelAvailable(for: .en), "SwipeCTC_EN model missing from bundle")
        XCTAssertTrue(coreML.isModelAvailable(for: .ru), "SwipeCTC_RU model missing from bundle")

        // Warm up CoreML pipelines so one-time first-inference compilation/JIT
        // does not skew per-word latency on shared CI runners.
        _ = coreML.decode(
            samples: synthesizeRealisticTimedSwipe(word: "hello", language: .en, seed: 1),
            splitY: 0.65,
            language: .en,
            maxResults: 3
        )
        _ = coreML.decode(
            samples: synthesizeRealisticTimedSwipe(word: "привет", language: .ru, seed: 2),
            splitY: 0.65,
            language: .ru,
            maxResults: 3
        )
        let maxAvgLatencyMs: Double = ProcessInfo.processInfo.environment["CI"] != nil ? 25.0 : 10.0

        let enCorpus = [
            "hello", "world", "people", "system", "night",
            "about", "think", "right", "house", "place",
            "water", "money", "music", "light", "story",
            "point", "today", "never", "under", "might"
        ]

        var coreMLCorrectEN = 0
        var dtwCorrectEN = 0
        var totalCoreMLTimeEN: TimeInterval = 0

        for (idx, word) in enCorpus.enumerated() {
            let samples = synthesizeRealisticTimedSwipe(word: word, language: .en, seed: UInt64(100 + idx))
            let t0 = CFAbsoluteTimeGetCurrent()
            let mlRes = coreML.decode(samples: samples, splitY: 0.65, language: .en, maxResults: 3)
            totalCoreMLTimeEN += CFAbsoluteTimeGetCurrent() - t0
            if mlRes.first?.text == word { coreMLCorrectEN += 1 }

            let dtwRes = dtw.decode(trackpadPoints: samples.map(\.cgPoint), splitY: 0.65, language: .en, maxResults: 3)
            if dtwRes.first?.text == word { dtwCorrectEN += 1 }
        }

        let avgCoreMLMsEN = (totalCoreMLTimeEN / Double(enCorpus.count)) * 1000.0
        print("[Benchmark EN] CoreML: \(coreMLCorrectEN)/\(enCorpus.count) (\(String(format: "%.2f", avgCoreMLMsEN)) ms/word) | DTW: \(dtwCorrectEN)/\(enCorpus.count)")
        XCTAssertLessThan(avgCoreMLMsEN, maxAvgLatencyMs, "EN CoreML latency \(avgCoreMLMsEN) ms exceeded \(maxAvgLatencyMs) ms")
        XCTAssertGreaterThanOrEqual(coreMLCorrectEN, dtwCorrectEN)
        XCTAssertGreaterThanOrEqual(coreMLCorrectEN, 17)

        let ruCorpus = [
            "привет", "время", "работа", "город", "слово",
            "жизнь", "место", "право", "деньги", "люди",
            "вопрос", "номер", "книга", "утро", "вечер",
            "ответ", "дорога", "минута", "правда", "земля"
        ]

        var coreMLCorrectRU = 0
        var dtwCorrectRU = 0
        var totalCoreMLTimeRU: TimeInterval = 0

        for (idx, word) in ruCorpus.enumerated() {
            let samples = synthesizeRealisticTimedSwipe(word: word, language: .ru, seed: UInt64(500 + idx))
            let t0 = CFAbsoluteTimeGetCurrent()
            let mlRes = coreML.decode(samples: samples, splitY: 0.65, language: .ru, maxResults: 3)
            totalCoreMLTimeRU += CFAbsoluteTimeGetCurrent() - t0
            if mlRes.first?.text == word { coreMLCorrectRU += 1 }

            let dtwRes = dtw.decode(trackpadPoints: samples.map(\.cgPoint), splitY: 0.65, language: .ru, maxResults: 3)
            if dtwRes.first?.text == word { dtwCorrectRU += 1 }
        }

        let avgCoreMLMsRU = (totalCoreMLTimeRU / Double(ruCorpus.count)) * 1000.0
        print("[Benchmark RU] CoreML: \(coreMLCorrectRU)/\(ruCorpus.count) (\(String(format: "%.2f", avgCoreMLMsRU)) ms/word) | DTW: \(dtwCorrectRU)/\(ruCorpus.count)")
        XCTAssertLessThan(avgCoreMLMsRU, maxAvgLatencyMs, "RU CoreML latency \(avgCoreMLMsRU) ms exceeded \(maxAvgLatencyMs) ms")
        XCTAssertGreaterThanOrEqual(coreMLCorrectRU, dtwCorrectRU)
        XCTAssertGreaterThanOrEqual(coreMLCorrectRU, 16)
    }

    func testContextRerankerAndHandOffsetCalibrator() {
        let reranker = ContextReranker()
        XCTAssertGreaterThan(
            reranker.bonus(for: "am", previousWords: ["i"], language: .en),
            reranker.bonus(for: "i", previousWords: ["i"], language: .en)
        )
        XCTAssertLessThan(
            reranker.bonus(for: "you", previousWords: ["the"], language: .en),
            0
        )

        var calibrator = HandOffsetCalibrator()
        for _ in 0..<20 {
            calibrator.observeResidual(du: 0.02, dv: -0.015)
        }
        XCTAssertGreaterThan(calibrator.biasU, 0.01)
        XCTAssertLessThan(calibrator.biasV, -0.008)
    }
}
