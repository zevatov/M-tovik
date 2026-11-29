import Foundation
import CoreGraphics

/// Fast Sakoe-Chiba banded DTW swipe-typing decoder backed by the bundled
/// 104k EN/RU frequency corpora and `LanguageScorer`.
public final class DtwSwipeDecoder {
    public static let resampleCount = 20
    public static let sakoeChibaRadius = 4

    private struct CharPair: Hashable {
        let first: Character
        let last: Character
    }

    private struct SwipeTemplate {
        let word: String
        let prior: Float
        let startX: Float
        let startY: Float
        let endX: Float
        let endY: Float
        let pathLength: Float
        let xs: [Float]
        let ys: [Float]
    }

    private struct LanguageIndex {
        let buckets: [CharPair: [SwipeTemplate]]
        let letterCenters: [(char: Character, x: Float, y: Float)]
    }

    public let scorer: LanguageScorer
    public var dtwScale: Float = 45.0
    public var endpointWeight: Float = 0.90
    public var priorWeight: Float = 0.55
    public var endpointSearchRadius: Float = 0.17

    private let lock = NSLock()
    private var indices: [KeyboardLanguage: LanguageIndex] = [:]

    public init(scorer: LanguageScorer = .shared) {
        self.scorer = scorer
    }

    public func preload(languages: [KeyboardLanguage] = [.en, .ru]) {
        for lang in languages {
            _ = index(for: lang)
        }
    }

    public func decode(
        trackpadPoints: [CGPoint],
        splitY: Double,
        language: KeyboardLanguage,
        shifted: Bool = false,
        maxResults: Int = 3
    ) -> [WordCandidate] {
        let kbPoints = trackpadPoints.map {
            KeyboardLayout.toKeyboardSpace(trackpadX: Double($0.x), trackpadY: Double($0.y), splitY: splitY)
        }
        return decode(keyboardPoints: kbPoints, language: language, shifted: shifted, maxResults: maxResults)
    }

    public func decode(
        keyboardPoints: [CGPoint],
        language: KeyboardLanguage,
        shifted: Bool = false,
        maxResults: Int = 3
    ) -> [WordCandidate] {
        guard keyboardPoints.count >= 2, maxResults > 0 else { return [] }
        let idx = index(for: language)

        let (inX, inY, inLength) = Self.resamplePolyline(keyboardPoints, count: Self.resampleCount)
        let n = Self.resampleCount
        let startX = inX[0]
        let startY = inY[0]
        let endX = inX[n - 1]
        let endY = inY[n - 1]
        let maxLenDiff = max(0.45, inLength * 0.65)

        let startCandidates = nearestKeys(toX: startX, y: startY, in: idx.letterCenters, maxCount: 4)
        let endCandidates = nearestKeys(toX: endX, y: endY, in: idx.letterCenters, maxCount: 4)

        var prevRow = [Float](repeating: 0, count: n)
        var currRow = [Float](repeating: 0, count: n)
        let inf: Float = 1e9

        var topWords: [(word: String, score: Float)] = []
        topWords.reserveCapacity(maxResults + 1)
        var worstKeptScore: Float = -.infinity

        for sChar in startCandidates {
            for eChar in endCandidates {
                guard let bucket = idx.buckets[CharPair(first: sChar, last: eChar)] else { continue }
                for tpl in bucket {
                    if abs(tpl.pathLength - inLength) > maxLenDiff {
                        continue
                    }

                    let sdx = startX - tpl.startX
                    let sdy = startY - tpl.startY
                    let edx = endX - tpl.endX
                    let edy = endY - tpl.endY
                    let endpointCost = sqrtf(sdx * sdx + sdy * sdy) + sqrtf(edx * edx + edy * edy)

                    let weightedPrior = priorWeight * tpl.prior
                    let optimisticUpperBound = -dtwScale * endpointWeight * endpointCost + weightedPrior
                    if topWords.count >= maxResults && optimisticUpperBound <= worstKeptScore {
                        continue
                    }

                    let maxAllowedMeanDtw: Float
                    if topWords.count >= maxResults {
                        let budget = (weightedPrior - worstKeptScore) / dtwScale - endpointWeight * endpointCost
                        maxAllowedMeanDtw = max(0.0, budget)
                    } else {
                        maxAllowedMeanDtw = inf
                    }

                    let meanDtw = bandedDTW(
                        ax: inX, ay: inY,
                        bx: tpl.xs, by: tpl.ys,
                        n: n,
                        radius: Self.sakoeChibaRadius,
                        maxAllowedMeanCost: maxAllowedMeanDtw,
                        prevRow: &prevRow,
                        currRow: &currRow
                    )

                    guard meanDtw < inf * 0.5 else { continue }

                    let totalScore = -dtwScale * (meanDtw + endpointWeight * endpointCost) + weightedPrior
                    if topWords.count < maxResults || totalScore > worstKeptScore {
                        if let existingIdx = topWords.firstIndex(where: { $0.word == tpl.word }) {
                            if totalScore > topWords[existingIdx].score {
                                topWords[existingIdx].score = totalScore
                            }
                        } else {
                            topWords.append((tpl.word, totalScore))
                        }
                        topWords.sort { $0.score > $1.score }
                        if topWords.count > maxResults {
                            topWords.removeLast()
                        }
                        if topWords.count == maxResults {
                            worstKeptScore = topWords[maxResults - 1].score
                        }
                    }
                }
            }
        }

        return topWords.map { item in
            let formatted = shifted
                ? item.word.prefix(1).uppercased() + item.word.dropFirst()
                : item.word
            return WordCandidate(text: formatted, score: Double(item.score))
        }
    }

