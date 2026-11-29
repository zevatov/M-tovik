import Foundation
import CoreGraphics

/// Routing profile tested in Phase 0/1/2 for splitting mouse/scroll vs keyboard on the trackpad.
public enum SplitZoneProfile: String, CaseIterable, Sendable, Codable, Identifiable {
    case topStrip = "A_top_strip"
    case multitouchOnly = "B_multitouch_only"
    case hybrid = "C_hybrid"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topStrip:
            return "Профиль A: Верхняя полоса мыши"
        case .multitouchOnly:
            return "Профиль B: 2 пальца (скролл/ПКМ)"
        case .hybrid:
            return "Профиль C: Гибрид (полоса + 2 пальца)"
        }
    }

    public var usesTopStrip: Bool {
        self == .topStrip || self == .hybrid
    }

    public var usesTwoFingerScroll: Bool {
        self == .multitouchOnly || self == .hybrid
    }
}

public enum FingerRole: String, Sendable, Equatable {
    case keyboard
    case mouseStrip
    case scroll
    case ignored
}

public enum SplitZoneOutput: Equatable, Sendable {
    case movePointer(dx: Double, dy: Double)
    case leftClick
    case rightClick
    case scroll(dx: Double, dy: Double)
    case keyboardTap(x: Double, y: Double, pressure: Double)
    case keyboardSwipeUpdated(points: [CGPoint])
    case keyboardSwipeCompleted(samples: [TimedTouchSample])
    case keyboardSpaceSwipeLanguageToggle
    case keyboardBackspaceSwipeDeleteWord
}

public struct KeyboardAnchorInfo: Sendable, Equatable {
    public let kind: StrokeClassifier.AnchorKind
    public let trackpadRect: CGRect?

    public init(kind: StrokeClassifier.AnchorKind, trackpadRect: CGRect? = nil) {
        self.kind = kind
        self.trackpadRect = trackpadRect
    }
}

public struct SplitZoneConfig: Sendable, Equatable {
    public var profile: SplitZoneProfile
    /// Normalized Y threshold [0..1]; contacts with `y >= splitY` enter the top mouse strip.
    public var splitY: Double
    /// Pointer acceleration multipliers for converting normalized trackpad deltas to screen points.
    public var pointerGainX: Double
    public var pointerGainY: Double
    /// Scroll multipliers for converting normalized 2-finger deltas to pixel scroll deltas.
    public var scrollGainX: Double
    public var scrollGainY: Double
    /// Tap classification thresholds.
    public var maxTapDuration: TimeInterval
    public var maxTapTravel: Double
    /// Whether experimental swipe-typing is enabled (false = pure Tap / Aim-and-Lift default).
    public var adaptiveSwipeEnabled: Bool
    /// Swipe classification thresholds.
    public var strokeConfig: StrokeClassifierConfig

    public init(
        profile: SplitZoneProfile = .hybrid,
        splitY: Double = 0.65,
        pointerGainX: Double = 1150.0,
        pointerGainY: Double = 1350.0,
        scrollGainX: Double = 420.0,
        scrollGainY: Double = 420.0,
        maxTapDuration: TimeInterval = 0.42,
        maxTapTravel: Double = 0.075,
        adaptiveSwipeEnabled: Bool = false,
        strokeConfig: StrokeClassifierConfig = StrokeClassifierConfig()
    ) {
        self.profile = profile
        self.splitY = splitY
        self.pointerGainX = pointerGainX
        self.pointerGainY = pointerGainY
        self.scrollGainX = scrollGainX
        self.scrollGainY = scrollGainY
        self.maxTapDuration = maxTapDuration
        self.maxTapTravel = maxTapTravel
        self.adaptiveSwipeEnabled = adaptiveSwipeEnabled
        self.strokeConfig = strokeConfig
    }
}

/// Routes active touches inside `KEYBOARD` mode between the keyboard surface,
/// the top mouse strip, and 2-finger scroll/right-click, preserving Finger ID
/// hysteresis so sliding slightly across `splitY` never hijacks an in-flight stroke.
public final class SplitZoneRouter {
    public var config: SplitZoneConfig

