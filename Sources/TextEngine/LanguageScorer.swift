import Foundation
import AppKit

public struct FrequencyEntry: Sendable, Equatable {
    public let word: String
    public let rank: Int

    public init(word: String, rank: Int) {
        self.word = word
        self.rank = rank
    }
}

public protocol FrequencyStore {
    /// 1-based frequency rank within the language corpus; nil when unknown.
    func rank(of word: String, language: String) -> Int?
    /// Words of exact character count `length`, ordered by ascending rank (most frequent first).
    func words(ofLength length: Int, language: String) -> [FrequencyEntry]
    /// All corpus words ordered by ascending rank.
    func allWords(language: String) -> [FrequencyEntry]
}

public struct EmptyFrequencyStore: FrequencyStore {
    public init() {}
    public func rank(of word: String, language: String) -> Int? { nil }
    public func words(ofLength length: Int, language: String) -> [FrequencyEntry] { [] }
    public func allWords(language: String) -> [FrequencyEntry] { [] }
}

/// In-memory fixture store for headless unit tests.
public final class InMemoryFrequencyStore: FrequencyStore {
    private var ranksByLang: [String: [String: Int]] = [:]
    private var byLengthByLang: [String: [Int: [FrequencyEntry]]] = [:]

    public init(wordsByLanguage: [String: [String]]) {
        for (lang, words) in wordsByLanguage {
            var ranks: [String: Int] = [:]
            var buckets: [Int: [FrequencyEntry]] = [:]
            for (idx, raw) in words.enumerated() {
                let w = raw.lowercased()
                guard ranks[w] == nil else { continue }
                let rank = idx + 1
                ranks[w] = rank
                buckets[w.count, default: []].append(FrequencyEntry(word: w, rank: rank))
            }
            ranksByLang[lang] = ranks
            byLengthByLang[lang] = buckets
        }
    }

    public func rank(of word: String, language: String) -> Int? {
        let lower = word.lowercased()
        if let r = ranksByLang[language]?[lower] { return r }
        if language == "ru" {
            if lower.contains("е"), let r = ranksByLang[language]?[lower.replacingOccurrences(of: "е", with: "ё")] {
                return r
            }
            if lower.contains("ё"), let r = ranksByLang[language]?[lower.replacingOccurrences(of: "ё", with: "е")] {
                return r
            }
        }
        return nil
    }

    public func words(ofLength length: Int, language: String) -> [FrequencyEntry] {
        byLengthByLang[language]?[length] ?? []
    }

    public func allWords(language: String) -> [FrequencyEntry] {
        (byLengthByLang[language]?.values.flatMap { $0 } ?? []).sorted { $0.rank < $1.rank }
    }
}

/// Production lexicon store adapted from `ReTypeR`: lazily loads
/// `frequency_<lang>.txt` (CC-BY-SA-4.0) from `Bundle.main`, supporting
/// binary-search rank lookup (`е↔ё` normalization) and length-bucketed lookup
/// for real-time Bayesian tap & swipe decoding.
public final class BundleFrequencyStore: FrequencyStore {
    private struct LanguageTable {
        let sortedWords: [String]
        let rankByIndex: [Int]
        let entriesByLength: [Int: [FrequencyEntry]]
        let allEntries: [FrequencyEntry]
    }

    private static let lock = NSLock()
    private static var tables: [String: LanguageTable] = [:]

    public init() {}

    public func preload(languages: [String] = ["en", "ru"]) {
        for lang in languages {
            _ = Self.table(for: lang)
        }
    }

    public func rank(of word: String, language: String) -> Int? {
        guard let table = Self.table(for: language) else { return nil }
        let lower = word.lowercased()
        if let rank = Self.binarySearchRank(of: lower, in: table) {
            return rank
        }
        if language == "ru" {
            if lower.contains("е") {
                let yo = lower.replacingOccurrences(of: "е", with: "ё")
                if let rank = Self.binarySearchRank(of: yo, in: table) {
                    return rank
                }
            }
            if lower.contains("ё") {
                let ye = lower.replacingOccurrences(of: "ё", with: "е")
                if let rank = Self.binarySearchRank(of: ye, in: table) {
                    return rank
                }
            }
        }
        return nil
    }

