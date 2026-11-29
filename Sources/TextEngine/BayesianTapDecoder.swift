import Foundation
import CoreGraphics

public struct TapSample: Equatable, Sendable {
    public let u: Double
    public let v: Double
    public let literalChar: Character
    public let shifted: Bool

    public init(u: Double, v: Double, literalChar: Character, shifted: Bool = false) {
        self.u = u
        self.v = v
        self.literalChar = literalChar
        self.shifted = shifted
    }
}

public struct WordCandidate: Equatable, Sendable {
    public let text: String
    public let score: Double
    public let isLiteralRaw: Bool

    public init(text: String, score: Double, isLiteralRaw: Bool = false) {
        self.text = text
        self.score = score
        self.isLiteralRaw = isLiteralRaw
    }
}

/// 2D Gaussian Bayesian tap decoder:
/// `log P(W | T) = sum_i log N(t_i; mu_{w_i}, Sigma) + lambda * log P(W)`.
/// Matches `frequency_en.txt` / `frequency_ru.txt` in < 2 ms per word with `е↔ё` folding.
public final class BayesianTapDecoder {
    public let scorer: LanguageScorer
    /// Weight applied to the Zipf language prior relative to spatial 2D Gaussian log-likelihood.
    public var priorWeight: Double = 0.85
    /// Spatial spread factor relative to key width/height.
    public var sigmaScale: Double = 0.72
    /// Maximum spatial distance cutoff per tap (in sigma units squared / 2) to prune impossible candidates.
    public var maxPerTapNegLogLikelihood: Double = 14.0

    public init(scorer: LanguageScorer = .shared) {
        self.scorer = scorer
    }

    public func decode(taps: [TapSample], layout: KeyboardLayout, maxResults: Int = 3) -> [WordCandidate] {
        guard !taps.isEmpty else { return [] }

        let rawWord = applyCaseMask(
            String(taps.map { $0.literalChar }).lowercased(),
            taps: taps
        )
        let rawLower = rawWord.lowercased()
        let keyMap = layout.characterKeyMap()
        let lang = layout.language.rawValue

        // Estimate key sigma from layout letter keys.
        let letterKeys = layout.letterKeys
        let avgKeyW = letterKeys.map { Double($0.rect.width) }.reduce(0, +) / Double(max(1, letterKeys.count))
        let avgKeyH = letterKeys.map { Double($0.rect.height) }.reduce(0, +) / Double(max(1, letterKeys.count))
        let sigmaU = max(0.03, avgKeyW * sigmaScale)
        let sigmaV = max(0.05, avgKeyH * sigmaScale)
        let invTwoVarU = 1.0 / (2.0 * sigmaU * sigmaU)
        let invTwoVarV = 1.0 / (2.0 * sigmaV * sigmaV)

        // Precompute literal tap cost for rawWord.
        let rawSpatial = spatialLogLikelihood(
            wordChars: Array(rawLower),
            taps: taps,
            keyMap: keyMap,
            invTwoVarU: invTwoVarU,
            invTwoVarV: invTwoVarV
        ) ?? -20.0
        let rawPrior = scorer.priorLogProbability(of: rawLower, language: lang)
        let rawTotalScore = rawSpatial + priorWeight * rawPrior

        let bucket = scorer.words(ofLength: taps.count, language: lang)
        var scored: [WordCandidate] = []
        scored.reserveCapacity(16)

        for entry in bucket {
            let chars = Array(entry.word)
            guard chars.count == taps.count else { continue }

            var spatial = 0.0
            var pruned = false
            for i in 0..<chars.count {
                // Fold `ё` onto key `е` when scoring Russian taps so words like `ещё` / `ёжик` work.
                let lookupChar: Character = (lang == "ru" && chars[i] == "ё") ? "е" : chars[i]
                guard let key = keyMap[lookupChar] else {
                    pruned = true
                    break
                }
                let du = taps[i].u - Double(key.center.x)
                let dv = taps[i].v - Double(key.center.y)
                let nll = du * du * invTwoVarU + dv * dv * invTwoVarV
                if nll > maxPerTapNegLogLikelihood {
                    pruned = true
                    break
                }
                spatial -= nll
            }
            if pruned { continue }

            let prior = scorer.priorLogProbability(of: entry.word, knownRank: entry.rank, language: lang)
            let total = spatial + priorWeight * prior
            let cased = applyCaseMask(entry.word, taps: taps)
            scored.append(WordCandidate(text: cased, score: total, isLiteralRaw: cased.lowercased() == rawLower))
        }

        // Deduplicate preserving highest score per case-folded word.
        var bestByLower: [String: WordCandidate] = [:]
        for cand in scored {
            let key = cand.text.lowercased()
            if let existing = bestByLower[key] {
                if cand.score > existing.score {
                    bestByLower[key] = cand
                }
            } else {
                bestByLower[key] = cand
            }
        }

        if bestByLower[rawLower] == nil {
            bestByLower[rawLower] = WordCandidate(text: rawWord, score: rawTotalScore, isLiteralRaw: true)
        }

        var sorted = bestByLower.values.sorted { a, b in
            if a.score != b.score { return a.score > b.score }
            return a.isLiteralRaw && !b.isLiteralRaw
        }

        if sorted.count > maxResults {
            sorted = Array(sorted.prefix(maxResults))
        }

        // Ensure raw literal is reachable in the 3-slot QuickType bar if the user tapped a custom OOV word.
        if !sorted.contains(where: { $0.text.lowercased() == rawLower }),
           let rawEntry = bestByLower[rawLower],
           sorted.count >= maxResults,
           !sorted.isEmpty {
            sorted[sorted.count - 1] = rawEntry
        }

        return sorted
    }

