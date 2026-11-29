import Foundation
import CoreGraphics

/// Trackpad corner used for the zero-keyboard clockwise/counter-clockwise toggle gesture.
public enum ActivationCorner: String, CaseIterable, Sendable, Codable, Identifiable {
    case bottomRight
    case topRight
    case bottomLeft
    case topLeft

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bottomRight: return "Нижний правый"
        case .topRight: return "Верхний правый"
        case .bottomLeft: return "Нижний левый"
        case .topLeft: return "Верхний левый"
        }
    }

    public var shortName: String {
        switch self {
        case .bottomRight: return "Прав. низ"
        case .topRight: return "Прав. верх"
        case .bottomLeft: return "Лев. низ"
        case .topLeft: return "Лев. верх"
        }
    }

    public var isRightEdge: Bool {
        self == .bottomRight || self == .topRight
    }

    public var isTopEdge: Bool {
        self == .topRight || self == .topLeft
    }
}

/// How the user prefers to toggle KEYBOARD <-> IDLE without touching the physical keyboard.
public enum LaunchTriggerMode: String, CaseIterable, Sendable, Codable, Identifiable {
    case cornerArc = "corner_arc"
    case fourFingerTap = "four_finger_tap"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .cornerArc: return "Дуга в углу трекпада"
        case .fourFingerTap: return "Касание 4 пальцами"
        }
    }
}

public enum CornerFSMState: Equatable, Sendable {
    case idle
    case cornerArmed(touchID: Int32, progress: Double)
    case keyboard
    case exitArmed(touchID: Int32, progress: Double)

    public var isKeyboardActive: Bool {
        switch self {
        case .keyboard, .exitArmed:
            return true
        case .idle, .cornerArmed:
            return false
        }
    }
}

public enum CornerFSMAction: Equatable, Sendable {
    case none
    case enteredKeyboard(restoreCursorTo: CGPoint?)
    case exitedKeyboard
}

public struct CornerActivationConfig: Sendable, Equatable {
    public var triggerMode: LaunchTriggerMode
    public var corner: ActivationCorner
    /// Normalized width of the starting corner pocket [0..1].
    public var pocketWidth: Double
    /// Normalized height of the starting corner pocket [0..1].
    public var pocketHeight: Double
    /// Normalized outer boundary of the corner gesture zone [0..1].
    public var zoneWidth: Double
    public var zoneHeight: Double
    /// Pivot offset from the corner vertex used to measure angular sweep.
    public var pivotOffsetX: Double
    public var pivotOffsetY: Double
    /// Required angular sweep in radians (default ~52 deg).
    public var requiredSweepRadians: Double
    /// Minimum cumulative path length in normalized units.
    public var minPathLength: Double
    /// Minimum span along both X and Y axes to reject straight-edge drags.
    public var minAxisSpan: Double
    /// Maximum allowed opposite-direction angular excursion (anti-jitter guard).
    public var maxReverseSweepRadians: Double
    /// Gesture time window [minDuration, maxDuration] in seconds.
    public var minDuration: TimeInterval
    public var maxDuration: TimeInterval
    /// Cooldown after a mode switch to prevent bounce.
    public var cooldownSeconds: TimeInterval

    public init(
        triggerMode: LaunchTriggerMode = .cornerArc,
        corner: ActivationCorner = .bottomRight,
        pocketWidth: Double = 0.22,
        pocketHeight: Double = 0.28,
        zoneWidth: Double = 0.34,
        zoneHeight: Double = 0.40,
        pivotOffsetX: Double = 0.22,
        pivotOffsetY: Double = 0.28,
        requiredSweepRadians: Double = 0.80, // ~46°
        minPathLength: Double = 0.075,
        minAxisSpan: Double = 0.03,
        maxReverseSweepRadians: Double = 0.35,
        minDuration: TimeInterval = 0.04,
        maxDuration: TimeInterval = 0.65,
        cooldownSeconds: TimeInterval = 0.25
    ) {
        self.triggerMode = triggerMode
        self.corner = corner
        self.pocketWidth = pocketWidth
        self.pocketHeight = pocketHeight
        self.zoneWidth = zoneWidth
        self.zoneHeight = zoneHeight
        self.pivotOffsetX = pivotOffsetX
        self.pivotOffsetY = pivotOffsetY
        self.requiredSweepRadians = requiredSweepRadians
        self.minPathLength = minPathLength
        self.minAxisSpan = minAxisSpan
        self.maxReverseSweepRadians = maxReverseSweepRadians
        self.minDuration = minDuration
        self.maxDuration = maxDuration
        self.cooldownSeconds = cooldownSeconds
    }
}

