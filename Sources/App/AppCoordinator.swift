import Foundation
import AppKit
import Combine
import CoreGraphics

/// Thread-safe, non-isolated touch pipeline owner so `MultitouchBridge`'s
/// high-priority serial queue never blocks on `@MainActor`.
internal final class TouchPipelineProcessor: @unchecked Sendable {
    struct ProcessedResult {
        let action: CornerFSMAction
        let fsmState: CornerFSMState
        let outputs: [SplitZoneOutput]
        let roles: [Int32: FingerRole]
        let activeTouches: [TouchPoint]
        let language: KeyboardLanguage
        let layer: KeyboardLayer
        let shiftState: ShiftState
        let candidates: [WordCandidate]
        let rawCurrentWord: String
        let highlightedKeyID: String?
        let activeSwipePoints: [CGPoint]
        let deviceID: UInt64
        let isMouseStripActive: Bool
        let recordedGesture: (mode: LaunchTriggerMode, corner: ActivationCorner?)?
    }

    private let lock = NSLock()
    private let pointerInjector: PointerInjecting
    private let textInjector: TextInjecting
    private let cornerFSM: CornerActivationFSM
    private let splitRouter = SplitZoneRouter()
    private let swipeDecoder = DtwSwipeDecoder(scorer: LanguageScorer.shared)
    private let coreMLSwipeDecoder: CoreMLSwipeDecoder
    private let typingSession: TypingSessionController
    private var currentSwipePoints: [CGPoint] = []
    private var selectedTrackpadID: UInt64 = 0
    private var physicalClickInCurrentMouseStroke = false
    private var isRecordingLaunchGesture = false

    init(
        initialLanguage: KeyboardLanguage,
        pointerInjector: PointerInjecting = SyntheticPointerInjector(),
        textInjector: TextInjecting = UnicodeInjector(),
        onStatisticsRecorded: ((_ charactersDelta: Int, _ wordsDelta: Int) -> Void)? = { charsDelta, wordsDelta in
            Task { @MainActor in
                StatisticsManager.shared.record(charactersDelta: charsDelta, wordsDelta: wordsDelta, interactionsDelta: 1)
            }
        }
    ) {
        self.pointerInjector = pointerInjector
        self.textInjector = textInjector
        let coreML = CoreMLSwipeDecoder(scorer: LanguageScorer.shared, dtwFallback: swipeDecoder)
        self.coreMLSwipeDecoder = coreML
        self.cornerFSM = CornerActivationFSM(cursorPositionProvider: {
            pointerInjector.currentCursorLocation()
        })
        self.typingSession = TypingSessionController(
            initialLanguage: initialLanguage,
            decoder: BayesianTapDecoder(scorer: LanguageScorer.shared),
            swipeDecoder: swipeDecoder,
            coreMLSwipeDecoder: coreML,
            injector: textInjector
        )
        self.typingSession.onStatisticsRecorded = onStatisticsRecorded
    }

    func setRecordingLaunchGesture(_ recording: Bool) {
        lock.lock()
        isRecordingLaunchGesture = recording
        lock.unlock()
    }

    func preloadSwipeIndices() {
        coreMLSwipeDecoder.preload(languages: [.en, .ru])
    }

    var pocketSize: (width: Double, height: Double) {
        lock.lock()
        let size = (cornerFSM.config.pocketWidth, cornerFSM.config.pocketHeight)
        lock.unlock()
        return size
    }

    func syncCursorFromSystem() {
        pointerInjector.syncCursorFromSystem()
    }

    func warpCursor(to point: CGPoint) {
        pointerInjector.warpCursor(to: point)
    }

    func setLeftButtonDown(_ down: Bool) {
        if down {
            lock.lock()
            physicalClickInCurrentMouseStroke = true
            lock.unlock()
        }
        pointerInjector.setLeftButtonDown(down)
    }

    func rightClick() {
        pointerInjector.rightClick()
    }

    func releaseMouseButtonsIfNeeded() {
        lock.lock()
        physicalClickInCurrentMouseStroke = false
        lock.unlock()
        pointerInjector.releaseLeftButtonIfNeeded()
    }

    func updateTriggerMode(_ mode: LaunchTriggerMode) {
        lock.lock()
        cornerFSM.config.triggerMode = mode
        lock.unlock()
    }

    func updateCorner(_ corner: ActivationCorner) {
        lock.lock()
        cornerFSM.config.corner = corner
        lock.unlock()
    }

    func updateSplitProfile(_ profile: SplitZoneProfile) {
        lock.lock()
        splitRouter.config.profile = profile
        lock.unlock()
    }

    func updateSplitY(_ splitY: Double) {
        lock.lock()
        splitRouter.config.splitY = splitY
        lock.unlock()
    }

    func updateAdaptiveSwipe(_ enabled: Bool) {
        lock.lock()
        splitRouter.config.adaptiveSwipeEnabled = enabled
        lock.unlock()
    }