    public func words(ofLength length: Int, language: String) -> [FrequencyEntry] {
        Self.table(for: language)?.entriesByLength[length] ?? []
    }

    public func allWords(language: String) -> [FrequencyEntry] {
        Self.table(for: language)?.allEntries ?? []
    }

    private static func table(for language: String) -> LanguageTable? {
        lock.lock()
        if let cached = tables[language] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let url = Bundle.main.url(forResource: "frequency_\(language)", withExtension: "txt"),
              let raw = try? String(contentsOf: url, encoding: .utf8) else { return nil }

        var paired: [(word: String, rank: Int)] = []
        var byLength: [Int: [FrequencyEntry]] = [:]
        var allEntries: [FrequencyEntry] = []
        var seen = Set<String>()

        for (i, rawLine) in raw.split(separator: "\n").enumerated() {
            let word = rawLine.trimmingCharacters(in: .whitespaces).lowercased()
            guard !word.isEmpty, !seen.contains(word) else { continue }
            seen.insert(word)
            let rank = i + 1
            let entry = FrequencyEntry(word: word, rank: rank)
            paired.append((word, rank))
            allEntries.append(entry)
            byLength[word.count, default: []].append(entry)
        }
        paired.sort { $0.word < $1.word }

        let table = LanguageTable(
            sortedWords: paired.map { $0.word },
            rankByIndex: paired.map { $0.rank },
            entriesByLength: byLength,
            allEntries: allEntries
        )

        lock.lock()
        tables[language] = table
        lock.unlock()
        return table
    }

    private static func binarySearchRank(of word: String, in table: LanguageTable) -> Int? {
        var low = 0
        var high = table.sortedWords.count - 1
        while low <= high {
            let mid = (low + high) / 2
            let midWord = table.sortedWords[mid]
            if midWord == word { return table.rankByIndex[mid] }
            if midWord < word { low = mid + 1 } else { high = mid - 1 }
        }
        return nil
    }
}

/// Char-bigram language model adapted from `ReTypeR` (`bigram_ru.bin` / `bigram_en.bin`).
public final class BigramLanguageModel {
    private let side: Int
    private let counts: [UInt32]
    private let rowTotals: [Double]
    private let indexByChar: [Character: Int]

    public init?(resourceBase: String, alphabet: String) {
        guard let url = Bundle.main.url(forResource: resourceBase, withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return nil }
        let side = alphabet.count
        guard data.count == side * side * 2 else { return nil }
        self.side = side

        var counts: [UInt32] = []
        counts.reserveCapacity(side * side)
        var offset = data.startIndex
        for _ in 0..<(side * side) {
            let lo = UInt16(data[offset])
            let hi = UInt16(data[data.index(after: offset)])
            counts.append(UInt32(lo | (hi << 8)))
            offset = data.index(offset, offsetBy: 2)
        }
        self.counts = counts
        self.rowTotals = (0..<side).map { row in
            Double(counts[row * side..<(row + 1) * side].reduce(0, +))
        }
        var index: [Character: Int] = [:]
        for (i, ch) in alphabet.enumerated() { index[ch] = i }
        self.indexByChar = index
    }

    private func identifiers(of word: String) -> [Int] {
        var normalized = ""
        for ch in word.lowercased() {
            normalized.append(ch == "ё" ? "е" : ch)
        }
        return normalized.compactMap { indexByChar[$0] }
    }

    private func pairScore(_ a: Int, _ b: Int) -> Double {
        log((Double(counts[a * side + b]) + 1) / (rowTotals[a] + Double(side)))
    }

