import XCTest
import ApplicationServices
import ServiceManagement
@testable import MTovik

private final class FakeLaunchService: LaunchAtLoginServicing {
    var status: SMAppService.Status
    var registerError: Error?
    var unregisterError: Error?
    var registerCalls = 0
    var unregisterCalls = 0

    init(status: SMAppService.Status = .notRegistered) {
        self.status = status
    }

    func register() throws {
        registerCalls += 1
        if let registerError { throw registerError }
        status = .enabled
    }

    func unregister() throws {
        unregisterCalls += 1
        if let unregisterError { throw unregisterError }
        status = .notRegistered
    }
}

private final class FakeTrustProbe: AccessibilityTrustProbing {
    var trusted = false
    var inputMonitoring = false
    var secureInput = false
    var promptCalls: [Bool] = []

    func isProcessTrusted(prompt: Bool) -> Bool {
        promptCalls.append(prompt)
        return trusted
    }

    func isInputMonitoringGranted() -> Bool {
        inputMonitoring
    }

    func isSecureEventInputEnabled() -> Bool {
        secureInput
    }
}

final class NativeAppServicesTests: XCTestCase {

    // MARK: - AppLogger (SingAR Stage 1 / Bugfix Regression parity)

    func testAppLoggerUsesTestDirectoryDuringTests() {
        XCTAssertTrue(AppLogger.isRunningTests)
        XCTAssertFalse(
            AppLogger.logFileURL.path.contains("/Library/Application Support/M-tovik/mtovik.log"),
            "Unit tests must never write to production mtovik.log"
        )
    }

    func testAppLoggerSanitizesURLsAndQuerySecrets() {
        let raw = "GET https://api.example.com/v1?key=secret123&token=abc failed"
        let sanitized = AppLogger.sanitize(raw)
        XCTAssertFalse(sanitized.contains("https://"))
        XCTAssertFalse(sanitized.contains("secret123"))
        XCTAssertTrue(AppLogger.isSafeForLog(sanitized))

        let queryOnly = "path?api_key=my_secret_key&ok=1"
        let sanitizedQuery = AppLogger.sanitize(queryOnly)
        XCTAssertFalse(sanitizedQuery.contains("my_secret_key"))
        XCTAssertTrue(sanitizedQuery.contains("<redacted>"))

        let err = NSError(domain: "com.mtovik.test", code: 42, userInfo: [NSLocalizedDescriptionKey: "https://leak.invalid"])
        XCTAssertEqual(AppLogger.sanitizedError(err), "com.mtovik.test(42)")
    }

    func testAppLoggerEnforcesOwnerOnlyPermissionsAndRotatesArchive() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("mtovik-log-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let logURL = dir.appendingPathComponent("test.log")
        let logger = AppLogger(logFileURL: logURL, logStartup: false, maxLogBytes: 160)

        let attrs = try FileManager.default.attributesOfItem(atPath: logURL.path)
        let posix = (attrs[.posixPermissions] as? NSNumber)?.intValue
        XCTAssertEqual(posix, 0o600, "Log file must be owner-only (0600)")

        for i in 0..<8 {
            logger.log("event-\(i)-abcdefghijklmnopqrstuvwxyz")
        }
        logger.flushForTesting()

        let archiveURL = dir.appendingPathComponent("test.log.1")
        XCTAssertTrue(FileManager.default.fileExists(atPath: archiveURL.path), "Rotated archive must be created")
        XCTAssertTrue(FileManager.default.fileExists(atPath: logURL.path), "Active log file must remain present")

        logger.log("post-rotation-marker")
        logger.flushForTesting()

        let contents = try String(contentsOf: logURL, encoding: .utf8)
        XCTAssertTrue(contents.contains("post-rotation-marker"))
    }

    // MARK: - LaunchAtLoginManager