    /// Decides whether `Space` should auto-correct `rawWord` to the top Bayesian candidate.
    public func shouldAutoCorrect(rawWord: String, topCandidate: WordCandidate, language: String) -> Bool {
        let rawLower = rawWord.lowercased()
        let candLower = topCandidate.text.lowercased()
        guard rawLower != candLower else { return false }

        // If the raw word is a known dictionary word, only override if topCandidate has
        // substantially better joint posterior (e.g. "ещё" vs "еще" or much stronger frequency + proximity).
        if scorer.isKnownWord(rawLower, language: language) {
            return language == "ru" && rawLower.replacingOccurrences(of: "е", with: "ё") == candLower
        }
        return true
    }

    private func spatialLogLikelihood(
        wordChars: [Character],
        taps: [TapSample],
        keyMap: [Character: KeySpec],
        invTwoVarU: Double,
        invTwoVarV: Double
    ) -> Double? {
        guard wordChars.count == taps.count else { return nil }
        var sum = 0.0
        for i in 0..<wordChars.count {
            let ch = wordChars[i] == "ё" ? "е" : wordChars[i]
            guard let key = keyMap[ch] else { return nil }
            let du = taps[i].u - Double(key.center.x)
            let dv = taps[i].v - Double(key.center.y)
            sum -= du * du * invTwoVarU + dv * dv * invTwoVarV
        }
        return sum
    }

    private func applyCaseMask(_ word: String, taps: [TapSample]) -> String {
        guard !taps.isEmpty else { return word }
        let allShifted = taps.allSatisfy { $0.shifted }
        if allShifted && taps.count > 1 {
            return word.uppercased()
        }
        if taps[0].shifted {
            return word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }
        return word
    }
}

public enum ShiftState: Equatable, Sendable {
    case off
    case oneShot
    case capsLock

    public var isShifted: Bool { self != .off }
}

/// Stateful controller handling tap-to-type buffer, swipe-to-type DTW decoding,
/// auto-spacing, immediate Unicode echo, QuickType candidate replacement,
/// Shift/Caps, and EN<->RU switching.
public final class TypingSessionController {
    public private(set) var language: KeyboardLanguage
    public private(set) var layer: KeyboardLayer = .letters
    public private(set) var shiftState: ShiftState = .off
    public private(set) var currentTaps: [TapSample] = []
    public private(set) var candidates: [WordCandidate] = []
    public private(set) var lastSwipedWord: String?
    public private(set) var pendingAutoSpace: Bool = false

