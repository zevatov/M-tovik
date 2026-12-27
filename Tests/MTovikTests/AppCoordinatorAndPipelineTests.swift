import XCTest
import CoreGraphics
@testable import MTovik

private final class MockEventTap: EventTapControlling {
    var isInstalled: Bool = false
    var isSuppressing: Bool = false
    var isMouseStripActive: Bool = false
    var lockedCursorLocation: CGPoint?
    var onEmergencyKillSwitch: (() -> Void)?
    var onTapDisabled: ((CGEventType) -> Void)?
    var onMouseStripLeftButtonChanged: ((Bool) -> Void)?
    var onMouseStripRightClick: (() -> Void)?

    var startError: Error?
    var startCalls = 0
    var stopCalls = 0
    var suppressHistory: [Bool] = []

    func start() throws {
        startCalls += 1
        if let startError { throw startError }
        isInstalled = true
    }

    func stop() {
        stopCalls += 1
        isInstalled = false
        isSuppressing = false
        lockedCursorLocation = nil
    }

    func setSuppressing(_ enabled: Bool) {
        suppressHistory.append(enabled)
        isSuppressing = enabled
    }

    func reassertCursorDisassociationIfSuppressing() {}
}

private final class MockPointerInjector: PointerInjecting {
    var isLeftButtonDown: Bool = false
    var onCursorPositionChanged: ((CGPoint) -> Void)?
    var cursorLocation: CGPoint? = CGPoint(x: 500, y: 400)
    var movedDeltas: [(dx: Double, dy: Double)] = []
    var leftClicks = 0
    var rightClicks = 0
    var scrolls: [(dx: Double, dy: Double)] = []
    var releaseCalls = 0
    var warpedPoints: [CGPoint] = []

    func currentCursorLocation() -> CGPoint? { cursorLocation }
    func syncCursorFromSystem() {
        if let cursorLocation {
            onCursorPositionChanged?(cursorLocation)
        }
    }

    func warpCursor(to point: CGPoint) {
        cursorLocation = point
        warpedPoints.append(point)
        onCursorPositionChanged?(point)
    }

    func movePointer(dx: Double, dy: Double) {
        movedDeltas.append((dx, dy))
    }

    func setLeftButtonDown(_ down: Bool) {
        isLeftButtonDown = down
    }

    func releaseLeftButtonIfNeeded() {
        releaseCalls += 1
        isLeftButtonDown = false
    }

    func leftClick() {
        leftClicks += 1
    }

    func rightClick() {
        rightClicks += 1
    }

    func scroll(dx: Double, dy: Double) {
        scrolls.append((dx, dy))
    }
}

private final class MockTextInjector: TextInjecting {
    var text = ""
    func insertText(_ inserted: String) { text.append(inserted) }
    func pressBackspace(count: Int) { text.removeLast(min(count, text.count)) }
    func pressSpace() { text.append(" ") }
    func pressReturn() { text.append("\n") }
    func replaceTrailingCharacters(count: Int, with replacement: String) {
        pressBackspace(count: count)
        insertText(replacement)
    }
}

private final class MockPermissionsChecker: PermissionsChecking {
    var isAccessibilityGranted: Bool = true
    var isInputMonitoringGranted: Bool = true
    var isSecureEventInputEnabled: Bool = false
    var onAccessibilityRevoked: (() -> Void)?
    var onAccessibilityRestored: (() -> Void)?
    var refreshCalls = 0
    var requestAccessibilityCalls = 0

    func refreshPermissions() {
        refreshCalls += 1
    }

    func requestAccessibility() {
        requestAccessibilityCalls += 1
    }
}

final class AppCoordinatorAndPipelineTests: XCTestCase {

