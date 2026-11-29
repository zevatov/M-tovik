import Foundation

public enum HapticProfile: String, CaseIterable, Sendable, Codable, Identifiable {
    case deadSilent = "dead_silent"
    case whisper = "whisper"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .deadSilent: return "Dead Silent (0 dB)"
        case .whisper: return "Whisper (MTActuator)"
        }
    }
}

public enum HapticFeedbackEvent: Sendable, Equatable {
    case modeEntered
    case modeExited
    case boundaryCrossed
    case tapProbe
}

public protocol HapticEngineProtocol: AnyObject {
    func trigger(_ event: HapticFeedbackEvent)
    func testActuation(id: Int32, unknown1: UInt32, unknown2: Float, unknown3: Float) -> Bool
}

public final class DeadSilentHapticEngine: HapticEngineProtocol {
    public init() {}

    public func trigger(_ event: HapticFeedbackEvent) {
        // Intentionally silent (0 dB).
    }

    public func testActuation(id: Int32, unknown1: UInt32, unknown2: Float, unknown3: Float) -> Bool {
        false
    }
}
