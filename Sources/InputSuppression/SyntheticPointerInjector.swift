import Foundation
import CoreGraphics

/// Pure subpixel pointer accumulator + virtual-desktop clamp so 120 Hz mouse
/// strip movement never suffers from WindowServer location-readback lag or
/// integer quantization stair-stepping.
public struct PointerAccumulator: Sendable {
    public private(set) var position: CGPoint?
    private var lastUpdateTime: TimeInterval = -.infinity
    public var resyncIdleThreshold: TimeInterval = 0.15

    public init() {}

    public mutating func sync(to systemPoint: CGPoint?, at timestamp: TimeInterval) {
        position = systemPoint
        lastUpdateTime = timestamp
    }

    public mutating func needsResync(at timestamp: TimeInterval) -> Bool {
        position == nil || (timestamp - lastUpdateTime) > resyncIdleThreshold
    }

    public mutating func advance(
        dx: Double,
        dy: Double,
        at timestamp: TimeInterval,
        bounds: CGRect?
    ) -> (from: CGPoint, to: CGPoint)? {
        guard let current = position else { return nil }

        // Smooth speed-adaptive acceleration curve (gentle at slow precision, faster across strip).
        let dt = max(1.0 / 240.0, min(0.05, timestamp - lastUpdateTime))
        let speed = hypot(dx, dy) / dt // points/sec before acceleration
        let gain = 1.0 + min(1.35, speed / 900.0)

        var next = CGPoint(x: current.x + dx * gain, y: current.y + dy * gain)
        if let bounds, !bounds.isNull {
            next.x = min(max(next.x, bounds.minX), bounds.maxX - 1)
            next.y = min(max(next.y, bounds.minY), bounds.maxY - 1)
        }

        position = next
        lastUpdateTime = timestamp
        return (current, next)
    }
}

/// Protocol seam around pointer/mouse synthesis for headless pipeline tests.
public protocol PointerInjecting: AnyObject {
    var isLeftButtonDown: Bool { get }
    var onCursorPositionChanged: ((CGPoint) -> Void)? { get set }
    func currentCursorLocation() -> CGPoint?
    func syncCursorFromSystem()
    func warpCursor(to point: CGPoint)
    func movePointer(dx: Double, dy: Double)
    func setLeftButtonDown(_ down: Bool)
    func releaseLeftButtonIfNeeded()
    func leftClick()
    func rightClick()
    func scroll(dx: Double, dy: Double)
}

/// Dispatches tagged synthetic pointer, click, drag, and scroll events that pass
/// cleanly through `GuardedEventTap` via `MTovikEventTag.magic`.
public final class SyntheticPointerInjector: PointerInjecting {
    private let eventSource: CGEventSource?
    private let lock = NSLock()
    private var accumulator = PointerAccumulator()
    private var _isLeftButtonDown = false
    private var lastClickTimestamp: TimeInterval = -.infinity
    private var lastClickLocation: CGPoint = .zero
    private var consecutiveClickCount: Int64 = 1

    public var onCursorPositionChanged: ((CGPoint) -> Void)?

    public init() {
        let source = CGEventSource(stateID: .hidSystemState)
        source?.localEventsSuppressionInterval = 0.0
        self.eventSource = source
    }