    @MainActor
    func testEnterKeyboardModeDeniesWithoutAccessibilityAndAlertsUser() {
        let suiteName = "mtovik-coord-ax-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let permissions = MockPermissionsChecker()
        permissions.isAccessibilityGranted = false
        let eventTap = MockEventTap()
        var toasts: [(String, InfoToast.Kind)] = []

        let coordinator = AppCoordinator(
            permissionsManager: permissions,
            preferences: AppPreferences(defaults: defaults),
            statistics: StatisticsManager(defaults: defaults),
            eventTap: eventTap,
            pointerInjector: MockPointerInjector(),
            textInjector: MockTextInjector(),
            enableHUDWindow: false,
            toastHandler: { msg, kind in toasts.append((msg, kind)) }
        )

        coordinator.toggleKeyboardModeManually()

        XCTAssertFalse(coordinator.isKeyboardModeActive)
        XCTAssertFalse(eventTap.isSuppressing)
        XCTAssertEqual(eventTap.startCalls, 0)
        XCTAssertEqual(permissions.requestAccessibilityCalls, 1)
        XCTAssertEqual(toasts.last?.1, .warning)
    }

    @MainActor
    func testEnterKeyboardModeWarnsOnSecureInputAndDisarmsOnSafetyHooks() async {
        let suiteName = "mtovik-coord-safe-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let permissions = MockPermissionsChecker()
        permissions.isAccessibilityGranted = true
        permissions.isSecureEventInputEnabled = true
        let eventTap = MockEventTap()
        let pointer = MockPointerInjector()
        var toasts: [(String, InfoToast.Kind)] = []

        let coordinator = AppCoordinator(
            permissionsManager: permissions,
            preferences: AppPreferences(defaults: defaults),
            statistics: StatisticsManager(defaults: defaults),
            eventTap: eventTap,
            pointerInjector: pointer,
            textInjector: MockTextInjector(),
            enableHUDWindow: false,
            toastHandler: { msg, kind in toasts.append((msg, kind)) }
        )

        coordinator.toggleKeyboardModeManually()
        XCTAssertTrue(coordinator.isKeyboardModeActive)
        XCTAssertTrue(eventTap.isSuppressing)
        XCTAssertEqual(coordinator.hudState.statusBanner, "Secure Input")
        XCTAssertTrue(toasts.contains { $0.1 == .warning && $0.0.contains("Secure Input") })

        // Simulate 5x Esc emergency kill-switch
        pointer.setLeftButtonDown(true)
        eventTap.onEmergencyKillSwitch?()
        await Task.yield()

        XCTAssertFalse(coordinator.isKeyboardModeActive)
        XCTAssertFalse(eventTap.isSuppressing)
        XCTAssertFalse(eventTap.isInstalled)
        XCTAssertNil(coordinator.hudState.statusBanner)
        XCTAssertFalse(pointer.isLeftButtonDown)
        XCTAssertGreaterThan(pointer.releaseCalls, 0)
        XCTAssertTrue(toasts.contains { $0.1 == .warning && $0.0.contains("5× Esc") })

        // Re-enter and simulate runtime Accessibility revocation
        permissions.isSecureEventInputEnabled = false
        coordinator.toggleKeyboardModeManually()
        XCTAssertTrue(coordinator.isKeyboardModeActive)
        XCTAssertTrue(eventTap.isInstalled)
        XCTAssertNil(coordinator.hudState.statusBanner)

        permissions.isAccessibilityGranted = false
        permissions.onAccessibilityRevoked?()
        await Task.yield()

        XCTAssertFalse(coordinator.isKeyboardModeActive)
        XCTAssertFalse(eventTap.isSuppressing)
        XCTAssertFalse(eventTap.isInstalled)
        XCTAssertTrue(toasts.contains { $0.1 == .warning && $0.0.contains("Accessibility") })
    }