    public func averageScore(of word: String) -> Double? {
        let ids = identifiers(of: word)
        guard ids.count >= 2 else { return nil }
        var sum = 0.0
        for (a, b) in zip(ids, ids.dropFirst()) { sum += pairScore(a, b) }
        return sum / Double(ids.count - 1)
    }
}

/// Clean language scorer for `M-tovik` tap & swipe decoding, reusing `ReTypeR`'s
/// frequency corpora, bigram grids, phonotactic guards, and cached `NSSpellChecker`.
public final class LanguageScorer {
    public static let shared = LanguageScorer()

    public var frequencyStore: FrequencyStore = BundleFrequencyStore()

    private static let ruBigramModel = BigramLanguageModel(
        resourceBase: "bigram_ru",
        alphabet: "абвгдеёжзийклмнопрстуфхцчшщъыьэюя"
    )
    private static let enBigramModel = BigramLanguageModel(
        resourceBase: "bigram_en",
        alphabet: "abcdefghijklmnopqrstuvwxyz"
    )

    public let ruSingleLetters: Set<String> = ["а", "б", "в", "и", "к", "о", "с", "у", "я"]
    public let enSingleLetters: Set<String> = ["a", "i"]

    public let ruFunctionWords: Set<String> = [
        "а", "без", "близ", "бы", "был", "была", "было", "были", "в", "вам", "вас",
        "ведь", "во", "вот", "впрочем", "вы", "да", "для", "до", "его", "её", "ее", "ей",
        "ему", "если", "же", "за", "из", "или", "им", "ими", "их", "к", "как", "ко",
        "когда", "кто", "ли", "лишь", "мне", "мной", "мы", "на", "над", "не", "неё", "нее",
        "ней", "нет", "ним", "ними", "них", "но", "о", "об", "один", "она", "они",
        "оно", "от", "перед", "по", "под", "при", "про", "пусть", "с", "сам", "своё", "свое",
        "со", "так", "там", "то", "тоже", "тот", "ту", "ты", "у", "уж", "уже", "хоть",
        "чем", "через", "что", "чтобы", "эта", "эти", "это", "этой", "этот", "я",
        "ещё", "еще", "очень", "просто", "почти"
    ]

    public let enFunctionWords: Set<String> = [
        "a", "about", "after", "all", "also", "an", "and", "any", "are", "as", "at",
        "be", "because", "been", "but", "by", "can", "could", "did", "do", "does",
        "for", "from", "had", "has", "have", "he", "her", "him", "his", "how", "i",
        "if", "in", "into", "is", "it", "its", "just", "like", "may", "me", "more",
        "most", "my", "no", "not", "now", "of", "on", "one", "or", "other", "our",
        "out", "over", "she", "should", "so", "some", "such", "than", "that", "the",
        "their", "them", "then", "there", "these", "they", "this", "those", "to",
        "two", "up", "us", "was", "we", "were", "what", "when", "which", "who",
        "will", "with", "would", "you", "your"
    ]

    private static let spellCheckerProbeLock = NSLock()
    private static var spellCheckerProbeResult: Bool?

    private static let validatedCacheLock = NSLock()
    private static var validatedCache: [String: Bool] = [:]
    private static let validatedCacheLimit = 2048

    public init(frequencyStore: FrequencyStore = BundleFrequencyStore()) {
        self.frequencyStore = frequencyStore
    }

    public static func hasImpossibleCyrillicCluster(_ lower: String) -> Bool {
        if lower.hasPrefix("ь") || lower.hasPrefix("ъ") || lower.hasPrefix("ы") {
            return true
        }
        if lower.hasSuffix("ъ") || lower.contains("ьъ") || lower.contains("ъъ") || lower.contains("вьп") {
            return true
        }
        for (a, b) in zip(lower, lower.dropFirst()) where a == "ъ" {
            if !"еёюя".contains(b) { return true }
        }
        return false
    }

    public func bigramAverageScore(of word: String, language: String) -> Double? {
        switch language {
        case "ru": return Self.ruBigramModel?.averageScore(of: word)
        case "en": return Self.enBigramModel?.averageScore(of: word)
        default: return nil
        }
    }