    @MainActor
    func testLaunchAtLoginSyncAndRollbackOnError() {
        let service = FakeLaunchService(status: .notRegistered)
        let manager = LaunchAtLoginManager(service: service)
        XCTAssertFalse(manager.isEnabled)

        // Happy-path register
        XCTAssertTrue(manager.setEnabled(true))
        XCTAssertTrue(manager.isEnabled)
        XCTAssertEqual(service.registerCalls, 1)

        // External system change synced back cleanly
        service.status = .notRegistered
        manager.syncFromSystem()
        XCTAssertFalse(manager.isEnabled)

        // Register error rolls back toggle to false
        service.registerError = NSError(domain: "SMTest", code: 1)
        XCTAssertFalse(manager.setEnabled(true))
        XCTAssertFalse(manager.isEnabled)
        service.registerError = nil

        // Unregister error rolls back toggle to true
        service.status = .enabled
        manager.syncFromSystem()
        XCTAssertTrue(manager.isEnabled)
        service.unregisterError = NSError(domain: "SMTest", code: 2)
        XCTAssertFalse(manager.setEnabled(false))
        XCTAssertTrue(manager.isEnabled)
    }

    // MARK: - UpdateChecker

    @MainActor
    func testUpdateCheckerVersionComparisonAndParsing() {
        XCTAssertTrue(UpdateChecker.isVersion("1.0.2", newerThan: "1.0.1"))
        XCTAssertTrue(UpdateChecker.isVersion("1.10.0", newerThan: "1.2.0"))
        XCTAssertFalse(UpdateChecker.isVersion("1.0.1", newerThan: "1.0.1"))
        XCTAssertFalse(UpdateChecker.isVersion("1.0.0", newerThan: "1.0.1"))

        let newerJSON = #"{"tag_name":"v1.2.0","html_url":"https://github.com/zevatov/M-tovik/releases/tag/v1.2.0"}"#
            .data(using: .utf8)!
        let newerStatus = UpdateChecker.parseLatestReleaseStatus(from: newerJSON, currentVersion: "1.0.1")
        XCTAssertEqual(
            newerStatus,
            .updateAvailable(
                version: "1.2.0",
                url: URL(string: "https://github.com/zevatov/M-tovik/releases/tag/v1.2.0")!
            )
        )

        let sameJSON = #"{"tag_name":"v1.0.1","html_url":"https://github.com/zevatov/M-tovik/releases/tag/v1.0.1"}"#
            .data(using: .utf8)!
        XCTAssertEqual(UpdateChecker.parseLatestReleaseStatus(from: sameJSON, currentVersion: "1.0.1"), .upToDate)
    }

    @MainActor
    func testUpdateCheckerHandlesOfflineAndOpensExpectedURL() async {
        var openedURLs: [URL] = []
        let offlineChecker = UpdateChecker(
            dataLoader: { _ in throw URLError(.notConnectedToInternet) },
            currentVersionProvider: { "1.0.1" },
            urlOpener: { openedURLs.append($0) }
        )

        let offlineResult = await offlineChecker.performCheckNow()
        XCTAssertEqual(offlineResult, .upToDate)
        offlineChecker.openUpdateTarget()
        XCTAssertEqual(openedURLs.last, UpdateChecker.defaultFallbackURL)

        let releaseURL = URL(string: "https://github.com/zevatov/M-tovik/releases/tag/v1.1.0")!
        let onlineChecker = UpdateChecker(
            dataLoader: { request in
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: nil
                )!
                let payload = #"{"tag_name":"v1.1.0","html_url":"https://github.com/zevatov/M-tovik/releases/tag/v1.1.0"}"#
                    .data(using: .utf8)!
                return (payload, response)
            },
            currentVersionProvider: { "1.0.1" },
            urlOpener: { openedURLs.append($0) }
        )

