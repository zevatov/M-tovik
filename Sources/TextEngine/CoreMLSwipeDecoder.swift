import Foundation
import CoreML
import CoreGraphics

/// Flat-array Prefix Trie for fast CTC prefix-constrained beam search over the
/// 104k EN/RU frequency corpora.
public final class SwipePrefixTrie {
    public struct Node {
        public let charID: Int
        public var children: [Int: Int] = [:]
        public var terminalWord: String?
        public var terminalPrior: Float = -.infinity
        public var bestSubtreeRank: Int = Int.max
    }

    public private(set) var nodes: [Node] = [Node(charID: 0)]
    public let alphabet: [Character]
    public let charToID: [Character: Int]

    public init(language: KeyboardLanguage, scorer: LanguageScorer) {
        let chars: [Character]
        switch language {
        case .en:
            chars = Array("abcdefghijklmnopqrstuvwxyz")
        case .ru:
            chars = Array("абвгдежзийклмнопрстуфхцчшщъыьэюя")
        }
        self.alphabet = chars

        var map: [Character: Int] = [:]
        for (i, ch) in chars.enumerated() {
            map[ch] = i + 1 // 0 reserved for CTC blank
        }
        self.charToID = map

        let langCode = language.rawValue
        let entries = scorer.frequencyStore.allWords(language: langCode)
        for entry in entries {
            let word = entry.word.lowercased()
            guard word.count >= 2, word.count <= 20 else { continue }
            var ids: [Int] = []
            ids.reserveCapacity(word.count)
            var valid = true
            for ch in word {
                let mapped: Character = (language == .ru && ch == "ё") ? "е" : ch
                guard let id = map[mapped] else {
                    valid = false
                    break
                }
                ids.append(id)
            }
            guard valid else { continue }

            let prior = Float(scorer.priorLogProbability(of: word, knownRank: entry.rank, language: langCode))
            insert(word: word, charIDs: ids, rank: entry.rank, prior: prior)
        }
    }

    private func insert(word: String, charIDs: [Int], rank: Int, prior: Float) {
        var nodeIdx = 0
        if rank < nodes[0].bestSubtreeRank {
            nodes[0].bestSubtreeRank = rank
        }
        for id in charIDs {
            if let existing = nodes[nodeIdx].children[id] {
                nodeIdx = existing
            } else {
                let newIdx = nodes.count
                nodes.append(Node(charID: id))
                nodes[nodeIdx].children[id] = newIdx
                nodeIdx = newIdx
            }
            if rank < nodes[nodeIdx].bestSubtreeRank {
                nodes[nodeIdx].bestSubtreeRank = rank
            }
        }
        // Keep the higher-prior (more frequent) spelling if folded (e.g. еще vs ещё)
        if nodes[nodeIdx].terminalWord == nil || prior > nodes[nodeIdx].terminalPrior {
            nodes[nodeIdx].terminalWord = word
            nodes[nodeIdx].terminalPrior = prior
        }
    }
}

/// Lightweight 1-2 previous-word context reranker for disambiguating
/// geometrically similar swipe words (e.g., "in/on", "the/they", "в/и").
public struct ContextReranker: Sendable {
    private static let enDeterminers: Set<String> = ["a", "an", "the", "this", "that", "my", "your", "our", "his", "her"]
    private static let enPrepositions: Set<String> = ["in", "on", "at", "to", "for", "from", "with", "by", "of"]
    private static let enSubjectPronouns: Set<String> = ["i", "you", "we", "they", "he", "she", "it"]
    private static let ruPrepositions: Set<String> = ["в", "во", "на", "к", "ко", "по", "с", "со", "у", "о", "об", "от", "до", "из", "за", "под", "при", "про", "для"]
    private static let ruSubjectPronouns: Set<String> = ["я", "ты", "мы", "вы", "он", "она", "оно", "они"]

    public init() {}

