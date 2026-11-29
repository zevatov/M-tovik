import XCTest
import CoreGraphics
@testable import MTovik

final class CornerActivationFSMTests: XCTestCase {
    private func makeArcFrames(
        corner: ActivationCorner,
        clockwise: Bool,
        touchID: Int32 = 1,
        startTime: TimeInterval = 10.0,
        stepDt: TimeInterval = 0.02,
        steps: Int = 12
    ) -> [TouchFrame] {
        let pivotX = corner.isRightEdge ? 0.84 : 0.16
        let pivotY = corner.isTopEdge ? 0.78 : 0.22
        let rx = 0.13
        let ry = 0.17

        // Clockwise sweeps decrease angle around the inner pivot; counter-clockwise increases it.
        let startDeg: Double
        let endDeg: Double
        switch (corner, clockwise) {
        case (.topRight, true):
            startDeg = 82; endDeg = 8
        case (.topRight, false):
            startDeg = 8; endDeg = 82
        case (.bottomRight, true):
            startDeg = -8; endDeg = -82
        case (.bottomRight, false):
            startDeg = -82; endDeg = -8
        case (.bottomLeft, true):
            startDeg = -98; endDeg = -172
        case (.bottomLeft, false):
            startDeg = -172; endDeg = -98
        case (.topLeft, true):
            startDeg = 172; endDeg = 98
        case (.topLeft, false):
            startDeg = 98; endDeg = 172
        }

        var frames: [TouchFrame] = []
        for i in 0...steps {
            let frac = Double(i) / Double(steps)
            let rad = (startDeg + (endDeg - startDeg) * frac) * .pi / 180.0
            let x = min(0.99, max(0.01, pivotX + rx * cos(rad)))
            let y = min(0.99, max(0.01, pivotY + ry * sin(rad)))
            let state: TouchState = (i == 0) ? .makeTouch : .touching
            let t = startTime + Double(i) * stepDt
            let touch = TouchPoint(id: touchID, x: x, y: y, state: state, timestamp: t)
            frames.append(TouchFrame(deviceID: 1, frameNumber: Int32(i), timestamp: t, touches: [touch]))
        }
        return frames
    }

    func testTopRightClockwiseEntersAndCounterClockwiseExits() {
        let expectedCursor = CGPoint(x: 420, y: 315)
        let fsm = CornerActivationFSM(
            config: CornerActivationConfig(corner: .topRight),
            cursorPositionProvider: { expectedCursor }
        )

        var enteredAction: CornerFSMAction = .none
        for frame in makeArcFrames(corner: .topRight, clockwise: true, touchID: 7, startTime: 1.0) {
            let action = fsm.process(frame: frame)
            if action != .none { enteredAction = action }
        }

        XCTAssertEqual(enteredAction, .enteredKeyboard(restoreCursorTo: expectedCursor))
        XCTAssertTrue(fsm.state.isKeyboardActive)
        XCTAssertEqual(fsm.consumedTouchID, 7)

        // Release consumed finger
        let releaseFrame = TouchFrame(
            deviceID: 1,
            frameNumber: 99,
            timestamp: 1.4,
            touches: [TouchPoint(id: 7, x: 0.96, y: 0.80, state: .breakTouch, timestamp: 1.4)]
        )
        _ = fsm.process(frame: releaseFrame)
        XCTAssertNil(fsm.consumedTouchID)

        // Counter-clockwise exit arc after cooldown
        var exitedAction: CornerFSMAction = .none
        for frame in makeArcFrames(corner: .topRight, clockwise: false, touchID: 8, startTime: 2.0) {
            let action = fsm.process(frame: frame)
            if action != .none { exitedAction = action }
        }

        XCTAssertEqual(exitedAction, .exitedKeyboard)
        XCTAssertFalse(fsm.state.isKeyboardActive)
    }

    func testBottomRightClockwiseAndCounterClockwise() {
        let fsm = CornerActivationFSM(
            config: CornerActivationConfig(corner: .bottomRight),
            cursorPositionProvider: { .zero }
        )

        var entered = false
        for frame in makeArcFrames(corner: .bottomRight, clockwise: true, touchID: 3, startTime: 5.0) {
            if case .enteredKeyboard = fsm.process(frame: frame) {
                entered = true
            }
        }
        XCTAssertTrue(entered)
        XCTAssertTrue(fsm.state.isKeyboardActive)

        // Release finger
        _ = fsm.process(frame: TouchFrame(
            deviceID: 1,
            frameNumber: 50,
            timestamp: 5.4,
            touches: [TouchPoint(id: 3, x: 0.88, y: 0.05, state: .breakTouch, timestamp: 5.4)]
        ))

        var exited = false
        for frame in makeArcFrames(corner: .bottomRight, clockwise: false, touchID: 4, startTime: 6.0) {
            if case .exitedKeyboard = fsm.process(frame: frame) {
                exited = true
            }
        }
        XCTAssertTrue(exited)
        XCTAssertEqual(fsm.state, .idle)
    }