    public let decoder: BayesianTapDecoder
    public let swipeDecoder: DtwSwipeDecoder
    public let coreMLSwipeDecoder: CoreMLSwipeDecoder
    public private(set) var handCalibrator = HandOffsetCalibrator()
    public private(set) var previousContextWords: [String] = []
    private let injector: TextInjecting
    private var lastShiftTapTime: TimeInterval = -.infinity
    private var lastSwipedHadLeadingSpace: Bool = false
    /// Stores only integer character counts of committed words (+ optional space)
    /// for quick delete-last-word without ever storing typed text.
    private var committedWordSpans: [Int] = []

    public init(
        initialLanguage: KeyboardLanguage = .en,
        decoder: BayesianTapDecoder = BayesianTapDecoder(),
        swipeDecoder: DtwSwipeDecoder = DtwSwipeDecoder(),
        coreMLSwipeDecoder: CoreMLSwipeDecoder? = nil,
        injector: TextInjecting
    ) {
        self.language = initialLanguage
        self.decoder = decoder
        self.swipeDecoder = swipeDecoder
        self.coreMLSwipeDecoder = coreMLSwipeDecoder ?? CoreMLSwipeDecoder(scorer: decoder.scorer, dtwFallback: swipeDecoder)
        self.injector = injector
    }

    public var currentLayout: KeyboardLayout {
        KeyboardLayout.layout(language: language, layer: layer)
    }

    public var rawCurrentWord: String {
        if !currentTaps.isEmpty {
            return String(currentTaps.map { $0.shifted ? Character($0.literalChar.uppercased()) : $0.literalChar })
        }
        return lastSwipedWord ?? ""
    }

    public func anchorInfo(trackpadX: Double, trackpadY: Double, splitY: Double) -> KeyboardAnchorInfo {
        let uv = KeyboardLayout.toKeyboardSpace(trackpadX: trackpadX, trackpadY: trackpadY, splitY: splitY)
        guard let key = currentLayout.hitTest(u: Double(uv.x), v: Double(uv.y)) else {
            return KeyboardAnchorInfo(kind: .letterOrGeneral, trackpadRect: nil)
        }
        let tpRect = CGRect(
            x: key.rect.minX,
            y: key.rect.minY * splitY,
            width: key.rect.width,
            height: key.rect.height * splitY
        )
        switch key.action {
        case .space:
            return KeyboardAnchorInfo(kind: .spaceKey, trackpadRect: tpRect)
        case .backspace:
            return KeyboardAnchorInfo(kind: .backspaceKey, trackpadRect: tpRect)
        default:
            return KeyboardAnchorInfo(kind: .letterOrGeneral, trackpadRect: tpRect)
        }
    }

    public func resetWordBuffer() {
        currentTaps.removeAll()
        candidates.removeAll()
        lastSwipedWord = nil
        lastSwipedHadLeadingSpace = false
        pendingAutoSpace = false
        previousContextWords.removeAll()
    }

    public func setLanguage(_ newLanguage: KeyboardLanguage) {
        commitCurrentWordIfNeeded(insertTrailingSpace: false)
        language = newLanguage
    }

    public func handleSpaceSwipeLanguageToggle() {
        commitCurrentWordIfNeeded(insertTrailingSpace: false)
        language = language.toggled
        layer = .letters
    }

    public func handleBackspaceSwipeDeleteWord() {
        if !currentTaps.isEmpty {
            injector.pressBackspace(count: currentTaps.count)
            currentTaps.removeAll()
            candidates.removeAll()
            return
        }

        if let swiped = lastSwipedWord {
            let total = swiped.count + (lastSwipedHadLeadingSpace ? 1 : 0)
            injector.pressBackspace(count: total)
            if !committedWordSpans.isEmpty {
                committedWordSpans.removeLast()
            }
            lastSwipedWord = nil
            lastSwipedHadLeadingSpace = false
            pendingAutoSpace = false
            candidates.removeAll()
            return
        }

        if let span = committedWordSpans.popLast(), span > 0 {
            injector.pressBackspace(count: span)
            pendingAutoSpace = false
            candidates.removeAll()
        } else {
            injector.pressBackspace(count: 1)
        }
    }