    public func bonus(for candidate: String, previousWords: [String], language: KeyboardLanguage) -> Float {
        guard let prev = previousWords.last?.lowercased() else { return 0 }
        let cand = candidate.lowercased()

        // Discourage immediate identical word repetition unless very rare (usually unintended)
        if cand == prev {
            return -1.2
        }

        switch language {
        case .en:
            if Self.enDeterminers.contains(prev) && Self.enSubjectPronouns.contains(cand) {
                return -1.0
            }
            if Self.enPrepositions.contains(prev) && Self.enPrepositions.contains(cand) {
                return -0.6
            }
            if prev == "i" && (cand == "am" || cand == "will" || cand == "have" || cand == "was" || cand == "can" || cand == "want" || cand == "think" || cand == "need") {
                return 0.7
            }
            if prev == "to" && (cand == "be" || cand == "do" || cand == "go" || cand == "see" || cand == "make" || cand == "get" || cand == "the") {
                return 0.5
            }
        case .ru:
            if Self.ruPrepositions.contains(prev) && Self.ruPrepositions.contains(cand) {
                return -0.6
            }
            if Self.ruSubjectPronouns.contains(prev) && (cand == "буду" || cand == "могу" || cand == "хочу" || cand == "знаю" || cand == "думаю" || cand == "люблю") {
                return 0.5
            }
        }
        return 0
    }
}

/// Optional adaptive per-session hand offset bias `(du, dv)` clamped to +/- 0.035.
/// Stores zero typed text — only an EMA spatial coordinate drift.
public struct HandOffsetCalibrator: Sendable {
    public private(set) var biasU: Double = 0
    public private(set) var biasV: Double = 0
    public let maxBias: Double = 0.035
    public let alpha: Double = 0.08

    public init() {}

    public mutating func observeResidual(du: Double, dv: Double) {
        biasU = min(maxBias, max(-maxBias, biasU * (1.0 - alpha) + du * alpha))
        biasV = min(maxBias, max(-maxBias, biasV * (1.0 - alpha) + dv * alpha))
    }

    public func adjustedSample(_ sample: TimedTouchSample, splitY: Double) -> TimedTouchSample {
        TimedTouchSample(
            x: min(1.0, max(0.0, sample.x - biasU)),
            y: min(splitY, max(0.0, sample.y - biasV * splitY)),
            timestamp: sample.timestamp,
            pressure: sample.pressure
        )
    }
}

/// Neural CoreML Swipe-Typing Decoder (`SwipeCTC_EN` / `SwipeCTC_RU`) with
/// Prefix-Constrained CTC Beam Search over `SwipePrefixTrie`, Context Reranking,
/// and automatic fallback to `DtwSwipeDecoder` if a model bundle is unavailable.
public final class CoreMLSwipeDecoder {
    public let scorer: LanguageScorer
    public let dtwFallback: DtwSwipeDecoder
    public let contextReranker = ContextReranker()

    public var beamWidth: Int = 24
    public var topCharsPerStep: Int = 6
    public var priorWeight: Float = 0.35

    private let lock = NSLock()
    private var models: [KeyboardLanguage: MLModel] = [:]
    private var tries: [KeyboardLanguage: SwipePrefixTrie] = [:]

    public init(scorer: LanguageScorer = .shared, dtwFallback: DtwSwipeDecoder? = nil) {
        self.scorer = scorer
        self.dtwFallback = dtwFallback ?? DtwSwipeDecoder(scorer: scorer)
    }

    public func preload(languages: [KeyboardLanguage] = [.en, .ru]) {
        for lang in languages {
            _ = loadModel(for: lang)
            _ = loadTrie(for: lang)
        }
        dtwFallback.preload(languages: languages)
    }

    public func isModelAvailable(for language: KeyboardLanguage) -> Bool {
        loadModel(for: language) != nil
    }

