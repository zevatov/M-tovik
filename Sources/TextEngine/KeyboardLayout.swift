import Foundation
import Carbon

public enum KeyboardLanguage: String, CaseIterable, Sendable, Codable, Identifiable {
    case en
    case ru

    public var id: String { rawValue }

    public var displayCode: String {
        switch self {
        case .en: return "EN"
        case .ru: return "RU"
        }
    }

    public var toggled: KeyboardLanguage {
        self == .en ? .ru : .en
    }
}

public enum KeyboardLayer: String, Sendable, Equatable {
    case letters
    case symbols
}

public enum KeyAction: Equatable, Sendable {
    case character(String)
    case shift
    case backspace
    case switchToSymbols
    case switchToLetters
    case switchLanguage
    case space
    case `return`
    case candidate(index: Int)

    public var isLetterInput: Bool {
        if case .character(let s) = self, let ch = s.first, ch.isLetter {
            return true
        }
        return false
    }
}

public struct KeySpec: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let shiftedLabel: String?
    public let action: KeyAction
    /// Normalized rectangle inside the keyboard zone:
    /// `x in [0, 1]` left->right, `y in [0, 1]` bottom->top.
    public let rect: CGRect

    public var center: CGPoint {
        CGPoint(x: rect.midX, y: rect.midY)
    }

    public func displayLabel(shifted: Bool) -> String {
        if shifted, let shiftedLabel {
            return shiftedLabel
        }
        return label
    }
}

/// Detects installed macOS keyboard input sources (adapted from `ReTypeR/LayoutMapper`).
public enum SystemLayoutDetector {
    public static func languageCode(for layoutID: String) -> String {
        let lower = layoutID.lowercased()
        if lower.contains("russian") { return "ru" }
        if lower.contains("ukrainian") { return "uk" }
        if lower.contains("german") { return "de" }
        if lower.contains("french") { return "fr" }
        if lower.contains("spanish") { return "es" }
        if lower.contains("us") || lower.contains("english") || lower.contains("abc") { return "en" }
        if lower.contains("ru") { return "ru" }
        if lower.contains("en") { return "en" }
        return "en"
    }

    public static func detectPreferredLanguages() -> [KeyboardLanguage] {
        let filter: [CFString: Any] = [
            kTISPropertyInputSourceType: kTISTypeKeyboardLayout as Any
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource] else {
            return [.en, .ru]
        }

        var detected: [KeyboardLanguage] = []
        for source in list {
            guard let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { continue }
            let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String
            let code = languageCode(for: id)
            if code == "ru", !detected.contains(.ru) {
                detected.append(.ru)
            } else if code == "en", !detected.contains(.en) {
                detected.append(.en)
            }
        }
        return detected.isEmpty ? [.en, .ru] : detected
    }
}

/// Normalized iPhone-style QWERTY / ЙЦУКЕН / 123 keyboard geometry mapped cleanly
/// into the keyboard portion (`y in [0, splitY)`) of the MacBook trackpad.
public struct KeyboardLayout: Sendable, Equatable {
    public let language: KeyboardLanguage
    public let layer: KeyboardLayer
    public let keys: [KeySpec]
    public let candidateBarMinV: Double

    /// Maps raw trackpad `(x, y)` inside `y in [0, splitY]` into keyboard-local `(u, v)` in `[0, 1] x [0, 1]`.
    public static func toKeyboardSpace(trackpadX: Double, trackpadY: Double, splitY: Double) -> CGPoint {
        let clampedSplit = max(0.25, min(0.95, splitY))
        let u = min(max(trackpadX, 0.0), 1.0)
        let v = min(max(trackpadY / clampedSplit, 0.0), 1.0)
        return CGPoint(x: u, y: v)
    }