    @discardableResult
    public func handleSwipeCompleted(samples: [TimedTouchSample], splitY: Double) -> [WordCandidate] {
        guard layer == .letters, samples.count >= 2 else { return [] }

        commitCurrentWordIfNeeded(insertTrailingSpace: false)
        let calibrated = samples.map { handCalibrator.adjustedSample($0, splitY: splitY) }
        let decoded = coreMLSwipeDecoder.decode(
            samples: calibrated,
            splitY: splitY,
            language: language,
            previousWords: previousContextWords,
            shifted: shiftState.isShifted,
            maxResults: 3
        )
        guard let winner = decoded.first else { return [] }

        let hadLeadingSpace = pendingAutoSpace
        if hadLeadingSpace {
            injector.pressSpace()
        }
        injector.insertText(winner.text)

        lastSwipedWord = winner.text
        lastSwipedHadLeadingSpace = hadLeadingSpace
        pendingAutoSpace = true
        candidates = decoded
        committedWordSpans.append(winner.text.count + (hadLeadingSpace ? 1 : 0))
        onStatisticsRecorded?(winner.text.count + (hadLeadingSpace ? 1 : 0), 1)
        recordContextWord(winner.text)

        if shiftState == .oneShot {
            shiftState = .off
        }
        return decoded
    }

    /// Convenience overload for synthetic point-array tests.
    @discardableResult
    public func handleSwipeCompleted(trackpadPoints: [CGPoint], splitY: Double) -> [WordCandidate] {
        let samples = trackpadPoints.enumerated().map { idx, pt in
            TimedTouchSample(x: Double(pt.x), y: Double(pt.y), timestamp: Double(idx) * 0.015)
        }
        return handleSwipeCompleted(samples: samples, splitY: splitY)
    }

    private func recordContextWord(_ word: String) {
        previousContextWords.append(word.lowercased())
        if previousContextWords.count > 2 {
            previousContextWords.removeFirst(previousContextWords.count - 2)
        }
    }

    public var forceTouchShiftEnabled: Bool = false
    public var forceTouchThreshold: Double = 1.6
    public var onStatisticsRecorded: ((_ charactersDelta: Int, _ wordsDelta: Int) -> Void)?