    func updateSwipeSensitivity(_ sensitivity: Double) {
        let clamped = min(max(sensitivity, 0.2), 1.0)
        let norm = (clamped - 0.2) / 0.8
        lock.lock()
        splitRouter.config.strokeConfig.minDisplacementFromStart = 0.125 - norm * (0.125 - 0.045)
        splitRouter.config.strokeConfig.minCompletedSwipeSpan = 0.135 - norm * (0.135 - 0.060)
        splitRouter.config.strokeConfig.startKeyExitPadding = 0.024 - norm * (0.024 - 0.004)
        lock.unlock()
    }

    func updateForceTouchShift(_ enabled: Bool) {
        lock.lock()
        typingSession.forceTouchShiftEnabled = enabled
        lock.unlock()
    }

    func updateSelectedTrackpadID(_ id: UInt64) {
        lock.lock()
        selectedTrackpadID = id
        lock.unlock()
    }

    func setLanguage(_ language: KeyboardLanguage) {
        lock.lock()
        typingSession.setLanguage(language)
        lock.unlock()
    }

    func forceResetToIdle() {
        lock.lock()
        cornerFSM.forceResetToIdle()
        splitRouter.reset()
        typingSession.resetWordBuffer()
        currentSwipePoints.removeAll()
        lock.unlock()
    }

    func ensureKeyboardStateEntered() {
        lock.lock()
        if !cornerFSM.state.isKeyboardActive {
            cornerFSM.forceEnterKeyboard()
        }
        lock.unlock()
    }

    func process(frame: TouchFrame) -> ProcessedResult {
        lock.lock()
        if selectedTrackpadID != 0 && frame.deviceID != selectedTrackpadID {
            let lang = typingSession.language
            let layer = typingSession.layer
            let shift = typingSession.shiftState
            let cands = typingSession.candidates
            let raw = typingSession.rawCurrentWord
            let fsm = cornerFSM.state
            let roles = splitRouter.currentFingerRoles
            let pts = currentSwipePoints
            lock.unlock()
            return ProcessedResult(
                action: .none, fsmState: fsm, outputs: [], roles: roles,
                activeTouches: [], language: lang, layer: layer, shiftState: shift,
                candidates: cands, rawCurrentWord: raw, highlightedKeyID: nil,
                activeSwipePoints: pts, deviceID: frame.deviceID,
                isMouseStripActive: roles.values.contains(.mouseStrip) || pointerInjector.isLeftButtonDown,
                recordedGesture: nil
            )
        }

        if isRecordingLaunchGesture {
            let active = frame.activeTouches
            var detected: (LaunchTriggerMode, ActivationCorner?)? = nil
            if active.count >= 4 {
                detected = (.fourFingerTap, nil)
            } else if active.count == 1, let t = active.first, t.state.isTouchDown {
                let nearLeft = t.x <= 0.38
                let nearRight = t.x >= 0.62
                let nearBottom = t.y <= 0.38
                let nearTop = t.y >= 0.62
                if (nearLeft || nearRight) && (nearBottom || nearTop) {
                    let corner: ActivationCorner
                    switch (nearRight, nearTop) {
                    case (true, true): corner = .topRight
                    case (true, false): corner = .bottomRight
                    case (false, true): corner = .topLeft
                    case (false, false): corner = .bottomLeft
                    }
                    detected = (.cornerArc, corner)
                }
            }
            if detected != nil {
                isRecordingLaunchGesture = false
            }
            let lang = typingSession.language
            let layer = typingSession.layer
            let shift = typingSession.shiftState
            let cands = typingSession.candidates
            let raw = typingSession.rawCurrentWord
            let fsm = cornerFSM.state
            let roles = splitRouter.currentFingerRoles
            let pts = currentSwipePoints
            lock.unlock()
            return ProcessedResult(
                action: .none, fsmState: fsm, outputs: [], roles: roles,
                activeTouches: active, language: lang, layer: layer, shiftState: shift,
                candidates: cands, rawCurrentWord: raw, highlightedKeyID: nil,
                activeSwipePoints: pts, deviceID: frame.deviceID,
                isMouseStripActive: false,
                recordedGesture: detected
            )
        }
        let action = cornerFSM.process(frame: frame)
        let currentFSMState = cornerFSM.state
        let consumedID = cornerFSM.consumedTouchID
        let activeSplitY = splitRouter.config.profile.usesTopStrip ? splitRouter.config.splitY : 1.0

        let justEntered: Bool
        if case .enteredKeyboard = action {
            justEntered = true
        } else {
            justEntered = false
        }

        var outputs: [SplitZoneOutput] = []
        if currentFSMState.isKeyboardActive && !justEntered {
            outputs = splitRouter.process(
                frame: frame,
                ignoredTouchID: consumedID,
                keyboardAnchorResolver: { [typingSession] x, y in
                    typingSession.anchorInfo(trackpadX: x, trackpadY: y, splitY: activeSplitY)
                }
            )
        } else if !currentFSMState.isKeyboardActive {
            splitRouter.reset()
            typingSession.resetWordBuffer()
            currentSwipePoints.removeAll()
        }
        let roles = splitRouter.currentFingerRoles

        // Handle keyboard tap & swipe decoding + direct Unicode injection while still serialized.
        for output in outputs {
            switch output {
            case .keyboardTap(let x, let y, let pressure):
                currentSwipePoints.removeAll()
                typingSession.handleTap(
                    trackpadX: x,
                    trackpadY: y,
                    splitY: activeSplitY,
                    timestamp: frame.timestamp,
                    pressure: pressure
                )
            case .keyboardSwipeUpdated(let points):
                currentSwipePoints = points
            case .keyboardSwipeCompleted(let samples):
                currentSwipePoints.removeAll()
                typingSession.handleSwipeCompleted(samples: samples, splitY: activeSplitY)
            case .keyboardSpaceSwipeLanguageToggle:
                currentSwipePoints.removeAll()
                typingSession.handleSpaceSwipeLanguageToggle()
            case .keyboardBackspaceSwipeDeleteWord:
                currentSwipePoints.removeAll()
                typingSession.handleBackspaceSwipeDeleteWord()
            case .movePointer, .leftClick, .rightClick, .scroll:
                break
            }
        }

        let highlightedKeyID: String? = {
            guard currentFSMState.isKeyboardActive else { return nil }
            guard let kbTouch = frame.activeTouches.first(where: { roles[$0.id] == .keyboard }) else {
                return nil
            }
            let uv = KeyboardLayout.toKeyboardSpace(
                trackpadX: kbTouch.x,
                trackpadY: kbTouch.y,
                splitY: activeSplitY
            )
            return typingSession.currentLayout.hitTest(u: Double(uv.x), v: Double(uv.y))?.id
        }()

        let language = typingSession.language
        let layer = typingSession.layer
        let shiftState = typingSession.shiftState
        let candidates = typingSession.candidates
        let rawWord = typingSession.rawCurrentWord
        let swipePoints = currentSwipePoints
        let hasMouseStripFinger = roles.values.contains(.mouseStrip)
        let suppressTapClick = physicalClickInCurrentMouseStroke
        if !hasMouseStripFinger {
            physicalClickInCurrentMouseStroke = false
        }
        let mouseStripActive = hasMouseStripFinger || pointerInjector.isLeftButtonDown
        lock.unlock()

        for output in outputs {
            switch output {
            case .movePointer(let dx, let dy):
                pointerInjector.movePointer(dx: dx, dy: dy)
            case .leftClick:
                if !suppressTapClick {
                    pointerInjector.leftClick()
                }
            case .rightClick:
                pointerInjector.rightClick()
            case .scroll(let dx, let dy):
                pointerInjector.scroll(dx: dx, dy: dy)
            case .keyboardTap, .keyboardSwipeUpdated, .keyboardSwipeCompleted,
                 .keyboardSpaceSwipeLanguageToggle, .keyboardBackspaceSwipeDeleteWord:
                break
            }
        }

        return ProcessedResult(
            action: action,
            fsmState: currentFSMState,
            outputs: outputs,
            roles: roles,
            activeTouches: frame.activeTouches,
            language: language,
            layer: layer,
            shiftState: shiftState,
            candidates: candidates,
            rawCurrentWord: rawWord,
            highlightedKeyID: highlightedKeyID,
            activeSwipePoints: swipePoints,
            deviceID: frame.deviceID,
            isMouseStripActive: mouseStripActive,
            recordedGesture: nil
        )
    }
}