    @MainActor
    func testExitKeyboardModeTearsDownEventTapInIdleAndRestartsOnReentry() {
        let suiteName = "mtovik-coord-idle-tap-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let permissions = MockPermissionsChecker()
        permissions.isAccessibilityGranted = true
        let eventTap = MockEventTap()

        let coordinator = AppCoordinator(
            permissionsManager: permissions,
            preferences: AppPreferences(defaults: defaults),
            statistics: StatisticsManager(defaults: defaults),
            eventTap: eventTap,
            pointerInjector: MockPointerInjector(),
            textInjector: MockTextInjector(),
            enableHUDWindow: false
        )

        coordinator.toggleKeyboardModeManually()
        XCTAssertTrue(coordinator.isKeyboardModeActive)
        XCTAssertTrue(eventTap.isInstalled)
        XCTAssertEqual(eventTap.startCalls, 1)
        XCTAssertEqual(eventTap.stopCalls, 0)

        coordinator.toggleKeyboardModeManually()
        XCTAssertFalse(coordinator.isKeyboardModeActive)
        XCTAssertFalse(eventTap.isInstalled)
        XCTAssertFalse(eventTap.isSuppressing)
        XCTAssertEqual(eventTap.stopCalls, 1)

        coordinator.toggleKeyboardModeManually()
        XCTAssertTrue(coordinator.isKeyboardModeActive)
        XCTAssertTrue(eventTap.isInstalled)
        XCTAssertEqual(eventTap.startCalls, 2)

        coordinator.closeHUDOnly()
        XCTAssertFalse(coordinator.isKeyboardModeActive)
        XCTAssertFalse(eventTap.isInstalled)
        XCTAssertEqual(eventTap.stopCalls, 2)
    }

    @MainActor
    func testCloseHUDOnlyTurnsOffAlwaysShowAndExitsKeyboard() {
        let suiteName = "mtovik-coord-hud-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs = AppPreferences(defaults: defaults)
        prefs.showDebugHUDAlways = true
        let permissions = MockPermissionsChecker()
        let eventTap = MockEventTap()

        let coordinator = AppCoordinator(
            permissionsManager: permissions,
            preferences: prefs,
            statistics: StatisticsManager(defaults: defaults),
            eventTap: eventTap,
            pointerInjector: MockPointerInjector(),
            textInjector: MockTextInjector(),
            enableHUDWindow: false
        )

        coordinator.toggleKeyboardModeManually()
        XCTAssertTrue(coordinator.isKeyboardModeActive)

        coordinator.closeHUDOnly()
        XCTAssertFalse(prefs.showDebugHUDAlways)
        XCTAssertFalse(coordinator.isKeyboardModeActive)
        XCTAssertFalse(eventTap.isSuppressing)
    }

    func testPipelinePhysicalClickSuppressesDuplicateTapClickAndFiltersTrackpadID() {
        let pointer = MockPointerInjector()
        let text = MockTextInjector()
        let pipeline = TouchPipelineProcessor(
            initialLanguage: .en,
            pointerInjector: pointer,
            textInjector: text,
            onStatisticsRecorded: nil
        )
        pipeline.ensureKeyboardStateEntered()
        pipeline.updateSelectedTrackpadID(100)

        // Foreign trackpad ID (200) must be ignored
        let foreignFrame = TouchFrame(
            deviceID: 200,
            frameNumber: 1,
            timestamp: 1.0,
            touches: [TouchPoint(id: 1, x: 0.5, y: 0.85, state: .makeTouch, timestamp: 1.0)]
        )
        let foreignRes = pipeline.process(frame: foreignFrame)
        XCTAssertTrue(foreignRes.outputs.isEmpty)
        XCTAssertTrue(foreignRes.activeTouches.isEmpty)

        // Matching trackpad ID: touch down in top mouse strip + physical click -> lift must NOT fire extra tap leftClick
        let down = TouchFrame(
            deviceID: 100,
            frameNumber: 2,
            timestamp: 2.0,
            touches: [TouchPoint(id: 5, x: 0.5, y: 0.85, state: .makeTouch, timestamp: 2.0)]
        )
        _ = pipeline.process(frame: down)
        pipeline.setLeftButtonDown(true)
        pipeline.setLeftButtonDown(false)

        let lift = TouchFrame(
            deviceID: 100,
            frameNumber: 3,
            timestamp: 2.1,
            touches: [TouchPoint(id: 5, x: 0.5, y: 0.85, state: .breakTouch, timestamp: 2.1)]
        )
        _ = pipeline.process(frame: lift)
        XCTAssertEqual(pointer.leftClicks, 0, "Physical click in mouse strip must suppress synthetic tap click on release")
    }