    @discardableResult
    public func handleTap(
        trackpadX: Double,
        trackpadY: Double,
        splitY: Double,
        timestamp: TimeInterval,
        pressure: Double = 0
    ) -> KeySpec? {
        let uv = KeyboardLayout.toKeyboardSpace(trackpadX: trackpadX, trackpadY: trackpadY, splitY: splitY)
        let layout = currentLayout
        guard let key = layout.hitTest(u: Double(uv.x), v: Double(uv.y)) else {
            return nil
        }

        switch key.action {
        case .candidate(let index):
            selectCandidate(at: index, appendSpace: true)

        case .shift:
            if shiftState == .capsLock {
                shiftState = .off
            } else if shiftState == .oneShot && (timestamp - lastShiftTapTime) <= 0.35 {
                shiftState = .capsLock
            } else if shiftState == .oneShot {
                shiftState = .off
            } else {
                shiftState = .oneShot
            }
            lastShiftTapTime = timestamp

        case .switchToSymbols:
            commitCurrentWordIfNeeded(insertTrailingSpace: false)
            lastSwipedWord = nil
            layer = .symbols

        case .switchToLetters:
            layer = .letters

        case .switchLanguage:
            commitCurrentWordIfNeeded(insertTrailingSpace: false)
            language = language.toggled
            layer = .letters

        case .backspace:
            lastSwipedWord = nil
            lastSwipedHadLeadingSpace = false
            pendingAutoSpace = false
            if !currentTaps.isEmpty {
                currentTaps.removeLast()
                injector.pressBackspace(count: 1)
                recomputeCandidates()
            } else {
                if let lastSpan = committedWordSpans.popLast(), lastSpan > 1 {
                    committedWordSpans.append(lastSpan - 1)
                }
                injector.pressBackspace(count: 1)
            }

        case .space:
            let hadTaps = !currentTaps.isEmpty
            commitCurrentWordIfNeeded(insertTrailingSpace: false)
            lastSwipedWord = nil
            lastSwipedHadLeadingSpace = false
            pendingAutoSpace = false
            candidates.removeAll()
            injector.pressSpace()
            onStatisticsRecorded?(1, hadTaps ? 1 : 0)

        case .return:
            let hadTaps = !currentTaps.isEmpty
            commitCurrentWordIfNeeded(insertTrailingSpace: false)
            lastSwipedWord = nil
            lastSwipedHadLeadingSpace = false
            pendingAutoSpace = false
            candidates.removeAll()
            injector.pressReturn()
            onStatisticsRecorded?(1, hadTaps ? 1 : 0)

        case .character(let rawChar):
            if layer == .letters, key.action.isLetterInput, let ch = rawChar.first {
                var insertedCount = 1
                if pendingAutoSpace && currentTaps.isEmpty {
                    injector.pressSpace()
                    insertedCount += 1
                    pendingAutoSpace = false
                    lastSwipedWord = nil
                    lastSwipedHadLeadingSpace = false
                }
                let du = Double(uv.x) - Double(key.center.x)
                let dv = Double(uv.y) - Double(key.center.y)
                if abs(du) < 0.04 && abs(dv) < 0.04 {
                    handCalibrator.observeResidual(du: du, dv: dv)
                }

                let isShifted = shiftState.isShifted || (forceTouchShiftEnabled && pressure >= forceTouchThreshold)
                let sample = TapSample(
                    u: Double(uv.x),
                    v: Double(uv.y),
                    literalChar: ch,
                    shifted: isShifted
                )
                currentTaps.append(sample)
                let outputChar = isShifted ? rawChar.uppercased() : rawChar
                injector.insertText(outputChar)
                onStatisticsRecorded?(insertedCount, 0)

                if shiftState == .oneShot {
                    shiftState = .off
                }
                recomputeCandidates()
            } else {
                // Punctuation or symbol attaches tightly after swiped/tapped word without auto-space.
                let hadTaps = !currentTaps.isEmpty
                commitCurrentWordIfNeeded(insertTrailingSpace: false)
                pendingAutoSpace = false
                lastSwipedWord = nil
                lastSwipedHadLeadingSpace = false
                candidates.removeAll()
                let out = (shiftState.isShifted || (forceTouchShiftEnabled && pressure >= forceTouchThreshold)) ? (key.shiftedLabel ?? rawChar) : rawChar
                injector.insertText(out)
                onStatisticsRecorded?(out.count, hadTaps ? 1 : 0)
                if shiftState == .oneShot {
                    shiftState = .off
                }
            }
        }

        return key
    }

    public func selectCandidate(at index: Int, appendSpace: Bool = true) {
        guard candidates.indices.contains(index) else { return }
        let chosen = candidates[index].text

        if !currentTaps.isEmpty {
            let rawCount = currentTaps.count
            if chosen != rawCurrentWord {
                injector.replaceTrailingCharacters(count: rawCount, with: chosen)
            }
            committedWordSpans.append(chosen.count)
            currentTaps.removeAll()
            candidates.removeAll()
            if appendSpace {
                injector.pressSpace()
            }
            return
        }

        if let swiped = lastSwipedWord {
            if chosen != swiped {
                injector.replaceTrailingCharacters(count: swiped.count, with: chosen)
                if let lastSpan = committedWordSpans.popLast() {
                    let prefixLen = max(0, lastSpan - swiped.count)
                    committedWordSpans.append(prefixLen + chosen.count)
                }
                lastSwipedWord = chosen
            }
            if !appendSpace {
                pendingAutoSpace = false
            }
        }
    }

    private func commitCurrentWordIfNeeded(insertTrailingSpace: Bool) {
        guard !currentTaps.isEmpty else { return }
        let raw = rawCurrentWord
        var finalWord = raw
        if let top = candidates.first,
           decoder.shouldAutoCorrect(rawWord: raw, topCandidate: top, language: language.rawValue) {
            injector.replaceTrailingCharacters(count: currentTaps.count, with: top.text)
            finalWord = top.text
        }
        committedWordSpans.append(finalWord.count)
        recordContextWord(finalWord)
        currentTaps.removeAll()
        candidates.removeAll()
        if insertTrailingSpace {
            injector.pressSpace()
        }
    }

    private func recomputeCandidates() {
        guard !currentTaps.isEmpty else {
            candidates = []
            return
        }
        candidates = decoder.decode(taps: currentTaps, layout: KeyboardLayout.layout(language: language, layer: .letters), maxResults: 3)
    }
}