/// Coordinates the multitouch pipeline, mode FSM, event suppression,
/// split-zone pointer/scroll injection, tap-to-type decoding, haptics, and Glass HUD.
@MainActor
public final class AppCoordinator: ObservableObject {
    public static let shared = AppCoordinator()

    private final class ObserverBag {
        private var entries: [(center: NotificationCenter, token: NSObjectProtocol)] = []

        func add(center: NotificationCenter, token: NSObjectProtocol) {
            entries.append((center, token))
        }

        deinit {
            for entry in entries {
                entry.center.removeObserver(entry.token)
            }
        }
    }

    internal final class FrameDispatchGate: @unchecked Sendable {
        private let lock = NSLock()
        private var hudAlwaysVisible = false
        private var lastDispatchedWasIdle = true
        private var lastVisualDispatchUptime: TimeInterval = 0
        private var lastHighlightedKeyID: String?
        private var lastRawWord: String = ""
        private var lastCandidateCount: Int = 0
        private var lastFSMState: CornerFSMState = .idle
        private var lastTouchCount: Int = 0

        func setHUDAlwaysVisible(_ visible: Bool) {
            lock.lock()
            hudAlwaysVisible = visible
            if visible {
                lastDispatchedWasIdle = false
            }
            lock.unlock()
        }

