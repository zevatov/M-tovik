import Foundation
import CoreGraphics

public struct TimedTouchSample: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let timestamp: TimeInterval
    public let pressure: Double

    public init(x: Double, y: Double, timestamp: TimeInterval, pressure: Double = 0) {
        self.x = x
        self.y = y
        self.timestamp = timestamp
        self.pressure = pressure
    }

    public var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

public enum KeyboardGestureResult: Equatable, Sendable {
    case tap(x: Double, y: Double, pressure: Double)
    case swipeUpdated(points: [CGPoint])
    case swipeCompleted(samples: [TimedTouchSample])
    case spaceSwipeLanguageToggle
    case backspaceSwipeDeleteWord
}

public struct StrokeClassifierConfig: Sendable, Equatable {
    /// Minimum net Euclidean displacement from touchdown before a letter touch
    /// promotes to Swipe (mobile QuickPath/Gboard style: prevents tap jitter promotion).
    public var minDisplacementFromStart: Double
    /// Minimum bounding-box span on release to commit as Swipe (otherwise falls back to Tap).
    public var minCompletedSwipeSpan: Double
    /// Maximum tap duration in seconds.
    public var maxTapDuration: TimeInterval
    /// Minimum horizontal travel for Space / Backspace utility swipes.
    public var utilitySwipeMinDX: Double
    /// Extra margin around the starting key rect before leaving it allows swipe promotion.
    public var startKeyExitPadding: Double

    public init(
        minDisplacementFromStart: Double = 0.085,
        minCompletedSwipeSpan: Double = 0.095,
        maxTapDuration: TimeInterval = 0.42,
        utilitySwipeMinDX: Double = 0.075,
        startKeyExitPadding: Double = 0.015
    ) {
        self.minDisplacementFromStart = minDisplacementFromStart
        self.minCompletedSwipeSpan = minCompletedSwipeSpan
        self.maxTapDuration = maxTapDuration
        self.utilitySwipeMinDX = utilitySwipeMinDX
        self.startKeyExitPadding = startKeyExitPadding
    }
}

/// Mobile-grade adaptive Tap vs Swipe classifier:
/// - Keeps Tap active until the finger deliberately exits the starting key's
///   expanded bounds AND moves >= `minDisplacementFromStart`.
/// - Stabilizes Tap coordinates using the touchdown/hold centroid (rejecting
///   lift-off roll jitter to minimize misclicks).
/// - Records timestamped `(x, y, t)` samples for dwell & turning-point decoding.
public struct StrokeClassifier: Sendable {
    public enum AnchorKind: Sendable, Equatable {
        case letterOrGeneral
        case spaceKey
        case backspaceKey
    }

    public var config: StrokeClassifierConfig
    public private(set) var samples: [TimedTouchSample] = []
    public private(set) var travel: Double = 0
    public private(set) var maxDisplacementFromStart: Double = 0
    public private(set) var maxPressure: Double = 0
    public private(set) var isSwiping: Bool = false
    public private(set) var exitedStartKey: Bool = false
    public let startTime: TimeInterval
    public let anchorKind: AnchorKind
    public let startKeyTrackpadRect: CGRect?
    public let swipeEnabled: Bool

    private var minX: Double
    private var maxX: Double
    private var minY: Double
    private var maxY: Double

    public init(
        startX: Double,
        startY: Double,
        pressure: Double,
        timestamp: TimeInterval,
        anchorKind: AnchorKind = .letterOrGeneral,
        startKeyTrackpadRect: CGRect? = nil,
        swipeEnabled: Bool = true,
        config: StrokeClassifierConfig = StrokeClassifierConfig()
    ) {
        self.config = config
        self.startTime = timestamp
        self.anchorKind = anchorKind
        self.startKeyTrackpadRect = startKeyTrackpadRect
        self.swipeEnabled = swipeEnabled
        self.samples = [TimedTouchSample(x: startX, y: startY, timestamp: timestamp, pressure: pressure)]
        self.maxPressure = pressure
        self.minX = startX
        self.maxX = startX
        self.minY = startY
        self.maxY = startY
    }