    public static func layout(language: KeyboardLanguage, layer: KeyboardLayer) -> KeyboardLayout {
        var specs: [KeySpec] = []

        // Top bar inside keyboard space: 3 QuickType candidate slots (v: 0.855 .. 0.985)
        let candMinV = 0.855
        let candH = 0.13
        let candW = 1.0 / 3.0
        for idx in 0..<3 {
            specs.append(
                KeySpec(
                    id: "cand_\(idx)",
                    label: "",
                    shiftedLabel: nil,
                    action: .candidate(index: idx),
                    rect: CGRect(x: Double(idx) * candW, y: candMinV, width: candW, height: candH)
                )
            )
        }

        // 4 keyboard rows spanning v: 0.015 .. 0.840
        let rowHeight = 0.192
        let rowGap = 0.015
        let row0Y = 0.015
        let row1Y = row0Y + rowHeight + rowGap
        let row2Y = row1Y + rowHeight + rowGap
        let row3Y = row2Y + rowHeight + rowGap

        switch layer {
        case .letters:
            switch language {
            case .en:
                specs.append(contentsOf: makeUniformRow(
                    ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
                    y: row3Y, height: rowHeight
                ))
                specs.append(contentsOf: makeUniformRow(
                    ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
                    y: row2Y, height: rowHeight, horizontalInset: 0.05
                ))
                // Row 1: Shift + 7 letters + Backspace
                specs.append(KeySpec(
                    id: "shift",
                    label: "⇧",
                    shiftedLabel: "⇪",
                    action: .shift,
                    rect: CGRect(x: 0.01, y: row1Y, width: 0.13, height: rowHeight)
                ))
                specs.append(contentsOf: makeUniformRow(
                    ["z", "x", "c", "v", "b", "n", "m"],
                    y: row1Y, height: rowHeight, startX: 0.15, endX: 0.85
                ))
                specs.append(KeySpec(
                    id: "backspace",
                    label: "⌫",
                    shiftedLabel: nil,
                    action: .backspace,
                    rect: CGRect(x: 0.86, y: row1Y, width: 0.13, height: rowHeight)
                ))

            case .ru:
                // 12 keys: й ц у к е н г ш щ з х ъ
                specs.append(contentsOf: makeUniformRow(
                    ["й", "ц", "у", "к", "е", "н", "г", "ш", "щ", "з", "х", "ъ"],
                    y: row3Y, height: rowHeight
                ))
                // 11 keys: ф ы в а п р о л д ж э
                specs.append(contentsOf: makeUniformRow(
                    ["ф", "ы", "в", "а", "п", "р", "о", "л", "д", "ж", "э"],
                    y: row2Y, height: rowHeight, horizontalInset: 0.02
                ))
                // Row 1: Shift + 9 keys (я ч с м и т ь б ю) + Backspace
                specs.append(KeySpec(
                    id: "shift",
                    label: "⇧",
                    shiftedLabel: "⇪",
                    action: .shift,
                    rect: CGRect(x: 0.01, y: row1Y, width: 0.105, height: rowHeight)
                ))
                specs.append(contentsOf: makeUniformRow(
                    ["я", "ч", "с", "м", "и", "т", "ь", "б", "ю"],
                    y: row1Y, height: rowHeight, startX: 0.122, endX: 0.878
                ))
                specs.append(KeySpec(
                    id: "backspace",
                    label: "⌫",
                    shiftedLabel: nil,
                    action: .backspace,
                    rect: CGRect(x: 0.885, y: row1Y, width: 0.105, height: rowHeight)
                ))
            }

            // Bottom bar (Row 0): 123 | 🌐 | Space | . | Return
            specs.append(contentsOf: makeBottomRow(
                leftAction: .switchToSymbols,
                leftLabel: "123",
                language: language,
                y: row0Y,
                height: rowHeight
            ))

        case .symbols:
            specs.append(contentsOf: makeUniformRow(
                ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
                y: row3Y, height: rowHeight, literalKeys: true
            ))
            specs.append(contentsOf: makeUniformRow(
                ["-", "/", ":", ";", "(", ")", "$", "&", "@", "\""],
                y: row2Y, height: rowHeight, literalKeys: true
            ))
            specs.append(KeySpec(
                id: "sym_abc_alt",
                label: language == .ru ? "АБВ" : "ABC",
                shiftedLabel: nil,
                action: .switchToLetters,
                rect: CGRect(x: 0.01, y: row1Y, width: 0.14, height: rowHeight)
            ))
            specs.append(contentsOf: makeUniformRow(
                [".", ",", "?", "!", "'", "_", "+", "="],
                y: row1Y, height: rowHeight, startX: 0.16, endX: 0.84, literalKeys: true
            ))
            specs.append(KeySpec(
                id: "backspace",
                label: "⌫",
                shiftedLabel: nil,
                action: .backspace,
                rect: CGRect(x: 0.85, y: row1Y, width: 0.14, height: rowHeight)
            ))

            specs.append(contentsOf: makeBottomRow(
                leftAction: .switchToLetters,
                leftLabel: language == .ru ? "АБВ" : "ABC",
                language: language,
                y: row0Y,
                height: rowHeight
            ))
        }

        return KeyboardLayout(
            language: language,
            layer: layer,
            keys: specs,
            candidateBarMinV: candMinV
        )
    }