    func testNormalPassThroughIntoCornerDoesNotActivate() {
        let fsm = CornerActivationFSM(config: CornerActivationConfig(corner: .topRight))

        for i in 0...15 {
            let frac = Double(i) / 15.0
            let x = 0.45 + 0.52 * frac
            let y = 0.45 + 0.52 * frac
            let state: TouchState = (i == 0) ? .makeTouch : .touching
            let t = 10.0 + Double(i) * 0.015
            let frame = TouchFrame(
                deviceID: 1,
                frameNumber: Int32(i),
                timestamp: t,
                touches: [TouchPoint(id: 1, x: x, y: y, state: state, timestamp: t)]
            )
            XCTAssertEqual(fsm.process(frame: frame), .none)
        }
        XCTAssertEqual(fsm.state, .idle)
    }

    func testStraightLineInsideCornerPocketDoesNotActivate() {
        let fsm = CornerActivationFSM(config: CornerActivationConfig(corner: .topRight))

        // Horizontal drag along top edge inside pocket
        for i in 0...10 {
            let frac = Double(i) / 10.0
            let x = 0.86 + 0.12 * frac
            let y = 0.95
            let state: TouchState = (i == 0) ? .makeTouch : .touching
            let t = 20.0 + Double(i) * 0.02
            let frame = TouchFrame(
                deviceID: 1,
                frameNumber: Int32(i),
                timestamp: t,
                touches: [TouchPoint(id: 1, x: x, y: y, state: state, timestamp: t)]
            )
            XCTAssertEqual(fsm.process(frame: frame), .none)
        }
        XCTAssertFalse(fsm.state.isKeyboardActive)
    }

    func testMultiFingerTouchInCornerAbortsArming() {
        let fsm = CornerActivationFSM(config: CornerActivationConfig(corner: .topRight))
        let frames = makeArcFrames(corner: .topRight, clockwise: true, touchID: 1, startTime: 30.0)

        // Process first 3 frames normally
        for f in frames.prefix(3) {
            _ = fsm.process(frame: f)
        }
        if case .cornerArmed = fsm.state {} else {
            XCTFail("Expected cornerArmed state")
        }

        // Introduce second finger -> must abort to idle
        let twoFingerFrame = TouchFrame(
            deviceID: 1,
            frameNumber: 99,
            timestamp: 30.08,
            touches: [
                TouchPoint(id: 1, x: 0.92, y: 0.94, state: .touching, timestamp: 30.08),
                TouchPoint(id: 2, x: 0.50, y: 0.50, state: .makeTouch, timestamp: 30.08)
            ]
        )
        XCTAssertEqual(fsm.process(frame: twoFingerFrame), .none)
        XCTAssertEqual(fsm.state, .idle)
    }

    func testSlowArcExceedingMaxDurationAborts() {
        let fsm = CornerActivationFSM(config: CornerActivationConfig(corner: .topRight, maxDuration: 0.40))
        let slowFrames = makeArcFrames(corner: .topRight, clockwise: true, touchID: 1, startTime: 40.0, stepDt: 0.08, steps: 10)

        for frame in slowFrames {
            XCTAssertEqual(fsm.process(frame: frame), .none)
        }
        XCTAssertEqual(fsm.state, .idle)
    }

    func testLeftCornersAndFourFingerTapToggle() {
        for corner in [ActivationCorner.bottomLeft, ActivationCorner.topLeft] {
            let fsm = CornerActivationFSM(
                config: CornerActivationConfig(triggerMode: .cornerArc, corner: corner),
                cursorPositionProvider: { .zero }
            )
            var entered = false
            for frame in makeArcFrames(corner: corner, clockwise: true, touchID: 11, startTime: 50.0) {
                if case .enteredKeyboard = fsm.process(frame: frame) { entered = true }
            }
            XCTAssertTrue(entered, "Expected entry for \(corner)")
            _ = fsm.process(frame: TouchFrame(deviceID: 1, frameNumber: 90, timestamp: 50.4, touches: []))

            var exited = false
            for frame in makeArcFrames(corner: corner, clockwise: false, touchID: 12, startTime: 51.0) {
                if case .exitedKeyboard = fsm.process(frame: frame) { exited = true }
            }
            XCTAssertTrue(exited, "Expected exit for \(corner)")
        }

        let fourFsm = CornerActivationFSM(
            config: CornerActivationConfig(triggerMode: .fourFingerTap),
            cursorPositionProvider: { CGPoint(x: 100, y: 200) }
        )
        let touches = (1...4).map { idx in
            TouchPoint(id: Int32(idx), x: 0.2 * Double(idx), y: 0.5, state: .makeTouch, timestamp: 60.0)
        }
        XCTAssertEqual(fourFsm.process(frame: TouchFrame(deviceID: 1, frameNumber: 1, timestamp: 60.0, touches: touches)), .none)
        let entryAction = fourFsm.process(frame: TouchFrame(deviceID: 1, frameNumber: 2, timestamp: 60.08, touches: []))
        XCTAssertEqual(entryAction, .enteredKeyboard(restoreCursorTo: CGPoint(x: 100, y: 200)))
        XCTAssertTrue(fourFsm.state.isKeyboardActive)
    }
}