    public func decode(
        samples: [TimedTouchSample],
        splitY: Double,
        language: KeyboardLanguage,
        previousWords: [String] = [],
        shifted: Bool = false,
        maxResults: Int = 3
    ) -> [WordCandidate] {
        guard samples.count >= 2 else { return [] }

        guard let model = loadModel(for: language) else {
            return dtwFallback.decode(
                trackpadPoints: samples.map(\.cgPoint),
                splitY: splitY,
                language: language,
                shifted: shifted,
                maxResults: maxResults
            )
        }

        let trie = loadTrie(for: language)
        let features = SwipeKinematics.extractFeatures(from: samples, splitY: splitY)

        guard let logProbs = runInference(model: model, tensorData: features.tensorData, vocabSize: trie.alphabet.count + 1) else {
            return dtwFallback.decode(
                trackpadPoints: samples.map(\.cgPoint),
                splitY: splitY,
                language: language,
                shifted: shifted,
                maxResults: maxResults
            )
        }

        let decoded = prefixConstrainedCTCBeamSearch(
            logProbs: logProbs,
            timeSteps: SwipeKinematics.sequenceLength,
            vocabSize: trie.alphabet.count + 1,
            trie: trie,
            language: language,
            previousWords: previousWords,
            shifted: shifted,
            maxResults: maxResults
        )

        if decoded.isEmpty {
            return dtwFallback.decode(
                trackpadPoints: samples.map(\.cgPoint),
                splitY: splitY,
                language: language,
                shifted: shifted,
                maxResults: maxResults
            )
        }
        return decoded
    }

    private func loadModel(for language: KeyboardLanguage) -> MLModel? {
        lock.lock()
        if let existing = models[language] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let name = language == .en ? "SwipeCTC_EN" : "SwipeCTC_RU"
        let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc")
            ?? Bundle.main.url(forResource: name, withExtension: "mlpackage")
        guard let modelURL = url else { return nil }

        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine

        guard let compiledURL = try? (modelURL.pathExtension == "mlpackage" ? MLModel.compileModel(at: modelURL) : modelURL),
              let model = try? MLModel(contentsOf: compiledURL, configuration: config) else {
            return nil
        }

        lock.lock()
        models[language] = model
        lock.unlock()
        return model
    }