    public func isKnownWord(_ word: String, language: String) -> Bool {
        let lower = word.lowercased()
        if language == "ru" && Self.hasImpossibleCyrillicCluster(lower) {
            return false
        }
        if lower.count == 1 {
            return language == "ru" ? ruSingleLetters.contains(lower) : enSingleLetters.contains(lower)
        }
        if language == "ru" && ruFunctionWords.contains(lower) { return true }
        if language == "en" && enFunctionWords.contains(lower) { return true }
        if frequencyStore.rank(of: lower, language: language) != nil { return true }
        if lower.count >= 4 && spellCheckerSaysValid(lower, language: language) {
            return true
        }
        return false
    }

    /// Computes unigram log-prior `log P(W)` for ranking candidates in Bayesian Tap & DTW decoders.
    public func priorLogProbability(of word: String, knownRank: Int? = nil, language: String) -> Double {
        let lower = word.lowercased()
        if language == "ru" && Self.hasImpossibleCyrillicCluster(lower) {
            return -25.0
        }

        if lower.count == 1 {
            let isSingle = (language == "ru" ? ruSingleLetters.contains(lower) : enSingleLetters.contains(lower))
            return isSingle ? -1.5 : -14.0
        }

        let rank = knownRank ?? frequencyStore.rank(of: lower, language: language)
        if let rank {
            var score = -log(Double(rank) + 1.0)
            if (language == "ru" && ruFunctionWords.contains(lower)) ||
               (language == "en" && enFunctionWords.contains(lower)) {
                score += 1.2
            }
            return score
        }

        // Fallback for OOV words: check cached NSSpellChecker, then char-bigram plausibility.
        if lower.count >= 4 && spellCheckerSaysValid(lower, language: language) {
            return -12.5
        }
        if let avgBigram = bigramAverageScore(of: lower, language: language) {
            return -14.0 + max(-6.0, min(0.0, avgBigram + 3.0))
        }
        return -18.0
    }

    public func words(ofLength length: Int, language: String) -> [FrequencyEntry] {
        frequencyStore.words(ofLength: length, language: language)
    }

    private func spellCheckerWorks() -> Bool {
        Self.spellCheckerProbeLock.lock()
        defer { Self.spellCheckerProbeLock.unlock() }
        if let cached = Self.spellCheckerProbeResult {
            return cached
        }
        let range = NSSpellChecker.shared.checkSpelling(of: "xxyyzzqquu", startingAt: 0)
        let works = (range.location != NSNotFound)
        Self.spellCheckerProbeResult = works
        return works
    }

    public func spellCheckerSaysValid(_ word: String, language: String) -> Bool {
        guard spellCheckerWorks() else { return false }

        let lower = word.lowercased()
        let cacheKey = lower.appending("|").appending(language)
        Self.validatedCacheLock.lock()
        let cached = Self.validatedCache[cacheKey]
        Self.validatedCacheLock.unlock()
        if let cached { return cached }

        // Avoid probing ALL-CAPS tokens: macOS NSSpellChecker treats arbitrary uppercase
        // strings as valid acronyms and returns NSNotFound.
        let capitalized = lower.capitalized
        let probes = capitalized == lower ? [lower] : [lower, capitalized]
        let valid = probes.contains { probe in
            let range = NSSpellChecker.shared.checkSpelling(
                of: probe,
                startingAt: 0,
                language: language,
                wrap: false,
                inSpellDocumentWithTag: 0,
                wordCount: nil
            )
            return range.location == NSNotFound
        }

        Self.validatedCacheLock.lock()
        if Self.validatedCache.count >= Self.validatedCacheLimit,
           let eldest = Self.validatedCache.keys.first {
            Self.validatedCache.removeValue(forKey: eldest)
        }
        Self.validatedCache[cacheKey] = valid
        Self.validatedCacheLock.unlock()
        return valid
    }
}
