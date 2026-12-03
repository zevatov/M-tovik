import Foundation
import Combine
import SwiftUI

/// Privacy-safe numerical usage statistics persisted in `UserDefaults`.
/// Stores strictly aggregate integer counts — never typed characters or text content.
@MainActor
public final class StatisticsManager: ObservableObject {
    public static let shared = StatisticsManager()

    private let defaults: UserDefaults

    private enum Keys {
        static let totalCharactersTyped = "mtovik.stats.totalCharactersTyped"
        static let totalWordsTyped = "mtovik.stats.totalWordsTyped"
        static let totalInteractions = "mtovik.stats.totalInteractions"
    }

    @Published public private(set) var totalCharactersTyped: Int {
        didSet { defaults.set(totalCharactersTyped, forKey: Keys.totalCharactersTyped) }
    }

    @Published public private(set) var totalWordsTyped: Int {
        didSet { defaults.set(totalWordsTyped, forKey: Keys.totalWordsTyped) }
    }

    @Published public private(set) var totalInteractions: Int {
        didSet { defaults.set(totalInteractions, forKey: Keys.totalInteractions) }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.totalCharactersTyped = defaults.integer(forKey: Keys.totalCharactersTyped)
        self.totalWordsTyped = defaults.integer(forKey: Keys.totalWordsTyped)
        self.totalInteractions = defaults.integer(forKey: Keys.totalInteractions)
    }

    public func record(charactersDelta: Int, wordsDelta: Int = 0, interactionsDelta: Int = 1) {
        if charactersDelta > 0 {
            totalCharactersTyped += charactersDelta
        }
        if wordsDelta > 0 {
            totalWordsTyped += wordsDelta
        }
        if interactionsDelta > 0 {
            totalInteractions += interactionsDelta
        }
    }

    public func reset() {
        totalCharactersTyped = 0
        totalWordsTyped = 0
        totalInteractions = 0
    }
}