    public mutating func append(x: Double, y: Double, pressure: Double, timestamp: TimeInterval) -> KeyboardGestureResult? {
        maxPressure = max(maxPressure, pressure)
        guard let first = samples.first, let prev = samples.last else {
            samples = [TimedTouchSample(x: x, y: y, timestamp: timestamp, pressure: pressure)]
            return nil
        }

        let step = hypot(x - prev.x, y - prev.y)
        if step > 0.0012 || (timestamp - prev.timestamp) >= 0.025 {
            samples.append(TimedTouchSample(x: x, y: y, timestamp: timestamp, pressure: pressure))
            travel += step
        }

        minX = min(minX, x)
        maxX = max(maxX, x)
        minY = min(minY, y)
        maxY = max(maxY, y)

        let disp = hypot(x - first.x, y - first.y)
        maxDisplacementFromStart = max(maxDisplacementFromStart, disp)

        if !exitedStartKey {
            if let rect = startKeyTrackpadRect {
                let expanded = rect.insetBy(dx: -config.startKeyExitPadding, dy: -config.startKeyExitPadding)
                if !expanded.contains(CGPoint(x: x, y: y)) {
                    exitedStartKey = true
                }
            } else if disp >= config.minDisplacementFromStart * 0.7 {
                exitedStartKey = true
            }
        }

        if !isSwiping && swipeEnabled {
            if anchorKind == .letterOrGeneral {
                if exitedStartKey && maxDisplacementFromStart >= config.minDisplacementFromStart {
                    isSwiping = true
                }
            } else if maxDisplacementFromStart >= config.utilitySwipeMinDX * 0.7 {
                isSwiping = true
            }
        }

        if isSwiping && anchorKind == .letterOrGeneral {
            return .swipeUpdated(points: samples.map(\.cgPoint))
        }
        return nil
    }

    public mutating func finish(at timestamp: TimeInterval) -> KeyboardGestureResult? {
        let duration = timestamp - startTime
        guard let first = samples.first, let last = samples.last else { return nil }
        let dx = last.x - first.x
        let dy = last.y - first.y
        let boundingSpan = hypot(maxX - minX, maxY - minY)

        if isSwiping {
            switch anchorKind {
            case .spaceKey:
                if abs(dx) >= config.utilitySwipeMinDX && abs(dx) > abs(dy) * 1.2 {
                    return .spaceSwipeLanguageToggle
                }
            case .backspaceKey:
                if dx <= -config.utilitySwipeMinDX && abs(dx) > abs(dy) * 1.2 {
                    return .backspaceSwipeDeleteWord
                }
            case .letterOrGeneral:
                if boundingSpan >= config.minCompletedSwipeSpan && samples.count >= 3 {
                    return .swipeCompleted(samples: samples)
                }
            }
        }

        // Pure Tap / Aim-and-Lift mode (`swipeEnabled == false`):
        // Allows sliding finger across the HUD to locate the key and lifting to press it.
        if !swipeEnabled {
            if duration <= 1.25 {
                let anchor = maxDisplacementFromStart >= 0.03 ? aimedTapPoint() : stabilizedTapPoint()
                return .tap(x: anchor.x, y: anchor.y, pressure: maxPressure)
            }
            return nil
        }

        // Fallback / standard Tap when swipe mode is enabled.
        if duration <= config.maxTapDuration && maxDisplacementFromStart < config.minDisplacementFromStart * 1.25 {
            let anchor = stabilizedTapPoint()
            return .tap(x: anchor.x, y: anchor.y, pressure: maxPressure)
        }

        return nil
    }

    /// Returns the settled finger position right before lift (ignoring sudden
    /// final-frame lift-off jump > 0.018) for Aim-and-Lift tapping.
    private func aimedTapPoint() -> CGPoint {
        guard samples.count >= 3 else {
            return samples.last?.cgPoint ?? .zero
        }
        let last = samples[samples.count - 1]
        let prev = samples[samples.count - 2]
        if hypot(last.x - prev.x, last.y - prev.y) > 0.018 {
            return prev.cgPoint
        }
        return last.cgPoint
    }

    /// Computes a stabilized tap centroid from the initial/hold samples, ignoring
    /// sudden final-frame lift-off drift (> 0.014) that causes edge misclicks.
    private func stabilizedTapPoint() -> CGPoint {
        guard samples.count >= 2 else {
            return samples.first?.cgPoint ?? .zero
        }
        let usable: ArraySlice<TimedTouchSample>
        if samples.count >= 3 {
            let last = samples[samples.count - 1]
            let prev = samples[samples.count - 2]
            if hypot(last.x - prev.x, last.y - prev.y) > 0.014 {
                usable = samples.dropLast()
            } else {
                usable = samples[...]
            }
        } else {
            usable = samples[...]
        }

        let count = Double(usable.count)
        let sx = usable.reduce(0.0) { $0 + $1.x } / count
        let sy = usable.reduce(0.0) { $0 + $1.y } / count
        return CGPoint(x: sx, y: sy)
    }
}
