import XCTest
import CoreGraphics
@testable import MTovik

final class GuardedEventTapTests: XCTestCase {
    func testEmergencyEscapeDetectorTriggersOnFiveRapidPresses() {
        var detector = EmergencyEscapeDetector(requiredCount: 5, windowSeconds: 2.0)

        XCTAssertFalse(detector.recordEscape(at: 10.0))
        XCTAssertFalse(detector.recordEscape(at: 10.2))
        XCTAssertFalse(detector.recordEscape(at: 10.4))
        XCTAssertFalse(detector.recordEscape(at: 10.6))
        XCTAssertTrue(detector.recordEscape(at: 10.8))

        // Should reset after triggering
        XCTAssertFalse(detector.recordEscape(at: 11.0))
    }

    func testEmergencyEscapeDetectorExpiresOldPressesOutsideWindow() {
        var detector = EmergencyEscapeDetector(requiredCount: 5, windowSeconds: 2.0)

        XCTAssertFalse(detector.recordEscape(at: 1.0))
        XCTAssertFalse(detector.recordEscape(at: 1.2))
        XCTAssertFalse(detector.recordEscape(at: 1.4))
        XCTAssertFalse(detector.recordEscape(at: 1.6))
        // Jump beyond 2.0s from first press (3.5 - 1.0 = 2.5s)
        XCTAssertFalse(detector.recordEscape(at: 3.5))
    }

    func testShouldSuppressFiltersPointerAndScrollButAllowsKeys() {
        XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: .mouseMoved))
        XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: .leftMouseDown))
        XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: .rightMouseDown))
        XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: .leftMouseDragged))
        XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: .scrollWheel))
        if let pressureType = CGEventType(rawValue: UInt32(NSEvent.EventType.pressure.rawValue)) {
            XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: pressureType))
        }
        if let quickLookType = CGEventType(rawValue: UInt32(NSEvent.EventType.quickLook.rawValue)) {
            XCTAssertTrue(GuardedEventTap.shouldSuppress(eventType: quickLookType))
        }

        XCTAssertFalse(GuardedEventTap.shouldSuppress(eventType: .keyDown))
        XCTAssertFalse(GuardedEventTap.shouldSuppress(eventType: .keyUp))
    }
}
