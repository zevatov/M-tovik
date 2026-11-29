import Foundation

/// Touch lifecycle states reported by Apple `MultitouchSupport.framework`.
public enum TouchState: UInt32, Sendable, Equatable, CustomStringConvertible {
    case notTracking = 0
    case startInRange = 1
    case hoverInRange = 2
    case makeTouch = 3
    case touching = 4
    case breakTouch = 5
    case lingerInRange = 6
    case outOfRange = 7

    public init(rawState: UInt32) {
        self = TouchState(rawValue: rawState) ?? .notTracking
    }

    /// True while the finger is physically in contact with the trackpad surface.
    public var isTouchingSurface: Bool {
        self == .makeTouch || self == .touching
    }

    public var isTouchDown: Bool {
        self == .makeTouch
    }

    public var isTouchUp: Bool {
        self == .breakTouch
    }

    public var description: String {
        switch self {
        case .notTracking: return "notTracking"
        case .startInRange: return "startInRange"
        case .hoverInRange: return "hoverInRange"
        case .makeTouch: return "makeTouch"
        case .touching: return "touching"
        case .breakTouch: return "breakTouch"
        case .lingerInRange: return "lingerInRange"
        case .outOfRange: return "outOfRange"
        }
    }
}

/// Normalized single-finger contact sample from a multitouch trackpad frame.
/// Coordinates follow MultitouchSupport convention: (0,0) bottom-left, (1,1) top-right.
public struct TouchPoint: Sendable, Equatable, Identifiable {
    public let id: Int32
    public let fingerID: Int32
    public let x: Double
    public let y: Double
    public let velocityX: Double
    public let velocityY: Double
    public let state: TouchState
    public let size: Double
    public let angle: Double
    public let majorAxis: Double
    public let minorAxis: Double
    public let pressure: Double
    public let timestamp: TimeInterval

    public init(
        id: Int32,
        fingerID: Int32 = 0,
        x: Double,
        y: Double,
        velocityX: Double = 0,
        velocityY: Double = 0,
        state: TouchState,
        size: Double = 0,
        angle: Double = 0,
        majorAxis: Double = 0,
        minorAxis: Double = 0,
        pressure: Double = 0,
        timestamp: TimeInterval
    ) {
        self.id = id
        self.fingerID = fingerID
        self.x = x
        self.y = y
        self.velocityX = velocityX
        self.velocityY = velocityY
        self.state = state
        self.size = size
        self.angle = angle
        self.majorAxis = majorAxis
        self.minorAxis = minorAxis
        self.pressure = pressure
        self.timestamp = timestamp
    }
}

/// Complete multitouch hardware frame delivered at ~120 Hz.
public struct TouchFrame: Sendable, Equatable {
    public let deviceID: UInt64
    public let frameNumber: Int32
    public let timestamp: TimeInterval
    public let touches: [TouchPoint]

    public init(
        deviceID: UInt64,
        frameNumber: Int32,
        timestamp: TimeInterval,
        touches: [TouchPoint]
    ) {
        self.deviceID = deviceID
        self.frameNumber = frameNumber
        self.timestamp = timestamp
        self.touches = touches
    }

    /// Contacts physically touching the glass (excludes hover/release states).
    public var activeTouches: [TouchPoint] {
        touches.filter { $0.state.isTouchingSurface }
    }
}