        func shouldDispatch(_ result: TouchPipelineProcessor.ProcessedResult, now: TimeInterval) -> Bool {
            lock.lock()
            defer { lock.unlock() }

            // Never drop discrete state transitions, taps, swipes, or gesture recordings.
            if result.recordedGesture != nil || !result.outputs.isEmpty {
                recordDispatchedLocked(result, now: now)
                return true
            }
            if case .none = result.action {
                // Continue checking state changes below.
            } else {
                recordDispatchedLocked(result, now: now)
                return true
            }

            let isIdleQuiet = (result.fsmState == .idle) && !hudAlwaysVisible
            if isIdleQuiet {
                if lastDispatchedWasIdle {
                    return false
                }
                lastDispatchedWasIdle = true
                lastFSMState = .idle
                lastHighlightedKeyID = nil
                lastRawWord = ""
                lastCandidateCount = 0
                lastTouchCount = 0
                lastVisualDispatchUptime = now
                return true
            }

            // Always dispatch immediately when semantic HUD state changes.
            if result.fsmState != lastFSMState
                || result.highlightedKeyID != lastHighlightedKeyID
                || result.rawCurrentWord != lastRawWord
                || result.candidates.count != lastCandidateCount
                || result.activeTouches.count != lastTouchCount {
                recordDispatchedLocked(result, now: now)
                return true
            }

            // Throttle purely visual 120 Hz touch-coordinate refreshes to ~60 Hz.
            guard now - lastVisualDispatchUptime >= (1.0 / 60.0) else {
                return false
            }
            recordDispatchedLocked(result, now: now)
            return true
        }

        private func recordDispatchedLocked(_ result: TouchPipelineProcessor.ProcessedResult, now: TimeInterval) {
            lastDispatchedWasIdle = (result.fsmState == .idle) && !hudAlwaysVisible
            lastFSMState = result.fsmState
            lastHighlightedKeyID = result.highlightedKeyID
            lastRawWord = result.rawCurrentWord
            lastCandidateCount = result.candidates.count
            lastTouchCount = result.activeTouches.count
            lastVisualDispatchUptime = now
        }
    }

    @Published public private(set) var isKeyboardModeActive: Bool = false
    @Published public private(set) var lastStatusMessage: String = "Готов (IDLE)"
    @Published public private(set) var lastError: String?
    @Published public private(set) var connectedTrackpads: [TrackpadDeviceInfo] = []
    @Published public private(set) var isRecordingLaunchGesture: Bool = false

    public let hudState = HUDState()
    public let actuatorEngine = MTActuatorEngine()
    public let permissionsManager: PermissionsChecking
    public let preferences: AppPreferences

    private let bridge = MultitouchBridge()
    private let eventTap: EventTapControlling
    internal let pipeline: TouchPipelineProcessor
    private let hudController: HUDPanelController
    private let enableHUDWindow: Bool
    private let toastHandler: (String, InfoToast.Kind) -> Void
    private let observerBag = ObserverBag()
    private let frameDispatchGate = FrameDispatchGate()
    private var cancellables = Set<AnyCancellable>()
    private var isStarted = false
    private var lastAppliedHUDVisibility: Bool?
    private var wakeReconnectWorkItem: DispatchWorkItem?

    private convenience init() {
        let preferred = SystemLayoutDetector.detectPreferredLanguages().first ?? .en
        self.init(
            initialLanguage: preferred,
            permissionsManager: PermissionsManager.shared,
            preferences: .shared,
            statistics: .shared,
            eventTap: GuardedEventTap(),
            pointerInjector: SyntheticPointerInjector(),
            textInjector: UnicodeInjector(),
            enableHUDWindow: true,
            toastHandler: { message, kind in
                WindowManager.shared.showInfoToast(message: message, kind: kind)
            }
        )
    }

    internal init(
        initialLanguage: KeyboardLanguage = .en,
        permissionsManager: PermissionsChecking,
        preferences: AppPreferences,
        statistics: StatisticsManager,
        eventTap: EventTapControlling,
        pointerInjector: PointerInjecting,
        textInjector: TextInjecting,
        enableHUDWindow: Bool = false,
        toastHandler: @escaping (String, InfoToast.Kind) -> Void = { _, _ in }
    ) {
        self.permissionsManager = permissionsManager
        self.preferences = preferences
        self.eventTap = eventTap
        self.enableHUDWindow = enableHUDWindow
        self.toastHandler = toastHandler
        pointerInjector.onCursorPositionChanged = { [weak eventTap] point in
            eventTap?.lockedCursorLocation = point
        }
        self.pipeline = TouchPipelineProcessor(
            initialLanguage: initialLanguage,
            pointerInjector: pointerInjector,
            textInjector: textInjector,
            onStatisticsRecorded: { charsDelta, wordsDelta in
                Task { @MainActor in
                    statistics.record(charactersDelta: charsDelta, wordsDelta: wordsDelta, interactionsDelta: 1)
                }
            }
        )
        self.hudController = HUDPanelController(hudState: hudState)
        self.hudState.keyboardLanguage = initialLanguage
        self.hudController.onCloseHUDRequested = { [weak self] in
            self?.closeHUDOnly()
        }
        self.hudController.onCustomSizeCommitted = { [weak self] size in
            self?.preferences.customHUDWidth = Double(size.width)
            self?.preferences.customHUDHeight = Double(size.height)
        }
        if preferences.customHUDWidth >= 340, preferences.customHUDHeight >= 220 {
            self.hudController.customSizeOverride = CGSize(
                width: preferences.customHUDWidth,
                height: preferences.customHUDHeight
            )
        }
        bindPreferences()
        bindSafetyHooks()
    }