    /// Returns all letter keys (used by BayesianTapDecoder for 2D Gaussian likelihoods).
    public var letterKeys: [KeySpec] {
        keys.filter { $0.action.isLetterInput }
    }

    public func characterKeyMap() -> [Character: KeySpec] {
        var map: [Character: KeySpec] = [:]
        for key in letterKeys {
            if let ch = key.label.lowercased().first {
                map[ch] = key
            }
        }
        return map
    }

    /// Finds the key directly containing `(u, v)`, or the nearest key if slightly in a gap.
    public func hitTest(u: Double, v: Double) -> KeySpec? {
        let pt = CGPoint(x: u, y: v)
        if let exact = keys.first(where: { $0.rect.contains(pt) }) {
            return exact
        }
        // Fallback: nearest key inside keyboard rows (below candidate bar)
        let keyArea = keys.filter {
            if case .candidate = $0.action { return false }
            return true
        }
        return keyArea.min { a, b in
            let da = hypot(a.center.x - u, a.center.y - v)
            let db = hypot(b.center.x - u, b.center.y - v)
            return da < db
        }
    }

    private static func makeUniformRow(
        _ labels: [String],
        y: Double,
        height: Double,
        horizontalInset: Double = 0.01,
        startX: Double? = nil,
        endX: Double? = nil,
        literalKeys: Bool = false
    ) -> [KeySpec] {
        let minX = startX ?? horizontalInset
        let maxX = endX ?? (1.0 - horizontalInset)
        let span = maxX - minX
        let count = Double(labels.count)
        let gap = 0.008
        let totalGap = gap * max(0.0, count - 1.0)
        let keyW = (span - totalGap) / count

        return labels.enumerated().map { idx, ch in
            let x = minX + Double(idx) * (keyW + gap)
            return KeySpec(
                id: "key_\(ch)",
                label: ch,
                shiftedLabel: literalKeys ? nil : ch.uppercased(),
                action: .character(ch),
                rect: CGRect(x: x, y: y, width: keyW, height: height)
            )
        }
    }

    private static func makeBottomRow(
        leftAction: KeyAction,
        leftLabel: String,
        language: KeyboardLanguage,
        y: Double,
        height: Double
    ) -> [KeySpec] {
        [
            KeySpec(
                id: "mode_switch",
                label: leftLabel,
                shiftedLabel: nil,
                action: leftAction,
                rect: CGRect(x: 0.01, y: y, width: 0.14, height: height)
            ),
            KeySpec(
                id: "lang_switch",
                label: "🌐 \(language.displayCode)",
                shiftedLabel: nil,
                action: .switchLanguage,
                rect: CGRect(x: 0.16, y: y, width: 0.13, height: height)
            ),
            KeySpec(
                id: "space",
                label: "space",
                shiftedLabel: nil,
                action: .space,
                rect: CGRect(x: 0.30, y: y, width: 0.39, height: height)
            ),
            KeySpec(
                id: "period",
                label: ".",
                shiftedLabel: ",",
                action: .character("."),
                rect: CGRect(x: 0.70, y: y, width: 0.10, height: height)
            ),
            KeySpec(
                id: "return",
                label: "↵",
                shiftedLabel: nil,
                action: .return,
                rect: CGRect(x: 0.81, y: y, width: 0.18, height: height)
            )
        ]
    }
}