        let onlineResult = await onlineChecker.performCheckNow()
        XCTAssertEqual(onlineResult, .updateAvailable(version: "1.1.0", url: releaseURL))
        onlineChecker.openUpdateTarget()
        XCTAssertEqual(openedURLs.last, releaseURL)
    }

    // MARK: - AppPreferences & StatisticsManager (Isolated UserDefaults)

    @MainActor
    func testAppPreferencesClampsRangesAndPersistsAcrossReload() {
        let suiteName = "mtovik-prefs-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(0.10, forKey: "mtovik.splitY")
        defaults.set(5.0, forKey: "mtovik.swipeSensitivity")
        defaults.set(99, forKey: "mtovik.whisperActuationID")

        let prefs = AppPreferences(defaults: defaults)
        XCTAssertEqual(prefs.splitY, 0.55, accuracy: 0.0001)
        XCTAssertEqual(prefs.swipeSensitivity, 1.0, accuracy: 0.0001)
        XCTAssertEqual(prefs.whisperActuationID, 16)
        XCTAssertFalse(prefs.hasCompletedOnboarding)

        prefs.customHUDWidth = 640
        prefs.customHUDHeight = 400
        prefs.hasCompletedOnboarding = true
        prefs.resetCustomHUDSize()

        let reloaded = AppPreferences(defaults: defaults)
        XCTAssertEqual(reloaded.customHUDWidth, 0)
        XCTAssertEqual(reloaded.customHUDHeight, 0)
        XCTAssertTrue(reloaded.hasCompletedOnboarding)
    }

    @MainActor
    func testStatisticsManagerIgnoresNegativeDeltasAndResetsCleanly() {
        let suiteName = "mtovik-stats-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let stats = StatisticsManager(defaults: defaults)
        stats.record(charactersDelta: 5, wordsDelta: 1, interactionsDelta: 1)
        stats.record(charactersDelta: -10, wordsDelta: -2, interactionsDelta: 0)

        XCTAssertEqual(stats.totalCharactersTyped, 5)
        XCTAssertEqual(stats.totalWordsTyped, 1)
        XCTAssertEqual(stats.totalInteractions, 1)

        stats.reset()
        XCTAssertEqual(stats.totalCharactersTyped, 0)
        XCTAssertEqual(stats.totalWordsTyped, 0)
        XCTAssertEqual(stats.totalInteractions, 0)
    }

    // MARK: - PermissionsManager (Fake Trust Probe)

    func testPermissionsManagerDetectsRevocationRestorationAndSecureInput() {
        let suiteName = "mtovik-perm-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let probe = FakeTrustProbe()
        probe.trusted = true
        probe.inputMonitoring = true
        probe.secureInput = false

        let manager = PermissionsManager(probe: probe, defaults: defaults, startMonitorTimer: false)
        var revokedCount = 0
        var restoredCount = 0
        manager.onAccessibilityRevoked = { revokedCount += 1 }
        manager.onAccessibilityRestored = { restoredCount += 1 }

        XCTAssertTrue(manager.isAccessibilityGranted)
        XCTAssertFalse(manager.isSecureEventInputEnabled)

        probe.trusted = false
        probe.secureInput = true
        manager.refreshPermissions()
        XCTAssertFalse(manager.isAccessibilityGranted)
        XCTAssertTrue(manager.isSecureEventInputEnabled)
        XCTAssertEqual(revokedCount, 1)
        XCTAssertEqual(restoredCount, 0)

        probe.trusted = true
        probe.secureInput = false
        manager.refreshPermissions()
        XCTAssertTrue(manager.isAccessibilityGranted)
        XCTAssertFalse(manager.isSecureEventInputEnabled)
        XCTAssertEqual(restoredCount, 1)
    }

    func testPermissionsManagerPromptsOnlyOnceBeforeSettingFlag() {
        let suiteName = "mtovik-perm-prompt-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let probe = FakeTrustProbe()
        let manager = PermissionsManager(probe: probe, defaults: defaults, startMonitorTimer: false)
        probe.promptCalls.removeAll()

        manager.requestAccessibility()
        XCTAssertEqual(probe.promptCalls, [true])
        XCTAssertTrue(defaults.bool(forKey: "MTovikHasPromptedAccessibility"))
    }

    func testPermissionsManagerAdaptsLabelsAndURLsForMacOS27_3() {
        let sequoia = OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)
        let tahoe = OperatingSystemVersion(majorVersion: 26, minorVersion: 4, patchVersion: 0)
        let macOS27_2 = OperatingSystemVersion(majorVersion: 27, minorVersion: 2, patchVersion: 1)
        let macOS27_3 = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 0)
        let macOS27_3_1 = OperatingSystemVersion(majorVersion: 27, minorVersion: 3, patchVersion: 1)
        let macOS28 = OperatingSystemVersion(majorVersion: 28, minorVersion: 0, patchVersion: 0)

        XCTAssertFalse(PermissionsManager.isSystemProtectionOverrideOS(version: sequoia))
        XCTAssertFalse(PermissionsManager.isSystemProtectionOverrideOS(version: tahoe))
        XCTAssertFalse(PermissionsManager.isSystemProtectionOverrideOS(version: macOS27_2))
        XCTAssertTrue(PermissionsManager.isSystemProtectionOverrideOS(version: macOS27_3))
        XCTAssertTrue(PermissionsManager.isSystemProtectionOverrideOS(version: macOS27_3_1))
        XCTAssertTrue(PermissionsManager.isSystemProtectionOverrideOS(version: macOS28))

        XCTAssertEqual(PermissionsManager.accessibilityPermissionTitle(for: sequoia), "Универсальный доступ")
        XCTAssertEqual(PermissionsManager.accessibilityShortLabel(for: sequoia), "Accessibility")

        XCTAssertEqual(
            PermissionsManager.accessibilityPermissionTitle(for: macOS27_3),
            "Обход защиты системы и приложений"
        )
        XCTAssertEqual(PermissionsManager.accessibilityShortLabel(for: macOS27_3), "Обход защиты")
        XCTAssertTrue(
            PermissionsManager.accessibilityGuidance(for: macOS27_3)
                .contains("Управление Mac и всеми приложениями")
        )

        XCTAssertEqual(
            PermissionsManager.accessibilitySettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        )
        XCTAssertEqual(
            PermissionsManager.inputMonitoringSettingsURL.absoluteString,
            "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent"
        )
    }

    func testLiveAccessibilityTrustProbeBuildsOptionsForCurrentOS() {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue()

        let baseOptions = LiveAccessibilityTrustProbe.trustedCheckOptions(
            prompt: false,
            includeAllAppsTarget: false
        )
        XCTAssertEqual(baseOptions.count, 1)
        XCTAssertEqual(baseOptions[promptKey] as? Bool, false)

        let liveOptions = LiveAccessibilityTrustProbe.trustedCheckOptions(prompt: true)
        XCTAssertEqual(liveOptions[promptKey] as? Bool, true)
        if PermissionsManager.isSystemProtectionOverrideOS() {
            XCTAssertEqual(
                liveOptions.count,
                2,
                "On macOS 27.3+, AXIsProcessTrustedWithOptions must include kAXTrustedCheckOptionTargetBundleIdentifier = kAXTrustedCheckTargetAllApplications"
            )
        } else {
            XCTAssertEqual(liveOptions.count, 1)
        }
    }

    @MainActor
    func testHUDPanelsStayNonActivatingAndVisibleOnDeactivate() {
        let state = HUDState()
        let controller = HUDPanelController(hudState: state)
        controller.show()
        defer { controller.hide() }

        let panels = controller.managedPanels
        XCTAssertEqual(panels.count, 3)
        for panel in panels {
            XCTAssertFalse(panel.canBecomeKey, "HUD panels must never steal key focus")
            XCTAssertFalse(panel.canBecomeMain, "HUD panels must never become main window")
            XCTAssertFalse(panel.hidesOnDeactivate, "HUD panels must stay visible when returning focus to the user's app")
            XCTAssertTrue(panel.isFloatingPanel)
        }
    }
}