    private struct TrackedFinger {
        let id: Int32
        var role: FingerRole
        let startTime: TimeInterval
        let startX: Double
        let startY: Double
        var prevX: Double
        var prevY: Double
        var travel: Double
        var maxPressure: Double
        var classifier: StrokeClassifier?
    }

    private var trackedFingers: [Int32: TrackedFinger] = [:]
    private var twoFingerSessionStartTime: TimeInterval?
    private var twoFingerMaxTravel: Double = 0
    private var twoFingerMovedSinceDown: Bool = false

    public init(config: SplitZoneConfig = SplitZoneConfig()) {
        self.config = config
    }

    public var currentFingerRoles: [Int32: FingerRole] {
        trackedFingers.mapValues { $0.role }
    }

    public func reset() {
        trackedFingers.removeAll()
        twoFingerSessionStartTime = nil
        twoFingerMaxTravel = 0
        twoFingerMovedSinceDown = false
    }

    public func process(
        frame: TouchFrame,
        ignoredTouchID: Int32? = nil,
        keyboardAnchorResolver: ((_ x: Double, _ y: Double) -> KeyboardAnchorInfo)? = nil
    ) -> [SplitZoneOutput] {
        var outputs: [SplitZoneOutput] = []
        let active = frame.activeTouches
        let activeIDs = Set(active.map { $0.id })

        // 1. Handle released fingers first (taps / completed swipes).
        let releasedIDs = trackedFingers.keys.filter { !activeIDs.contains($0) }
        var releasedScrollCount = 0

        for id in releasedIDs {
            guard let finger = trackedFingers.removeValue(forKey: id) else { continue }
            let duration = frame.timestamp - finger.startTime
            let isTap = duration <= config.maxTapDuration && finger.travel <= config.maxTapTravel

            switch finger.role {
            case .mouseStrip:
                if isTap {
                    outputs.append(.leftClick)
                }
            case .keyboard:
                if var classifier = finger.classifier,
                   let gesture = classifier.finish(at: frame.timestamp) {
                    outputs.append(Self.mapGestureToOutput(gesture))
                } else if isTap {
                    outputs.append(.keyboardTap(x: finger.prevX, y: finger.prevY, pressure: finger.maxPressure))
                }
            case .scroll:
                releasedScrollCount += 1
            case .ignored:
                break
            }
        }

        if releasedScrollCount > 0 && !trackedFingers.values.contains(where: { $0.role == .scroll }) {
            if let start = twoFingerSessionStartTime,
               (frame.timestamp - start) <= config.maxTapDuration,
               twoFingerMaxTravel <= config.maxTapTravel,
               !twoFingerMovedSinceDown {
                outputs.append(.rightClick)
            }
            twoFingerSessionStartTime = nil
            twoFingerMaxTravel = 0
            twoFingerMovedSinceDown = false
        }

        // 2. Register new touches and compute per-finger frame deltas.
        let nonIgnoredActive = active.filter { $0.id != ignoredTouchID }
        var frameDeltas: [Int32: (dx: Double, dy: Double)] = [:]

        for touch in active {
            if touch.id == ignoredTouchID {
                if trackedFingers[touch.id] == nil {
                    trackedFingers[touch.id] = TrackedFinger(
                        id: touch.id,
                        role: .ignored,
                        startTime: frame.timestamp,
                        startX: touch.x,
                        startY: touch.y,
                        prevX: touch.x,
                        prevY: touch.y,
                        travel: 0,
                        maxPressure: touch.pressure,
                        classifier: nil
                    )
                }
                continue
            }

            if var existing = trackedFingers[touch.id] {
                let dx = touch.x - existing.prevX
                let dy = touch.y - existing.prevY
                let step = hypot(dx, dy)
                existing.travel += step
                existing.maxPressure = max(existing.maxPressure, touch.pressure)
                existing.prevX = touch.x
                existing.prevY = touch.y

                if existing.role == .keyboard, var classifier = existing.classifier {
                    if let update = classifier.append(x: touch.x, y: touch.y, pressure: touch.pressure, timestamp: frame.timestamp) {
                        outputs.append(Self.mapGestureToOutput(update))
                    }
                    existing.classifier = classifier
                }

                trackedFingers[touch.id] = existing
                frameDeltas[touch.id] = (dx, dy)
            } else {
                let role: FingerRole
                let classifier: StrokeClassifier?
                if config.profile.usesTopStrip && touch.y >= config.splitY {
                    role = .mouseStrip
                    classifier = nil
                } else {
                    role = .keyboard
                    let anchor = keyboardAnchorResolver?(touch.x, touch.y) ?? KeyboardAnchorInfo(kind: .letterOrGeneral)
                    classifier = StrokeClassifier(
                        startX: touch.x,
                        startY: touch.y,
                        pressure: touch.pressure,
                        timestamp: frame.timestamp,
                        anchorKind: anchor.kind,
                        startKeyTrackpadRect: anchor.trackpadRect,
                        swipeEnabled: config.adaptiveSwipeEnabled,
                        config: config.strokeConfig
                    )
                }

                trackedFingers[touch.id] = TrackedFinger(
                    id: touch.id,
                    role: role,
                    startTime: frame.timestamp,
                    startX: touch.x,
                    startY: touch.y,
                    prevX: touch.x,
                    prevY: touch.y,
                    travel: 0,
                    maxPressure: touch.pressure,
                    classifier: classifier
                )
            }
        }

        // 3. Promote to 2-finger scroll when 2+ non-ignored fingers are touching simultaneously,
        // unless one of the fingers is already locked into an active keyboard swipe.
        if config.profile.usesTwoFingerScroll && nonIgnoredActive.count >= 2 {
            let eligible = nonIgnoredActive.allSatisfy { touch in
                guard let f = trackedFingers[touch.id] else { return false }
                if f.role == .keyboard, f.classifier?.isSwiping == true {
                    return false
                }
                return f.role == .scroll || (f.travel <= config.maxTapTravel * 1.5)
            }

            if eligible {
                if twoFingerSessionStartTime == nil {
                    twoFingerSessionStartTime = frame.timestamp
                    twoFingerMaxTravel = 0
                    twoFingerMovedSinceDown = false
                }

                for touch in nonIgnoredActive {
                    if var f = trackedFingers[touch.id], f.role != .scroll {
                        f.role = .scroll
                        f.classifier = nil
                        trackedFingers[touch.id] = f
                    }
                }
            }
        }

        // 4. Emit pointer movement or 2-finger scroll based on finalized roles.
        let scrollingFingers = nonIgnoredActive.filter { trackedFingers[$0.id]?.role == .scroll }
        if scrollingFingers.count >= 2 {
            var sumDX = 0.0
            var sumDY = 0.0
            var movedCount = 0
            for touch in scrollingFingers {
                if let f = trackedFingers[touch.id] {
                    twoFingerMaxTravel = max(twoFingerMaxTravel, f.travel)
                }
                if let delta = frameDeltas[touch.id] {
                    sumDX += delta.dx
                    sumDY += delta.dy
                    movedCount += 1
                }
            }
            if movedCount > 0 {
                let avgDX = sumDX / Double(movedCount)
                let avgDY = sumDY / Double(movedCount)
                if hypot(avgDX, avgDY) > 0.0002 {
                    twoFingerMovedSinceDown = true
                    outputs.append(.scroll(dx: avgDX * config.scrollGainX, dy: avgDY * config.scrollGainY))
                }
            }
        } else {
            for touch in nonIgnoredActive {
                guard let finger = trackedFingers[touch.id],
                      finger.role == .mouseStrip,
                      let delta = frameDeltas[touch.id] else { continue }
                if hypot(delta.dx, delta.dy) > 0 {
                    outputs.append(.movePointer(dx: delta.dx * config.pointerGainX, dy: -delta.dy * config.pointerGainY))
                }
            }
        }

        return outputs
    }

    private static func mapGestureToOutput(_ gesture: KeyboardGestureResult) -> SplitZoneOutput {
        switch gesture {
        case .tap(let x, let y, let pressure):
            return .keyboardTap(x: x, y: y, pressure: pressure)
        case .swipeUpdated(let points):
            return .keyboardSwipeUpdated(points: points)
        case .swipeCompleted(let samples):
            return .keyboardSwipeCompleted(samples: samples)
        case .spaceSwipeLanguageToggle:
            return .keyboardSpaceSwipeLanguageToggle
        case .backspaceSwipeDeleteWord:
            return .keyboardBackspaceSwipeDeleteWord
        }
    }
}