/// Pure, deterministic finite-state machine for zero-keyboard corner or 4-finger activation.
/// - Entry (`IDLE` -> `CORNER_ARMED` -> `KEYBOARD`): clockwise arc starting inside the corner pocket (or 4-finger tap).
/// - Exit (`KEYBOARD` -> `EXIT_ARMED` -> `IDLE`): counter-clockwise arc starting inside the same corner pocket (or 4-finger tap).
/// - Saves cursor position at arming time so `CGWarpMouseCursorPosition` can roll back micro-drift on entry.
public final class CornerActivationFSM {
    public var config: CornerActivationConfig
    public private(set) var state: CornerFSMState = .idle
    public private(set) var consumedTouchID: Int32?

    private let cursorPositionProvider: () -> CGPoint?

    private struct ActiveGesture {
        let touchID: Int32
        let isEntering: Bool
        let startTime: TimeInterval
        let startX: Double
        let startY: Double
        var prevX: Double
        var prevY: Double
        var minX: Double
        var maxX: Double
        var minY: Double
        var maxY: Double
        var pathLength: Double
        var netAngleDelta: Double
        var peakOppositeAngle: Double
        var prevAngleFromPivot: Double
        let savedCursorPoint: CGPoint?
    }

    private struct FourFingerSession {
        let startTime: TimeInterval
        var maxTouchesSeen: Int
        var savedCursorPoint: CGPoint?
    }

    private var activeGesture: ActiveGesture?
    private var fourFingerSession: FourFingerSession?
    private var lastTransitionTimestamp: TimeInterval = -.infinity

    public init(
        config: CornerActivationConfig = CornerActivationConfig(),
        cursorPositionProvider: @escaping () -> CGPoint? = { CGEvent(source: nil)?.location }
    ) {
        self.config = config
        self.cursorPositionProvider = cursorPositionProvider
    }

    public func forceResetToIdle() {
        activeGesture = nil
        fourFingerSession = nil
        consumedTouchID = nil
        state = .idle
    }

    public func forceEnterKeyboard() {
        activeGesture = nil
        fourFingerSession = nil
        consumedTouchID = nil
        state = .keyboard
    }

    @discardableResult
    public func process(frame: TouchFrame) -> CornerFSMAction {
        let activeTouches = frame.activeTouches

        // Release consumedTouchID once that finger leaves the glass.
        if let consumed = consumedTouchID {
            let stillActive = activeTouches.contains { $0.id == consumed }
            if !stillActive {
                consumedTouchID = nil
            }
        }

        if frame.timestamp - lastTransitionTimestamp < config.cooldownSeconds {
            return .none
        }

        if config.triggerMode == .fourFingerTap {
            abortArmedGestureIfNeeded()
            return processFourFingerTap(activeTouches: activeTouches, timestamp: frame.timestamp)
        }

        fourFingerSession = nil

        // Multi-finger contact immediately aborts any armed corner gesture.
        if activeTouches.count > 1 {
            abortArmedGestureIfNeeded()
            return .none
        }

        guard let touch = activeTouches.first else {
            abortArmedGestureIfNeeded()
            return .none
        }

        if touch.id == consumedTouchID {
            return .none
        }

        if var gesture = activeGesture {
            guard gesture.touchID == touch.id else {
                abortArmedGestureIfNeeded()
                return .none
            }

            let elapsed = frame.timestamp - gesture.startTime
            if elapsed > config.maxDuration || !isInCornerZone(x: touch.x, y: touch.y) {
                abortArmedGestureIfNeeded()
                return .none
            }

            let dx = touch.x - gesture.prevX
            let dy = touch.y - gesture.prevY
            gesture.pathLength += hypot(dx, dy)
            gesture.prevX = touch.x
            gesture.prevY = touch.y
            gesture.minX = min(gesture.minX, touch.x)
            gesture.maxX = max(gesture.maxX, touch.x)
            gesture.minY = min(gesture.minY, touch.y)
            gesture.maxY = max(gesture.maxY, touch.y)

            let currentAngle = angleFromPivot(x: touch.x, y: touch.y)
            let dTheta = normalizeAngleDelta(currentAngle - gesture.prevAngleFromPivot)
            gesture.prevAngleFromPivot = currentAngle
            gesture.netAngleDelta += dTheta

            // Entry requires clockwise (negative dTheta in standard Cartesian coords).
            // Exit requires counter-clockwise (positive dTheta).
            let targetSign: Double = gesture.isEntering ? -1.0 : 1.0
            let progressAlongTarget = gesture.netAngleDelta * targetSign
            if progressAlongTarget < 0 {
                gesture.peakOppositeAngle = max(gesture.peakOppositeAngle, -progressAlongTarget)
            }

            if gesture.peakOppositeAngle > config.maxReverseSweepRadians {
                abortArmedGestureIfNeeded()
                return .none
            }

            let progress = max(0.0, min(1.0, progressAlongTarget / config.requiredSweepRadians))
            activeGesture = gesture
            state = gesture.isEntering
                ? .cornerArmed(touchID: touch.id, progress: progress)
                : .exitArmed(touchID: touch.id, progress: progress)

            let spanX = gesture.maxX - gesture.minX
            let spanY = gesture.maxY - gesture.minY

            if elapsed >= config.minDuration,
               progressAlongTarget >= config.requiredSweepRadians,
               gesture.pathLength >= config.minPathLength,
               spanX >= config.minAxisSpan,
               spanY >= config.minAxisSpan {
                let savedPoint = gesture.savedCursorPoint
                let entering = gesture.isEntering
                activeGesture = nil
                consumedTouchID = touch.id
                lastTransitionTimestamp = frame.timestamp

                if entering {
                    state = .keyboard
                    return .enteredKeyboard(restoreCursorTo: savedPoint)
                } else {
                    state = .idle
                    return .exitedKeyboard
                }
            }

            return .none
        }

        // Not currently armed: only arm when a fresh touch starts strictly inside the corner pocket.
        guard touch.state.isTouchDown, isInCornerPocket(x: touch.x, y: touch.y) else {
            return .none
        }

        let isEntering = !state.isKeyboardActive
        let initialAngle = angleFromPivot(x: touch.x, y: touch.y)
        let savedCursor = isEntering ? cursorPositionProvider() : nil

        let gesture = ActiveGesture(
            touchID: touch.id,
            isEntering: isEntering,
            startTime: frame.timestamp,
            startX: touch.x,
            startY: touch.y,
            prevX: touch.x,
            prevY: touch.y,
            minX: touch.x,
            maxX: touch.x,
            minY: touch.y,
            maxY: touch.y,
            pathLength: 0,
            netAngleDelta: 0,
            peakOppositeAngle: 0,
            prevAngleFromPivot: initialAngle,
            savedCursorPoint: savedCursor
        )
        activeGesture = gesture
        state = isEntering
            ? .cornerArmed(touchID: touch.id, progress: 0)
            : .exitArmed(touchID: touch.id, progress: 0)

        return .none
    }