    private func index(for language: KeyboardLanguage) -> LanguageIndex {
        lock.lock()
        if let cached = indices[language] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let built = buildIndex(for: language)
        lock.lock()
        if let existing = indices[language] {
            lock.unlock()
            return existing
        }
        indices[language] = built
        lock.unlock()
        return built
    }

    private func buildIndex(for language: KeyboardLanguage) -> LanguageIndex {
        let layout = KeyboardLayout.layout(language: language, layer: .letters)
        let keyMap = layout.characterKeyMap()
        let letterCenters: [(Character, Float, Float)] = layout.letterKeys.compactMap { key in
            guard let ch = key.label.lowercased().first else { return nil }
            return (ch, Float(key.center.x), Float(key.center.y))
        }

        var buckets: [CharPair: [SwipeTemplate]] = [:]
        let langCode = language.rawValue
        let allWords = scorer.frequencyStore.allWords(language: langCode)

        for entry in allWords {
            let word = entry.word.lowercased()
            guard word.count >= 2 else { continue }

            var rawPts: [CGPoint] = []
            rawPts.reserveCapacity(word.count)
            var collapsedFirst: Character?
            var collapsedLast: Character?
            var valid = true

            for ch in word {
                let mapped: Character = (language == .ru && ch == "ё") ? "е" : ch
                guard let key = keyMap[mapped] else {
                    valid = false
                    break
                }
                if collapsedFirst == nil { collapsedFirst = mapped }
                if collapsedLast != mapped {
                    rawPts.append(key.center)
                    collapsedLast = mapped
                }
            }

            guard valid, let firstChar = collapsedFirst, let lastChar = collapsedLast else { continue }
            if rawPts.count == 1 {
                rawPts.append(rawPts[0])
            }

            let (xs, ys, pathLen) = Self.resamplePolyline(rawPts, count: Self.resampleCount)
            let prior = Float(scorer.priorLogProbability(of: word, knownRank: entry.rank, language: langCode))
            let tpl = SwipeTemplate(
                word: word,
                prior: prior,
                startX: xs[0],
                startY: ys[0],
                endX: xs[Self.resampleCount - 1],
                endY: ys[Self.resampleCount - 1],
                pathLength: pathLen,
                xs: xs,
                ys: ys
            )
            buckets[CharPair(first: firstChar, last: lastChar), default: []].append(tpl)
        }

        return LanguageIndex(buckets: buckets, letterCenters: letterCenters)
    }

    private func nearestKeys(
        toX x: Float,
        y: Float,
        in centers: [(char: Character, x: Float, y: Float)],
        maxCount: Int
    ) -> [Character] {
        let sorted = centers
            .map { c -> (char: Character, dist: Float) in
                let dx = c.x - x
                let dy = c.y - y
                return (c.char, sqrtf(dx * dx + dy * dy))
            }
            .sorted { $0.dist < $1.dist }

        let withinRadius = sorted.filter { $0.dist <= endpointSearchRadius }.prefix(maxCount).map(\.char)
        if withinRadius.count >= 2 {
            return Array(withinRadius)
        }
        return Array(sorted.prefix(min(3, sorted.count)).map(\.char))
    }