    private func loadTrie(for language: KeyboardLanguage) -> SwipePrefixTrie {
        lock.lock()
        if let existing = tries[language] {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let built = SwipePrefixTrie(language: language, scorer: scorer)
        lock.lock()
        if let existing = tries[language] {
            lock.unlock()
            return existing
        }
        tries[language] = built
        lock.unlock()
        return built
    }

    private func runInference(model: MLModel, tensorData: [Float], vocabSize: Int) -> [Float]? {
        let shape: [NSNumber] = [1, NSNumber(value: SwipeKinematics.sequenceLength), NSNumber(value: SwipeKinematics.featureChannels)]
        guard let array = try? MLMultiArray(shape: shape, dataType: .float32) else { return nil }

        let ptr = array.dataPointer.assumingMemoryBound(to: Float.self)
        tensorData.withUnsafeBufferPointer { src in
            guard let base = src.baseAddress else { return }
            ptr.update(from: base, count: tensorData.count)
        }

        guard let provider = try? MLDictionaryFeatureProvider(dictionary: ["features": MLFeatureValue(multiArray: array)]),
              let output = try? model.prediction(from: provider),
              let outArray = output.featureValue(for: "log_probs")?.multiArrayValue else {
            return nil
        }

        let total = SwipeKinematics.sequenceLength * vocabSize
        var result = [Float](repeating: -30.0, count: total)
        let strides = outArray.strides.map(\.intValue)
        let tStride = strides.count >= 3 ? strides[1] : vocabSize
        let vStride = strides.count >= 3 ? strides[2] : 1

        if outArray.dataType == .float32 {
            let outPtr = outArray.dataPointer.assumingMemoryBound(to: Float.self)
            for t in 0..<SwipeKinematics.sequenceLength {
                for v in 0..<vocabSize {
                    result[t * vocabSize + v] = outPtr[t * tStride + v * vStride]
                }
            }
        } else {
            #if arch(arm64)
            if outArray.dataType == .float16 {
                let outPtr = outArray.dataPointer.assumingMemoryBound(to: Float16.self)
                for t in 0..<SwipeKinematics.sequenceLength {
                    for v in 0..<vocabSize {
                        result[t * vocabSize + v] = Float(outPtr[t * tStride + v * vStride])
                    }
                }
                return result
            }
            #endif
            for t in 0..<SwipeKinematics.sequenceLength {
                for v in 0..<vocabSize {
                    result[t * vocabSize + v] = outArray[[0, t, v] as [NSNumber]].floatValue
                }
            }
        }
        return result
    }

    private func prefixConstrainedCTCBeamSearch(
        logProbs: [Float],
        timeSteps: Int,
        vocabSize: Int,
        trie: SwipePrefixTrie,
        language: KeyboardLanguage,
        previousWords: [String],
        shifted: Bool,
        maxResults: Int
    ) -> [WordCandidate] {
        struct BeamScores {
            var pBlank: Float = -.infinity
            var pNonBlank: Float = -.infinity
            var total: Float { CoreMLSwipeDecoder.logAddExp(pBlank, pNonBlank) }
        }

        var beams: [Int: BeamScores] = [0: BeamScores(pBlank: 0.0, pNonBlank: -.infinity)]
        let nodes = trie.nodes

        for t in 0..<timeSteps {
            let rowOffset = t * vocabSize
            let lpBlank = logProbs[rowOffset]

            // Pick top non-blank characters at step t.
            var topChars: [(charID: Int, lp: Float)] = []
            topChars.reserveCapacity(vocabSize)
            for c in 1..<vocabSize {
                let lp = logProbs[rowOffset + c]
                if lp > -9.0 {
                    topChars.append((c, lp))
                }
            }
            topChars.sort { $0.lp > $1.lp }
            if topChars.count > topCharsPerStep {
                topChars.removeLast(topChars.count - topCharsPerStep)
            }

            var nextBeams: [Int: BeamScores] = [:]
            nextBeams.reserveCapacity(beamWidth * 3)

            for (nodeIdx, score) in beams {
                let totalScore = score.total
                let node = nodes[nodeIdx]

                // 1. Blank transition stays at nodeIdx.
                var bEntry = nextBeams[nodeIdx] ?? BeamScores()
                bEntry.pBlank = Self.logAddExp(bEntry.pBlank, totalScore + lpBlank)
                nextBeams[nodeIdx] = bEntry

                // 2. Non-blank character transitions constrained by Trie.
                for (cID, lpChar) in topChars {
                    if cID == node.charID && nodeIdx != 0 {
                        // Repeat same character without advancing (collapsing CTC repeats).
                        var sameEntry = nextBeams[nodeIdx] ?? BeamScores()
                        sameEntry.pNonBlank = Self.logAddExp(sameEntry.pNonBlank, score.pNonBlank + lpChar)
                        nextBeams[nodeIdx] = sameEntry

                        // Advance to child only if separated by a CTC blank (double letter, e.g. "ll").
                        if let childIdx = node.children[cID], score.pBlank > -1e8 {
                            var childEntry = nextBeams[childIdx] ?? BeamScores()
                            childEntry.pNonBlank = Self.logAddExp(childEntry.pNonBlank, score.pBlank + lpChar)
                            nextBeams[childIdx] = childEntry
                        }
                    } else if let childIdx = node.children[cID] {
                        var childEntry = nextBeams[childIdx] ?? BeamScores()
                        childEntry.pNonBlank = Self.logAddExp(childEntry.pNonBlank, totalScore + lpChar)
                        nextBeams[childIdx] = childEntry
                    }
                }
            }

            if nextBeams.count > beamWidth {
                let sorted = nextBeams.sorted { $0.value.total > $1.value.total }.prefix(beamWidth)
                beams = Dictionary(uniqueKeysWithValues: sorted.map { ($0.key, $0.value) })
            } else {
                beams = nextBeams
            }
        }

        var candidates: [WordCandidate] = []
        for (nodeIdx, score) in beams {
            let node = nodes[nodeIdx]
            guard let word = node.terminalWord else { continue }
            let ctxBonus = contextReranker.bonus(for: word, previousWords: previousWords, language: language)
            let combined = score.total + priorWeight * node.terminalPrior + ctxBonus
            let formatted = shifted ? (word.prefix(1).uppercased() + word.dropFirst()) : word
            candidates.append(WordCandidate(text: formatted, score: Double(combined)))
        }

        candidates.sort { $0.score > $1.score }
        if candidates.count > maxResults {
            candidates.removeLast(candidates.count - maxResults)
        }
        return candidates
    }

    private static func logAddExp(_ a: Float, _ b: Float) -> Float {
        if a == -.infinity { return b }
        if b == -.infinity { return a }
        if a > b {
            return a + log1pf(expf(b - a))
        }
        return b + log1pf(expf(a - b))
    }
}