    public func start() {
        guard !isStarted else { return }
        isStarted = true

        permissionsManager.refreshPermissions()
        syncPreferencesToPipeline()

        // Warm up the 104k EN/RU dictionaries and DTW swipe templates off the main thread.
        let pipelineForPreload = pipeline
        DispatchQueue.global(qos: .utility).async {
            if let bundleStore = LanguageScorer.shared.frequencyStore as? BundleFrequencyStore {
                bundleStore.preload(languages: ["en", "ru"])
            }
            pipelineForPreload.preloadSwipeIndices()
        }

        let pipelineRef = pipeline
        let tapRef = eventTap
        let dispatchGate = frameDispatchGate
        bridge.onFrame = { [weak self] frame in
            let result = pipelineRef.process(frame: frame)
            tapRef.isMouseStripActive = result.isMouseStripActive
            guard dispatchGate.shouldDispatch(result, now: ProcessInfo.processInfo.systemUptime) else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.applyPipelineResult(result)
            }
        }

        do {
            try bridge.start()
            connectedTrackpads = bridge.connectedDevices
            if let initial = resolvedInitialTrackpad() {
                hudState.activeTrackpad = initial
                hudController.refreshPhysicalSize()
            }
            lastStatusMessage = "Трекпад подключён (IDLE)"
            lastError = nil
            AppLogger.shared.log("✅ MultitouchBridge started: \(connectedTrackpads.count) trackpad(s)")
        } catch {
            lastError = error.localizedDescription
            lastStatusMessage = "Ошибка трекпада"
            AppLogger.shared.logPipeline(stage: "start", code: "bridge_error", reason: AppLogger.sanitizedError(error))
            toastHandler("Не удалось подключить трекпад: \(error.localizedDescription)", .warning)
        }