    func testPipelineRecordsFourFingerAndCornerLaunchGestures() {
        let pipeline = TouchPipelineProcessor(
            initialLanguage: .en,
            pointerInjector: MockPointerInjector(),
            textInjector: MockTextInjector(),
            onStatisticsRecorded: nil
        )

        pipeline.setRecordingLaunchGesture(true)
        let fourTouches = (1...4).map { idx in
            TouchPoint(id: Int32(idx), x: 0.2 * Double(idx), y: 0.5, state: .touching, timestamp: 1.0)
        }
        let res4 = pipeline.process(frame: TouchFrame(deviceID: 1, frameNumber: 1, timestamp: 1.0, touches: fourTouches))
        XCTAssertEqual(res4.recordedGesture?.mode, .fourFingerTap)
        XCTAssertNil(res4.recordedGesture?.corner)

        pipeline.setRecordingLaunchGesture(true)
        let cornerTouch = TouchPoint(id: 9, x: 0.15, y: 0.85, state: .makeTouch, timestamp: 2.0)
        let resCorner = pipeline.process(frame: TouchFrame(deviceID: 1, frameNumber: 2, timestamp: 2.0, touches: [cornerTouch]))
        XCTAssertEqual(resCorner.recordedGesture?.mode, .cornerArc)
        XCTAssertEqual(resCorner.recordedGesture?.corner, .topLeft)
    }

    @MainActor
    func testFrameDispatchGateSuppressesIdleChurnAndThrottlesVisualUpdates() {
        let gate = AppCoordinator.FrameDispatchGate()
        let idleResult = TouchPipelineProcessor.ProcessedResult(
            action: .none,
            fsmState: .idle,
            outputs: [],
            roles: [:],
            activeTouches: [],
            language: .en,
            layer: .letters,
            shiftState: .off,
            candidates: [],
            rawCurrentWord: "",
            highlightedKeyID: nil,
            activeSwipePoints: [],
            deviceID: 1,
            isMouseStripActive: false,
            recordedGesture: nil
        )

        // Repeated quiet idle frames must not wake MainActor at 120 Hz.
        XCTAssertFalse(gate.shouldDispatch(idleResult, now: 1.0))
        XCTAssertFalse(gate.shouldDispatch(idleResult, now: 1.008))

        // Transition into active keyboard state dispatches immediately.
        let activeTouch1 = TouchPoint(id: 1, x: 0.4, y: 0.3, state: .touching, timestamp: 1.016)
        let activeResult1 = TouchPipelineProcessor.ProcessedResult(
            action: .none,
            fsmState: .keyboard,
            outputs: [],
            roles: [1: .keyboard],
            activeTouches: [activeTouch1],
            language: .en,
            layer: .letters,
            shiftState: .off,
            candidates: [],
            rawCurrentWord: "",
            highlightedKeyID: "f",
            activeSwipePoints: [],
            deviceID: 1,
            isMouseStripActive: false,
            recordedGesture: nil
        )
        XCTAssertTrue(gate.shouldDispatch(activeResult1, now: 1.016))

        // Same semantic state 8ms later (120 Hz) is throttled; 20ms later (~50-60 Hz) passes.
        XCTAssertFalse(gate.shouldDispatch(activeResult1, now: 1.024))
        XCTAssertTrue(gate.shouldDispatch(activeResult1, now: 1.036))

        // Discrete output (tap) always bypasses visual throttle immediately.
        let tapResult = TouchPipelineProcessor.ProcessedResult(
            action: .none,
            fsmState: .keyboard,
            outputs: [.keyboardTap(x: 0.4, y: 0.3, pressure: 0.5)],
            roles: [1: .keyboard],
            activeTouches: [activeTouch1],
            language: .en,
            layer: .letters,
            shiftState: .off,
            candidates: [],
            rawCurrentWord: "f",
            highlightedKeyID: "f",
            activeSwipePoints: [],
            deviceID: 1,
            isMouseStripActive: false,
            recordedGesture: nil
        )
        XCTAssertTrue(gate.shouldDispatch(tapResult, now: 1.037))

        // Returning to idle dispatches once to clear HUD, then goes quiet again.
        XCTAssertTrue(gate.shouldDispatch(idleResult, now: 1.050))
        XCTAssertFalse(gate.shouldDispatch(idleResult, now: 1.058))
    }
}