    /// Sakoe-Chiba banded DTW returning mean Euclidean distance per alignment step.
    private func bandedDTW(
        ax: [Float], ay: [Float],
        bx: [Float], by: [Float],
        n: Int,
        radius: Int,
        maxAllowedMeanCost: Float,
        prevRow: inout [Float],
        currRow: inout [Float]
    ) -> Float {
        let inf: Float = 1e9
        let cutoffSum = maxAllowedMeanCost * Float(n)

        return ax.withUnsafeBufferPointer { axPtr in
            ay.withUnsafeBufferPointer { ayPtr in
                bx.withUnsafeBufferPointer { bxPtr in
                    by.withUnsafeBufferPointer { byPtr in
                        prevRow.withUnsafeMutableBufferPointer { prevBuf in
                            currRow.withUnsafeMutableBufferPointer { currBuf in
                                guard var prev = prevBuf.baseAddress,
                                      var curr = currBuf.baseAddress else { return inf }

                                for j in 0..<n { prev[j] = inf }

                                let d0x = axPtr[0] - bxPtr[0]
                                let d0y = ayPtr[0] - byPtr[0]
                                prev[0] = sqrtf(d0x * d0x + d0y * d0y)

                                let jEnd0 = min(n - 1, radius)
                                if jEnd0 >= 1 {
                                    for j in 1...jEnd0 {
                                        let dx = axPtr[0] - bxPtr[j]
                                        let dy = ayPtr[0] - byPtr[j]
                                        prev[j] = prev[j - 1] + sqrtf(dx * dx + dy * dy)
                                    }
                                }

                                for i in 1..<n {
                                    for j in 0..<n { curr[j] = inf }
                                    let jStart = max(0, i - radius)
                                    let jEnd = min(n - 1, i + radius)
                                    var rowMin = inf

                                    let axi = axPtr[i]
                                    let ayi = ayPtr[i]

                                    for j in jStart...jEnd {
                                        var bestPrev = prev[j]
                                        if j > 0 {
                                            let left = curr[j - 1]
                                            let diag = prev[j - 1]
                                            if left < bestPrev { bestPrev = left }
                                            if diag < bestPrev { bestPrev = diag }
                                        }
                                        let dx = axi - bxPtr[j]
                                        let dy = ayi - byPtr[j]
                                        let cost = bestPrev + sqrtf(dx * dx + dy * dy)
                                        curr[j] = cost
                                        if cost < rowMin { rowMin = cost }
                                    }

                                    if rowMin > cutoffSum {
                                        return inf
                                    }
                                    swap(&prev, &curr)
                                }

                                return prev[n - 1] / Float(n)
                            }
                        }
                    }
                }
            }
        }
    }

    public static func resamplePolyline(_ points: [CGPoint], count: Int) -> ([Float], [Float], Float) {
        guard !points.isEmpty, count > 1 else {
            let x = Float(points.first?.x ?? 0)
            let y = Float(points.first?.y ?? 0)
            return ([Float](repeating: x, count: count), [Float](repeating: y, count: count), 0)
        }

        var cumDist = [Double](repeating: 0, count: points.count)
        for i in 1..<points.count {
            let d = hypot(Double(points[i].x - points[i - 1].x), Double(points[i].y - points[i - 1].y))
            cumDist[i] = cumDist[i - 1] + d
        }

        let totalLength = cumDist[points.count - 1]
        if totalLength < 1e-6 {
            let x = Float(points[0].x)
            let y = Float(points[0].y)
            return ([Float](repeating: x, count: count), [Float](repeating: y, count: count), 0)
        }

        var outX = [Float](repeating: 0, count: count)
        var outY = [Float](repeating: 0, count: count)
        var segIdx = 0

        for k in 0..<count {
            let targetDist = (Double(k) / Double(count - 1)) * totalLength
            while segIdx + 1 < points.count - 1 && cumDist[segIdx + 1] < targetDist {
                segIdx += 1
            }
            let d0 = cumDist[segIdx]
            let d1 = cumDist[segIdx + 1]
            let span = max(1e-9, d1 - d0)
            let t = min(1.0, max(0.0, (targetDist - d0) / span))
            let p0 = points[segIdx]
            let p1 = points[segIdx + 1]
            outX[k] = Float(Double(p0.x) + t * Double(p1.x - p0.x))
            outY[k] = Float(Double(p0.y) + t * Double(p1.y - p0.y))
        }

        return (outX, outY, Float(totalLength))
    }
}
