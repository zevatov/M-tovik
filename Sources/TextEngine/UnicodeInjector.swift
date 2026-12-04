import Foundation
import CoreGraphics
import Carbon

/// Protocol seam so `BayesianTapDecoder` / typing coordinator can be tested headlessly.
public protocol TextInjecting: AnyObject {
    func insertText(_ text: String)
    func pressBackspace(count: Int)
    func pressSpace()
    func pressReturn()
    func replaceTrailingCharacters(count: Int, with replacement: String)
}

/// Pure chunking helper for `CGEventKeyboardSetUnicodeString` (macOS limits a single
/// CGEvent's UTF-16 buffer cleanly when <= 16 UTF-16 code units per event).
public enum UnicodeChunker {
    public static func utf16Chunks(of text: String, maxUnitsPerChunk: Int = 16) -> [[UniChar]] {
        guard !text.isEmpty, maxUnitsPerChunk > 0 else { return [] }
        let units = Array(text.utf16)
        var chunks: [[UniChar]] = []
        var idx = 0

        while idx < units.count {
            var end = min(idx + maxUnitsPerChunk, units.count)
            // Avoid splitting a UTF-16 surrogate pair across two events.
            if end < units.count {
                let lastUnit = units[end - 1]
                if UTF16.isLeadSurrogate(lastUnit) && end - idx > 1 {
                    end -= 1
                }
            }
            chunks.append(Array(units[idx..<end]))
            idx = end
        }
        return chunks
    }
}

/// Direct Unicode and virtual key injector using `CGEventKeyboardSetUnicodeString`
/// and `MTovikEventTag.magic`. Never touches the clipboard and works across any
/// active macOS keyboard layout (typing Cyrillic even while macOS is on EN and vice versa).
public final class UnicodeInjector: TextInjecting {
    private let eventSource: CGEventSource?

    public init() {
        // Use .privateState so physically held modifier keys never leak into injected text.
        self.eventSource = CGEventSource(stateID: .privateState)
    }

    public func insertText(_ text: String) {
        let chunks = UnicodeChunker.utf16Chunks(of: text, maxUnitsPerChunk: 16)
        for chunk in chunks {
            postUnicodeChunk(chunk)
        }
    }

    public func pressBackspace(count: Int = 1) {
        guard count > 0 else { return }
        for _ in 0..<count {
            postVirtualKey(CGKeyCode(kVK_Delete))
        }
    }

    public func pressSpace() {
        postVirtualKey(CGKeyCode(kVK_Space))
    }

    public func pressReturn() {
        postVirtualKey(CGKeyCode(kVK_Return))
    }

    public func replaceTrailingCharacters(count: Int, with replacement: String) {
        if count > 0 {
            pressBackspace(count: count)
        }
        if !replacement.isEmpty {
            insertText(replacement)
        }
    }

    private func postUnicodeChunk(_ utf16: [UniChar]) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: 0, keyDown: false) else {
            return
        }

        utf16.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            down.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: base)
            up.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: base)
        }

        down.setIntegerValueField(.eventSourceUserData, value: MTovikEventTag.magic)
        up.setIntegerValueField(.eventSourceUserData, value: MTovikEventTag.magic)
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }

    private func postVirtualKey(_ keyCode: CGKeyCode) {
        guard let down = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: eventSource, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.setIntegerValueField(.eventSourceUserData, value: MTovikEventTag.magic)
        up.setIntegerValueField(.eventSourceUserData, value: MTovikEventTag.magic)
        down.post(tap: .cgSessionEventTap)
        up.post(tap: .cgSessionEventTap)
    }
}