        updateHUDVisibility()
    }

    public func shutdown() {
        wakeReconnectWorkItem?.cancel()
        wakeReconnectWorkItem = nil
        exitKeyboardMode(reason: "Завершение работы")
        eventTap.stop()
        bridge.stop()
        actuatorEngine.closeActuator()
        isStarted = false
    }

    internal func scheduleTrackpadReconnect(reason: String, delay: TimeInterval = 0.6) {
        guard isStarted else { return }
        wakeReconnectWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            Task { @MainActor [weak self] in
                self?.reconnectTrackpads(reason: reason)
            }
        }
        wakeReconnectWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    public func reconnectTrackpads(reason: String = "Восстановление после сна") {
        guard isStarted else { return }
        actuatorEngine.closeActuator()
        do {
            try bridge.restart()
            connectedTrackpads = bridge.connectedDevices
            if let initial = resolvedInitialTrackpad() {
                hudState.activeTrackpad = initial
                hudController.refreshPhysicalSize()
            }
            lastError = nil
            if !isKeyboardModeActive {
                lastStatusMessage = "Трекпад подключён (IDLE)"
            }
            AppLogger.shared.logPipeline(
                stage: "reconnectTrackpad",
                action: "restarted",
                reason: "\(reason) (\(connectedTrackpads.count) device(s))"
            )
        } catch {
            lastError = error.localizedDescription
            AppLogger.shared.logPipeline(
                stage: "reconnectTrackpad",
                code: "bridge_error",
                reason: "\(reason): \(AppLogger.sanitizedError(error))"
            )
        }
    }

    public func toggleKeyboardModeManually() {
        if isKeyboardModeActive {
            exitKeyboardMode(reason: "Отключено вручную из меню")
        } else {
            enterKeyboardMode(restoreCursorTo: nil, reason: "Включено вручную из меню")
        }
    }

    public func emergencyResetToIdle(reason: String = "Аварийный сброс", notifyUser: Bool = false) {
        let wasActive = isKeyboardModeActive
        AppLogger.shared.logPipeline(stage: "safetyReset", action: "idle", reason: reason)
        exitKeyboardMode(reason: reason)
        if notifyUser && wasActive {
            toastHandler("M-tovik сброшен в IDLE: \(reason)", .warning)
        }
    }

    public func closeHUDOnly() {
        if preferences.showDebugHUDAlways {
            preferences.showDebugHUDAlways = false
        }
        exitKeyboardMode(reason: "Закрыто через HUD")
    }

    public func setKeyboardLanguage(_ language: KeyboardLanguage) {
        pipeline.setLanguage(language)
        hudState.keyboardLanguage = language
        hudState.candidates = []
        hudState.rawCurrentWord = ""
    }

    public func testHapticActuation(id: Int32) -> Bool {
        actuatorEngine.testActuation(id: id)
    }

    public func beginLaunchGestureRecording() {
        isRecordingLaunchGesture = true
        pipeline.setRecordingLaunchGesture(true)
    }

    public func cancelLaunchGestureRecording() {
        isRecordingLaunchGesture = false
        pipeline.setRecordingLaunchGesture(false)
    }

    public func resetHUDToPhysicalSize() {
        preferences.resetCustomHUDSize()
        hudController.customSizeOverride = nil
        if let info = resolvedInitialTrackpad() {
            hudState.activeTrackpad = info
        }
        hudController.refreshPhysicalSize()
    }

    private func bindPreferences() {
        preferences.$launchTriggerMode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] mode in
                self?.pipeline.updateTriggerMode(mode)
                self?.hudState.launchTriggerMode = mode
            }
            .store(in: &cancellables)

        preferences.$activationCorner
            .receive(on: DispatchQueue.main)
            .sink { [weak self] corner in
                self?.pipeline.updateCorner(corner)
                self?.hudState.activationCorner = corner
            }
            .store(in: &cancellables)

        preferences.$splitZoneProfile
            .receive(on: DispatchQueue.main)
            .sink { [weak self] profile in
                self?.pipeline.updateSplitProfile(profile)
                self?.hudState.splitZoneProfile = profile
            }
            .store(in: &cancellables)

        preferences.$splitY
            .receive(on: DispatchQueue.main)
            .sink { [weak self] splitY in
                self?.pipeline.updateSplitY(splitY)
                self?.hudState.splitY = splitY
            }
            .store(in: &cancellables)

        preferences.$hapticProfile
            .receive(on: DispatchQueue.main)
            .sink { [weak self] profile in
                self?.actuatorEngine.isEnabled = (profile == .whisper)
            }
            .store(in: &cancellables)

        preferences.$whisperActuationID
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in
                self?.actuatorEngine.whisperActuationID = Int32(id)
            }
            .store(in: &cancellables)

        preferences.$showDebugHUDAlways
            .receive(on: DispatchQueue.main)
            .sink { [weak self] always in
                self?.frameDispatchGate.setHUDAlwaysVisible(always)
                self?.updateHUDVisibility()
            }
            .store(in: &cancellables)

        preferences.$experimentalSwipeEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.pipeline.updateAdaptiveSwipe(enabled)
                self?.hudState.experimentalSwipeEnabled = enabled
            }
            .store(in: &cancellables)

        preferences.$swipeSensitivity
            .receive(on: DispatchQueue.main)
            .sink { [weak self] sensitivity in
                self?.pipeline.updateSwipeSensitivity(sensitivity)
            }
            .store(in: &cancellables)

        preferences.$forceTouchShiftEnabled
            .receive(on: DispatchQueue.main)
            .sink { [weak self] enabled in
                self?.pipeline.updateForceTouchShift(enabled)
                self?.hudState.forceTouchShiftEnabled = enabled
            }
            .store(in: &cancellables)

        preferences.$showKeyLabels
            .receive(on: DispatchQueue.main)
            .sink { [weak self] show in
                self?.hudState.showKeyLabels = show
            }
            .store(in: &cancellables)

        preferences.$trackpadModelPreset
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.preferences.resetCustomHUDSize()
                self.hudController.customSizeOverride = nil
                if let info = self.resolvedInitialTrackpad() {
                    self.hudState.activeTrackpad = info
                    self.hudController.refreshPhysicalSize()
                }
            }
            .store(in: &cancellables)

        preferences.$selectedTrackpadID
            .receive(on: DispatchQueue.main)
            .sink { [weak self] id in
                guard let self else { return }
                self.pipeline.updateSelectedTrackpadID(id)
                if let info = self.resolvedInitialTrackpad() {
                    self.hudState.activeTrackpad = info
                    self.hudController.refreshPhysicalSize()
                }
            }
            .store(in: &cancellables)
    }

    private func syncPreferencesToPipeline() {
        pipeline.updateTriggerMode(preferences.launchTriggerMode)
        pipeline.updateCorner(preferences.activationCorner)
        pipeline.updateSplitProfile(preferences.splitZoneProfile)
        pipeline.updateSplitY(preferences.splitY)
        pipeline.updateAdaptiveSwipe(preferences.experimentalSwipeEnabled)
        pipeline.updateSwipeSensitivity(preferences.swipeSensitivity)
        pipeline.updateForceTouchShift(preferences.forceTouchShiftEnabled)
        pipeline.updateSelectedTrackpadID(preferences.selectedTrackpadID)

        hudState.launchTriggerMode = preferences.launchTriggerMode
        hudState.experimentalSwipeEnabled = preferences.experimentalSwipeEnabled
        hudState.forceTouchShiftEnabled = preferences.forceTouchShiftEnabled
        hudState.showKeyLabels = preferences.showKeyLabels

        let pocket = pipeline.pocketSize
        hudState.activationCorner = preferences.activationCorner
        hudState.cornerPocketWidth = pocket.width
        hudState.cornerPocketHeight = pocket.height
        hudState.splitZoneProfile = preferences.splitZoneProfile
        hudState.splitY = preferences.splitY

        actuatorEngine.isEnabled = (preferences.hapticProfile == .whisper)
        actuatorEngine.whisperActuationID = Int32(preferences.whisperActuationID)
    }

    private func bindSafetyHooks() {
        permissionsManager.onAccessibilityRevoked = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasActive = self.isKeyboardModeActive
                let permissionTitle = PermissionsManager.accessibilityPermissionTitle()
                self.emergencyResetToIdle(reason: "Accessibility отозван", notifyUser: false)
                self.toastHandler(
                    wasActive
                        ? "Доступ Accessibility («\(permissionTitle)») отключён — режим клавиатуры остановлен"
                        : "Доступ «\(permissionTitle)» отключён",
                    .warning
                )
            }
        }

        permissionsManager.onAccessibilityRestored = { [weak self] in
            Task { @MainActor [weak self] in
                let permissionTitle = PermissionsManager.accessibilityPermissionTitle()
                self?.toastHandler("Доступ «\(permissionTitle)» восстановлен", .success)
            }
        }

        eventTap.onEmergencyKillSwitch = { [weak self] in
            Task { @MainActor [weak self] in
                self?.emergencyResetToIdle(reason: "Kill-switch 5× Esc", notifyUser: true)
            }
        }

        eventTap.onTapDisabled = { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.emergencyResetToIdle(reason: "CGEventTap отключён системой", notifyUser: true)
            }
        }

        if let concretePermissions = permissionsManager as? PermissionsManager {
            concretePermissions.$isSecureEventInputEnabled
                .removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] secure in
                    guard let self, self.isKeyboardModeActive else { return }
                    self.hudState.statusBanner = secure ? "Secure Input" : nil
                }
                .store(in: &cancellables)
        }

        let pipelineForClicks = pipeline
        eventTap.onMouseStripLeftButtonChanged = { down in
            pipelineForClicks.setLeftButtonDown(down)
        }
        eventTap.onMouseStripRightClick = {
            pipelineForClicks.rightClick()
        }

        let wsCenter = NSWorkspace.shared.notificationCenter
        observerBag.add(
            center: wsCenter,
            token: wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.emergencyResetToIdle(reason: "Сон Mac")
                    self?.actuatorEngine.closeActuator()
                }
            }
        )
        observerBag.add(
            center: wsCenter,
            token: wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.emergencyResetToIdle(reason: "Выключение экрана")
                }
            }
        )
        observerBag.add(
            center: wsCenter,
            token: wsCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.emergencyResetToIdle(reason: "Смена сессии")
                }
            }
        )
        observerBag.add(
            center: wsCenter,
            token: wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleTrackpadReconnect(reason: "Пробуждение Mac")
                }
            }
        )
        observerBag.add(
            center: wsCenter,
            token: wsCenter.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.scheduleTrackpadReconnect(reason: "Возврат в сессию")
                }
            }
        )
        observerBag.add(
            center: wsCenter,
            token: wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.isKeyboardModeActive else { return }
                    self.eventTap.reassertCursorDisassociationIfSuppressing()
                }
            }
        )

        observerBag.add(
            center: NotificationCenter.default,
            token: NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.shutdown()
                }
            }
        )
    }

    private func resolvedInitialTrackpad() -> TrackpadDeviceInfo? {
        let selected = preferences.selectedTrackpadID
        let hardware: TrackpadDeviceInfo = {
            if selected != 0, let match = connectedTrackpads.first(where: { $0.deviceID == selected }) {
                return match
            }
            return connectedTrackpads.first(where: { $0.isBuiltIn }) ?? connectedTrackpads.first ?? .defaultBuiltIn
        }()
        return preferences.trackpadModelPreset.resolvedDeviceInfo(hardwareFallback: hardware)
    }

    internal func applyPipelineResult(_ result: TouchPipelineProcessor.ProcessedResult) {
        if let recorded = result.recordedGesture {
            isRecordingLaunchGesture = false
            preferences.launchTriggerMode = recorded.mode
            if let corner = recorded.corner {
                preferences.activationCorner = corner
            }
            actuatorEngine.trigger(.modeEntered)
        }

        if result.deviceID != 0,
           preferences.selectedTrackpadID == 0,
           preferences.trackpadModelPreset == .auto,
           hudState.activeTrackpad.deviceID != result.deviceID,
           let matched = connectedTrackpads.first(where: { $0.deviceID == result.deviceID }) {
            hudState.activeTrackpad = matched
            hudController.refreshPhysicalSize()
        }

        switch result.action {
        case .enteredKeyboard(let savedPoint):
            enterKeyboardMode(restoreCursorTo: savedPoint, reason: "Угловой жест")
        case .exitedKeyboard:
            exitKeyboardMode(reason: "Обратный угловой жест")
        case .none:
            break
        }

        for output in result.outputs {
            if case let .keyboardTap(x, y, pressure) = output {
                hudState.recordTap(x: x, y: y, pressure: pressure)
                actuatorEngine.trigger(.tapProbe)
            }
        }

        if hudState.fsmState != result.fsmState { hudState.fsmState = result.fsmState }
        if hudState.activeTouches != result.activeTouches { hudState.activeTouches = result.activeTouches }
        if hudState.fingerRoles != result.roles { hudState.fingerRoles = result.roles }
        if hudState.keyboardLanguage != result.language { hudState.keyboardLanguage = result.language }
        if hudState.keyboardLayer != result.layer { hudState.keyboardLayer = result.layer }
        if hudState.shiftState != result.shiftState { hudState.shiftState = result.shiftState }
        if hudState.candidates != result.candidates { hudState.candidates = result.candidates }
        if hudState.rawCurrentWord != result.rawCurrentWord { hudState.rawCurrentWord = result.rawCurrentWord }
        if hudState.highlightedKeyID != result.highlightedKeyID { hudState.highlightedKeyID = result.highlightedKeyID }
        if hudState.activeSwipePoints != result.activeSwipePoints { hudState.activeSwipePoints = result.activeSwipePoints }
        updateHUDVisibility()
    }

    internal func enterKeyboardMode(restoreCursorTo savedPoint: CGPoint?, reason: String) {
        permissionsManager.refreshPermissions()
        let permissionTitle = PermissionsManager.accessibilityPermissionTitle()
        guard permissionsManager.isAccessibilityGranted else {
            pipeline.forceResetToIdle()
            isKeyboardModeActive = false
            lastStatusMessage = "Нужен доступ!"
            lastError = "Разрешите «\(permissionTitle)» в Системных настройках для блокировки курсора."
            AppLogger.shared.logPipeline(stage: "enterKeyboard", code: "ax_denied", reason: reason)
            toastHandler("Нужен доступ «\(permissionTitle)» в Системных настройках", .warning)
            permissionsManager.requestAccessibility()
            updateHUDVisibility()
            return
        }

        do {
            if let savedPoint {
                eventTap.lockedCursorLocation = savedPoint
            } else {
                pipeline.syncCursorFromSystem()
            }
            if !eventTap.isInstalled {
                try eventTap.start()
            }
            eventTap.setSuppressing(true)
            pipeline.ensureKeyboardStateEntered()
            isKeyboardModeActive = true
            lastError = nil
            lastStatusMessage = "KEYBOARD активен (\(reason))"

            if permissionsManager.isSecureEventInputEnabled {
                hudState.statusBanner = "Secure Input"
                AppLogger.shared.logPipeline(stage: "enterKeyboard", code: "secure_input", reason: "active")
                toastHandler("Активен Secure Input — системный ввод в поля паролей ограничен macOS", .warning)
            } else {
                hudState.statusBanner = nil
            }

            if let savedPoint {
                pipeline.warpCursor(to: savedPoint)
            } else {
                pipeline.syncCursorFromSystem()
            }

            AppLogger.shared.logPipeline(stage: "enterKeyboard", action: "keyboard", reason: reason)
            actuatorEngine.trigger(.modeEntered)
            updateHUDVisibility()
        } catch {
            pipeline.forceResetToIdle()
            eventTap.setSuppressing(false)
            if eventTap.isInstalled {
                eventTap.stop()
            }
            isKeyboardModeActive = false
            hudState.statusBanner = nil
            lastError = error.localizedDescription
            lastStatusMessage = "Ошибка CGEventTap"
            AppLogger.shared.logPipeline(stage: "enterKeyboard", code: "event_tap_error", reason: AppLogger.sanitizedError(error))
            toastHandler("Ошибка запуска CGEventTap — проверьте «\(permissionTitle)»", .warning)
            updateHUDVisibility()
        }
    }

    internal func exitKeyboardMode(reason: String) {
        pipeline.releaseMouseButtonsIfNeeded()
        eventTap.setSuppressing(false)
        // Tear down the HID event tap in IDLE so macOS 27.3+ does not keep the
        // System & App Protection Override Live Activity indicator lit while idle.
        if eventTap.isInstalled {
            eventTap.stop()
        }
        pipeline.forceResetToIdle()
        if isKeyboardModeActive {
            actuatorEngine.trigger(.modeExited)
            AppLogger.shared.logPipeline(stage: "exitKeyboard", action: "idle", reason: reason)
        }
        isKeyboardModeActive = false
        lastStatusMessage = "IDLE (\(reason))"
        hudState.statusBanner = nil
        hudState.fsmState = .idle
        hudState.fingerRoles = [:]
        hudState.candidates = []
        hudState.rawCurrentWord = ""
        hudState.highlightedKeyID = nil
        hudState.activeSwipePoints = []
        updateHUDVisibility()
    }

    private func updateHUDVisibility() {
        let isArming: Bool
        switch hudState.fsmState {
        case .cornerArmed, .exitArmed:
            isArming = true
        case .idle, .keyboard:
            isArming = false
        }

        let shouldShow = isKeyboardModeActive || isArming || preferences.showDebugHUDAlways
        guard enableHUDWindow else { return }
        guard lastAppliedHUDVisibility != shouldShow else { return }
        lastAppliedHUDVisibility = shouldShow
        hudController.updateVisibility(shouldShow: shouldShow)
    }
}