    private func processFourFingerTap(activeTouches: [TouchPoint], timestamp: TimeInterval) -> CornerFSMAction {
        if activeTouches.isEmpty {
            guard let session = fourFingerSession else { return .none }
            fourFingerSession = nil
            let elapsed = timestamp - session.startTime
            guard session.maxTouchesSeen == 4, elapsed >= 0.015, elapsed <= 0.45 else {
                return .none
            }
            lastTransitionTimestamp = timestamp
            if state.isKeyboardActive {
                state = .idle
                return .exitedKeyboard
            } else {
                state = .keyboard
                return .enteredKeyboard(restoreCursorTo: session.savedCursorPoint)
            }
        }

        if var session = fourFingerSession {
            session.maxTouchesSeen = max(session.maxTouchesSeen, activeTouches.count)
            fourFingerSession = session
        } else if activeTouches.count >= 3 {
            let isEntering = !state.isKeyboardActive
            fourFingerSession = FourFingerSession(
                startTime: timestamp,
                maxTouchesSeen: activeTouches.count,
                savedCursorPoint: isEntering ? cursorPositionProvider() : nil
            )
        }
        return .none
    }

    private func abortArmedGestureIfNeeded() {
        guard let gesture = activeGesture else { return }
        activeGesture = nil
        state = gesture.isEntering ? .idle : .keyboard
    }

    public func isInCornerPocket(x: Double, y: Double) -> Bool {
        let inX = config.corner.isRightEdge
            ? (x >= 1.0 - config.pocketWidth)
            : (x <= config.pocketWidth)
        let inY = config.corner.isTopEdge
            ? (y >= 1.0 - config.pocketHeight)
            : (y <= config.pocketHeight)
        return inX && inY
    }

    private func isInCornerZone(x: Double, y: Double) -> Bool {
        let inX = config.corner.isRightEdge
            ? (x >= 1.0 - config.zoneWidth)
            : (x <= config.zoneWidth)
        let inY = config.corner.isTopEdge
            ? (y >= 1.0 - config.zoneHeight)
            : (y <= config.zoneHeight)
        return inX && inY
    }

    private func angleFromPivot(x: Double, y: Double) -> Double {
        let pivotX = config.corner.isRightEdge ? (1.0 - config.pivotOffsetX) : config.pivotOffsetX
        let pivotY = config.corner.isTopEdge ? (1.0 - config.pivotOffsetY) : config.pivotOffsetY
        return atan2(y - pivotY, x - pivotX)
    }

    private func normalizeAngleDelta(_ delta: Double) -> Double {
        var d = delta
        while d > .pi { d -= 2.0 * .pi }
        while d < -.pi { d += 2.0 * .pi }
        return d
    }
}
