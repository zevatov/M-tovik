import XCTest
@testable import MTovik

final class SplitZoneRouterTests: XCTestCase {
    func testFingerIDHysteresisKeepsKeyboardStrokeAndMouseStripSeparated() {
        let router = SplitZoneRouter(config: SplitZoneConfig(profile: .hybrid, splitY: 0.78))

        // 1. Finger starts in keyboard zone (y = 0.65 < 0.78)
        let f1Down = TouchFrame(
            deviceID: 1,
            frameNumber: 1,
            timestamp: 1.0,
            touches: [TouchPoint(id: 10, x: 0.5, y: 0.65, state: .makeTouch, timestamp: 1.0)]
        )
        XCTAssertTrue(router.process(frame: f1Down).isEmpty)
        XCTAssertEqual(router.currentFingerRoles[10], .keyboard)

        // 2. Finger drifts into top strip (y = 0.85) — must NOT move pointer!
        let f1Drift = TouchFrame(
            deviceID: 1,
            frameNumber: 2,
            timestamp: 1.05,
            touches: [TouchPoint(id: 10, x: 0.51, y: 0.85, state: .touching, timestamp: 1.05)]
        )
        let driftOutputs = router.process(frame: f1Drift)
        XCTAssertFalse(driftOutputs.contains(where: {
            if case .movePointer = $0 { return true }
            return false
        }))
        XCTAssertEqual(router.currentFingerRoles[10], .keyboard)

        // 3. Finger lifts
        let f1Up = TouchFrame(
            deviceID: 1,
            frameNumber: 3,
            timestamp: 1.15,
            touches: [TouchPoint(id: 10, x: 0.51, y: 0.85, state: .breakTouch, timestamp: 1.15)]
        )
        _ = router.process(frame: f1Up)

        // 4. New finger starts in top strip (y = 0.88 >= 0.78) -> mouseStrip
        let mDown = TouchFrame(
            deviceID: 1,
            frameNumber: 4,
            timestamp: 2.0,
            touches: [TouchPoint(id: 11, x: 0.5, y: 0.88, state: .makeTouch, timestamp: 2.0)]
        )
        _ = router.process(frame: mDown)
        XCTAssertEqual(router.currentFingerRoles[11], .mouseStrip)

        // 5. Drags down below splitY (y = 0.70) -> still emits movePointer!
        let mMove = TouchFrame(
            deviceID: 1,
            frameNumber: 5,
            timestamp: 2.02,
            touches: [TouchPoint(id: 11, x: 0.52, y: 0.70, state: .touching, timestamp: 2.02)]
        )
        let outputs = router.process(frame: mMove)
        XCTAssertEqual(outputs.count, 1)
        if case let .movePointer(dx, dy) = outputs[0] {
            XCTAssertGreaterThan(dx, 0)
            XCTAssertGreaterThan(dy, 0) // moving down on trackpad (-y) moves cursor down (+y on screen)
        } else {
            XCTFail("Expected movePointer")
        }
    }

    func testTopStripTapEmitsLeftClickAndKeyboardTapEmitsProbe() {
        let router = SplitZoneRouter(config: SplitZoneConfig(profile: .hybrid, splitY: 0.78))

        // Top strip quick tap
        _ = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 1, timestamp: 1.0,
            touches: [TouchPoint(id: 1, x: 0.4, y: 0.86, state: .makeTouch, timestamp: 1.0)]
        ))
        let stripRelease = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 2, timestamp: 1.08,
            touches: [TouchPoint(id: 1, x: 0.402, y: 0.862, state: .breakTouch, timestamp: 1.08)]
        ))
        XCTAssertEqual(stripRelease, [.leftClick])

        // Keyboard zone quick tap
        _ = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 3, timestamp: 2.0,
            touches: [TouchPoint(id: 2, x: 0.3, y: 0.4, state: .makeTouch, timestamp: 2.0)]
        ))
        let kbRelease = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 4, timestamp: 2.09,
            touches: [TouchPoint(id: 2, x: 0.301, y: 0.401, state: .breakTouch, timestamp: 2.09)]
        ))
        XCTAssertEqual(kbRelease, [.keyboardTap(x: 0.3, y: 0.4, pressure: 0)])
    }

    func testTwoFingerScrollAndRightClick() {
        let router = SplitZoneRouter(config: SplitZoneConfig(profile: .hybrid, splitY: 0.78))

        // 2 fingers down -> move -> scroll
        _ = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 1, timestamp: 1.0,
            touches: [
                TouchPoint(id: 1, x: 0.4, y: 0.5, state: .makeTouch, timestamp: 1.0),
                TouchPoint(id: 2, x: 0.5, y: 0.5, state: .makeTouch, timestamp: 1.0)
            ]
        ))
        let scrollOut = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 2, timestamp: 1.03,
            touches: [
                TouchPoint(id: 1, x: 0.4, y: 0.56, state: .touching, timestamp: 1.03),
                TouchPoint(id: 2, x: 0.5, y: 0.56, state: .touching, timestamp: 1.03)
            ]
        ))
        XCTAssertEqual(scrollOut.count, 1)
        if case let .scroll(_, dy) = scrollOut[0] {
            XCTAssertGreaterThan(dy, 0)
        } else {
            XCTFail("Expected scroll output")
        }

        // Lift both without emitting rightClick because they scrolled
        let liftAfterScroll = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 3, timestamp: 1.10,
            touches: [
                TouchPoint(id: 1, x: 0.4, y: 0.56, state: .breakTouch, timestamp: 1.10),
                TouchPoint(id: 2, x: 0.5, y: 0.56, state: .breakTouch, timestamp: 1.10)
            ]
        ))
        XCTAssertTrue(liftAfterScroll.isEmpty)

        // Quick 2-finger tap -> rightClick
        _ = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 4, timestamp: 2.0,
            touches: [
                TouchPoint(id: 3, x: 0.4, y: 0.5, state: .makeTouch, timestamp: 2.0),
                TouchPoint(id: 4, x: 0.5, y: 0.5, state: .makeTouch, timestamp: 2.0)
            ]
        ))
        let rightClickOut = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 5, timestamp: 2.08,
            touches: [
                TouchPoint(id: 3, x: 0.4, y: 0.5, state: .breakTouch, timestamp: 2.08),
                TouchPoint(id: 4, x: 0.5, y: 0.5, state: .breakTouch, timestamp: 2.08)
            ]
        ))
        XCTAssertEqual(rightClickOut, [.rightClick])
    }

    func testIgnoredTouchIDProducesNoOutput() {
        let router = SplitZoneRouter(config: SplitZoneConfig(profile: .hybrid, splitY: 0.78))
        _ = router.process(
            frame: TouchFrame(
                deviceID: 1, frameNumber: 1, timestamp: 1.0,
                touches: [TouchPoint(id: 99, x: 0.95, y: 0.85, state: .makeTouch, timestamp: 1.0)]
            ),
            ignoredTouchID: 99
        )
        let moveOut = router.process(
            frame: TouchFrame(
                deviceID: 1, frameNumber: 2, timestamp: 1.02,
                touches: [TouchPoint(id: 99, x: 0.90, y: 0.85, state: .touching, timestamp: 1.02)]
            ),
            ignoredTouchID: 99
        )
        XCTAssertTrue(moveOut.isEmpty)
        XCTAssertEqual(router.currentFingerRoles[99], .ignored)
    }
}
