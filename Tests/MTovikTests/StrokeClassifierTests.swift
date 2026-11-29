import XCTest
@testable import MTovik

final class StrokeClassifierTests: XCTestCase {
    func testSwipeCrossingSplitYStaysLockedToKeyboardAndBlocksScrollHijack() {
        let router = SplitZoneRouter(config: SplitZoneConfig(profile: .hybrid, splitY: 0.65, adaptiveSwipeEnabled: true))

        // Start swipe in keyboard zone (y = 0.45 < 0.65)
        _ = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 1, timestamp: 1.0,
            touches: [TouchPoint(id: 5, x: 0.25, y: 0.45, state: .makeTouch, timestamp: 1.0)]
        ))

        // Slide up past splitY = 0.65 (into y = 0.72) -> promotes to swipeUpdated, NOT movePointer!
        let updateOut = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 2, timestamp: 1.04,
            touches: [TouchPoint(id: 5, x: 0.45, y: 0.72, state: .touching, timestamp: 1.04)]
        ))
        XCTAssertTrue(updateOut.contains(where: {
            if case .keyboardSwipeUpdated = $0 { return true }
            return false
        }))
        XCTAssertFalse(updateOut.contains(where: {
            if case .movePointer = $0 { return true }
            return false
        }))

        // Accidental second finger touches down while finger 5 is swiping -> must NOT hijack to scroll!
        let brushOut = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 3, timestamp: 1.08,
            touches: [
                TouchPoint(id: 5, x: 0.60, y: 0.55, state: .touching, timestamp: 1.08),
                TouchPoint(id: 6, x: 0.15, y: 0.20, state: .makeTouch, timestamp: 1.08)
            ]
        ))
        XCTAssertFalse(brushOut.contains(where: {
            if case .scroll = $0 { return true }
            return false
        }))
        XCTAssertEqual(router.currentFingerRoles[5], .keyboard)

        // Release finger 5 -> swipeCompleted
        let endOut = router.process(frame: TouchFrame(
            deviceID: 1, frameNumber: 4, timestamp: 1.15,
            touches: [
                TouchPoint(id: 5, x: 0.60, y: 0.55, state: .breakTouch, timestamp: 1.15),
                TouchPoint(id: 6, x: 0.15, y: 0.20, state: .breakTouch, timestamp: 1.15)
            ]
        ))
        XCTAssertTrue(endOut.contains(where: {
            if case .keyboardSwipeCompleted = $0 { return true }
            return false
        }))
    }

    func testSloppyTapWithMicroJitterAndLiftOffJumpStaysStabilizedTap() {
        let keyRect = CGRect(x: 0.45, y: 0.42, width: 0.09, height: 0.12)
        var classifier = StrokeClassifier(
            startX: 0.495, startY: 0.48, pressure: 0.3, timestamp: 1.0,
            anchorKind: .letterOrGeneral, startKeyTrackpadRect: keyRect, swipeEnabled: true
        )

        // Small wobble inside key rect
        XCTAssertNil(classifier.append(x: 0.502, y: 0.485, pressure: 0.4, timestamp: 1.03))
        // Sudden lift-off roll jump on last sample (> 0.014) -> must still resolve as tap near 0.498, not 0.53!
        XCTAssertNil(classifier.append(x: 0.530, y: 0.505, pressure: 0.1, timestamp: 1.07))
        XCTAssertFalse(classifier.isSwiping)

        guard case let .tap(tx, ty, _)? = classifier.finish(at: 1.08) else {
            return XCTFail("Expected stabilized tap")
        }
        XCTAssertEqual(tx, 0.4985, accuracy: 0.01)
        XCTAssertEqual(ty, 0.4825, accuracy: 0.01)
    }

    func testAdaptiveSwipeRequiresExitingStartKeyAndMinDisplacement() {
        let keyRect = CGRect(x: 0.20, y: 0.40, width: 0.09, height: 0.12)
        var classifier = StrokeClassifier(
            startX: 0.24, startY: 0.46, pressure: 0, timestamp: 1.0,
            anchorKind: .letterOrGeneral, startKeyTrackpadRect: keyRect, swipeEnabled: true
        )

        // Move inside start key bounds -> stays Tap
        XCTAssertNil(classifier.append(x: 0.28, y: 0.46, pressure: 0, timestamp: 1.03))
        XCTAssertFalse(classifier.isSwiping)

        // Exit key rect and cross minDisplacementFromStart -> promotes adaptively to Swipe!
        let promoted = classifier.append(x: 0.36, y: 0.47, pressure: 0, timestamp: 1.06)
        XCTAssertTrue(classifier.isSwiping)
        if case .swipeUpdated = promoted {} else {
            XCTFail("Expected adaptive swipe promotion after leaving start key")
        }
    }

    func testDefaultAimAndLiftTapModeTypesAimedKeyWithoutTriggeringSwipe() {
        var classifier = StrokeClassifier(
            startX: 0.20, startY: 0.30, pressure: 0.2, timestamp: 1.0,
            anchorKind: .letterOrGeneral, swipeEnabled: false
        )

        // User slides finger across keyboard and settles on desired key on HUD
        XCTAssertNil(classifier.append(x: 0.45, y: 0.40, pressure: 0.2, timestamp: 1.15))
        XCTAssertNil(classifier.append(x: 0.745, y: 0.498, pressure: 0.2, timestamp: 1.35))
        XCTAssertNil(classifier.append(x: 0.75, y: 0.50, pressure: 0.2, timestamp: 1.45))
        XCTAssertFalse(classifier.isSwiping)

        guard case let .tap(tx, ty, _)? = classifier.finish(at: 1.50) else {
            return XCTFail("Expected Aim-and-Lift tap at final aimed coordinate")
        }
        XCTAssertEqual(tx, 0.75, accuracy: 0.005)
        XCTAssertEqual(ty, 0.50, accuracy: 0.005)
    }

    func testSpaceAndBackspaceUtilitySwipes() {
        var spaceClassifier = StrokeClassifier(
            startX: 0.40, startY: 0.08, pressure: 0, timestamp: 1.0, anchorKind: .spaceKey, swipeEnabled: true
        )
        _ = spaceClassifier.append(x: 0.52, y: 0.08, pressure: 0, timestamp: 1.08)
        XCTAssertEqual(spaceClassifier.finish(at: 1.15), .spaceSwipeLanguageToggle)

        var bsClassifier = StrokeClassifier(
            startX: 0.90, startY: 0.25, pressure: 0, timestamp: 2.0, anchorKind: .backspaceKey, swipeEnabled: true
        )
        _ = bsClassifier.append(x: 0.78, y: 0.25, pressure: 0, timestamp: 2.08)
        XCTAssertEqual(bsClassifier.finish(at: 2.15), .backspaceSwipeDeleteWord)
    }
}