    public var isLeftButtonDown: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _isLeftButtonDown
    }

    public func currentCursorLocation() -> CGPoint? {
        CGEvent(source: nil)?.location
    }

    public func syncCursorFromSystem() {
        let now = ProcessInfo.processInfo.systemUptime
        let systemLoc = currentCursorLocation()
        lock.lock()
        accumulator.sync(to: systemLoc, at: now)
        lock.unlock()
        if let systemLoc {
            onCursorPositionChanged?(systemLoc)
        }
    }

    public func warpCursor(to point: CGPoint) {
        onCursorPositionChanged?(point)
        CGWarpMouseCursorPosition(point)
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        accumulator.sync(to: point, at: now)
        lock.unlock()
    }

    public func movePointer(dx: Double, dy: Double) {
        let now = ProcessInfo.processInfo.systemUptime
        let bounds = virtualDesktopBounds()

        lock.lock()
        if accumulator.needsResync(at: now) {
            accumulator.sync(to: currentCursorLocation(), at: now - 0.008)
        }
        guard let step = accumulator.advance(dx: dx, dy: dy, at: now, bounds: bounds) else {
            lock.unlock()
            return
        }
        let dragging = _isLeftButtonDown
        lock.unlock()

        // Update locked cursor target BEFORE warping so GuardedEventTap never fights our own move.
        onCursorPositionChanged?(step.to)
        CGWarpMouseCursorPosition(step.to)

        let eventType: CGEventType = dragging ? .leftMouseDragged : .mouseMoved
        guard let event = CGEvent(
            mouseEventSource: eventSource,
            mouseType: eventType,
            mouseCursorPosition: step.to,
            mouseButton: .left
        ) else { return }

        let deltaX = Int64(step.to.x.rounded() - step.from.x.rounded())
        let deltaY = Int64(step.to.y.rounded() - step.from.y.rounded())
        event.setIntegerValueField(.mouseEventDeltaX, value: deltaX)
        event.setIntegerValueField(.mouseEventDeltaY, value: deltaY)
        tagAndPost(event)
    }

    public func setLeftButtonDown(_ down: Bool) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if down == _isLeftButtonDown {
            lock.unlock()
            return
        }
        if accumulator.position == nil {
            accumulator.sync(to: currentCursorLocation(), at: now)
        }
        guard let location = accumulator.position ?? currentCursorLocation() else {
            lock.unlock()
            return
        }
        _isLeftButtonDown = down
        let clickState: Int64
        if down {
            if (now - lastClickTimestamp) <= 0.45 && hypot(location.x - lastClickLocation.x, location.y - lastClickLocation.y) <= 10.0 {
                consecutiveClickCount = min(3, consecutiveClickCount + 1)
            } else {
                consecutiveClickCount = 1
            }
            lastClickTimestamp = now
            lastClickLocation = location
            clickState = consecutiveClickCount
        } else {
            clickState = consecutiveClickCount
        }
        lock.unlock()

        let type: CGEventType = down ? .leftMouseDown : .leftMouseUp
        if let event = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: location, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventClickState, value: clickState)
            tagAndPost(event)
        }
    }

    public func releaseLeftButtonIfNeeded() {
        if isLeftButtonDown {
            setLeftButtonDown(false)
        }
    }

    public func leftClick() {
        setLeftButtonDown(true)
        usleep(6_000)
        setLeftButtonDown(false)
    }

    public func rightClick() {
        click(button: .right, downType: .rightMouseDown, upType: .rightMouseUp)
    }

    public func scroll(dx: Double, dy: Double) {
        guard let event = CGEvent(
            scrollWheelEvent2Source: eventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: Int32(dy.rounded()),
            wheel2: Int32(dx.rounded()),
            wheel3: 0
        ) else { return }
        tagAndPost(event)
    }

    private func click(button: CGMouseButton, downType: CGEventType, upType: CGEventType) {
        lock.lock()
        let location = accumulator.position ?? currentCursorLocation()
        lock.unlock()
        guard let location else { return }

        if let down = CGEvent(mouseEventSource: eventSource, mouseType: downType, mouseCursorPosition: location, mouseButton: button) {
            down.setIntegerValueField(.mouseEventClickState, value: 1)
            tagAndPost(down)
        }
        usleep(6_000)
        if let up = CGEvent(mouseEventSource: eventSource, mouseType: upType, mouseCursorPosition: location, mouseButton: button) {
            up.setIntegerValueField(.mouseEventClickState, value: 1)
            tagAndPost(up)
        }
    }

    private func tagAndPost(_ event: CGEvent) {
        event.setIntegerValueField(.eventSourceUserData, value: MTovikEventTag.magic)
        event.post(tap: .cgSessionEventTap)
    }

    private func virtualDesktopBounds() -> CGRect? {
        var displayCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &displayCount)
        guard displayCount > 0 else { return nil }

        var displays = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        CGGetActiveDisplayList(displayCount, &displays, &displayCount)

        var unionRect = CGRect.null
        for id in displays.prefix(Int(displayCount)) {
            unionRect = unionRect.union(CGDisplayBounds(id))
        }
        return unionRect.isNull ? nil : unionRect
    }
}
