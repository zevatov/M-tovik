import Foundation
import ApplicationServices
import AppKit
import Carbon.HIToolbox
import Darwin

/// Protocol seam around macOS Accessibility, Input Monitoring, and Carbon Secure Input APIs
/// so permission revocation, restoration, and password-field guards can be tested offline.
public protocol AccessibilityTrustProbing: AnyObject {
    func isProcessTrusted(prompt: Bool) -> Bool
    func isInputMonitoringGranted() -> Bool
    func isSecureEventInputEnabled() -> Bool
}

public final class LiveAccessibilityTrustProbe: AccessibilityTrustProbing {
    public init() {}

    /// On macOS 27.3+, Apple split Accessibility into per-app vs global "System & App Protection Override".
    /// Dynamically resolve the SDK 27.3 `CFStringRef` constants so builds succeed on both Xcode 16 (macOS 15 CI)
    /// and Xcode 27.3 while checking/requesting full all-applications trust at runtime on macOS 27.3+.
    private static let allApplicationsTargetOption: (key: CFString, value: CFString)? = {
        guard PermissionsManager.isSystemProtectionOverrideOS() else { return nil }
        guard let key = loadHIServicesCFStringConstant("kAXTrustedCheckOptionTargetBundleIdentifier"),
              let value = loadHIServicesCFStringConstant("kAXTrustedCheckTargetAllApplications") else {
            return nil
        }
        return (key, value)
    }()

    private static func loadHIServicesCFStringConstant(_ symbolName: String) -> CFString? {
        let candidatePaths = [
            "/System/Library/Frameworks/ApplicationServices.framework/Versions/A/Frameworks/HIServices.framework/HIServices",
            "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        ]
        for path in candidatePaths {
            guard let handle = dlopen(path, RTLD_LAZY | RTLD_NOLOAD) ?? dlopen(path, RTLD_LAZY) else {
                continue
            }
            defer { dlclose(handle) }
            if let sym = dlsym(handle, symbolName) {
                return sym.assumingMemoryBound(to: Unmanaged<CFString>?.self).pointee?.takeUnretainedValue()
            }
        }
        if let mainHandle = dlopen(nil, RTLD_LAZY) {
            defer { dlclose(mainHandle) }
            if let sym = dlsym(mainHandle, symbolName) {
                return sym.assumingMemoryBound(to: Unmanaged<CFString>?.self).pointee?.takeUnretainedValue()
            }
        }
        return nil
    }

    internal static func trustedCheckOptions(
        prompt: Bool,
        includeAllAppsTarget: Bool = PermissionsManager.isSystemProtectionOverrideOS()
    ) -> [CFString: Any] {
        var options: [CFString: Any] = [
            kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt
        ]
        if includeAllAppsTarget, let allApps = allApplicationsTargetOption {
            options[allApps.key] = allApps.value
        }
        return options
    }

    public func isProcessTrusted(prompt: Bool) -> Bool {
        let options = Self.trustedCheckOptions(prompt: prompt) as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    public func isInputMonitoringGranted() -> Bool {
        CGPreflightListenEventAccess()
    }

    public func isSecureEventInputEnabled() -> Bool {
        IsSecureEventInputEnabled()
    }
}

public protocol PermissionsChecking: AnyObject {
    var isAccessibilityGranted: Bool { get }
    var isInputMonitoringGranted: Bool { get }
    var isSecureEventInputEnabled: Bool { get }
    var onAccessibilityRevoked: (() -> Void)? { get set }
    var onAccessibilityRestored: (() -> Void)? { get set }
    func refreshPermissions()
    func requestAccessibility()
}

/// Monitors Accessibility, Input Monitoring, and macOS Secure Event Input state.
/// Adapted from ReTypeR's `PermissionsManager` and SingAR's `DictationFocusTarget`:
/// polls every 3 seconds after first confirmation so permission revocation
/// immediately disarms `GuardedEventTap` and restores the cursor.
public final class PermissionsManager: ObservableObject, PermissionsChecking {
    public static let shared = PermissionsManager()

    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isInputMonitoringGranted: Bool = false
    @Published public private(set) var isSecureEventInputEnabled: Bool = false

    /// Called when Accessibility transitions from granted -> revoked.
    public var onAccessibilityRevoked: (() -> Void)?
    /// Called when Accessibility transitions from revoked -> granted after startup.
    public var onAccessibilityRestored: (() -> Void)?

    private let probe: AccessibilityTrustProbing
    private let defaults: UserDefaults
    private var accessibilityMonitorTimer: Timer?
    private let promptKey = "MTovikHasPromptedAccessibility"

    public init(
        probe: AccessibilityTrustProbing = LiveAccessibilityTrustProbe(),
        defaults: UserDefaults = .standard,
        startMonitorTimer: Bool = true
    ) {
        self.probe = probe
        self.defaults = defaults
        let axGranted = probe.isProcessTrusted(prompt: false)
        self.isAccessibilityGranted = axGranted
        self.isInputMonitoringGranted = probe.isInputMonitoringGranted()
        self.isSecureEventInputEnabled = probe.isSecureEventInputEnabled()
        if startMonitorTimer {
            updateAccessibilityMonitor()
        }
    }

    deinit {
        accessibilityMonitorTimer?.invalidate()
    }

    public func refreshPermissions() {
        let axGranted = probe.isProcessTrusted(prompt: false)
        let inputGranted = probe.isInputMonitoringGranted()
        let secureInput = probe.isSecureEventInputEnabled()

        if isInputMonitoringGranted != inputGranted {
            isInputMonitoringGranted = inputGranted
        }
        if isSecureEventInputEnabled != secureInput {
            isSecureEventInputEnabled = secureInput
        }

        if axGranted != isAccessibilityGranted {
            isAccessibilityGranted = axGranted
            if axGranted {
                AppLogger.shared.log("✅ Accessibility permission granted/restored at runtime")
                onAccessibilityRestored?()
            } else {
                AppLogger.shared.log("⚠️ Accessibility revoked at runtime — triggering emergency disarm")
                onAccessibilityRevoked?()
            }
        }

        updateAccessibilityMonitor()
    }

    private func updateAccessibilityMonitor() {
        guard isAccessibilityGranted else { return }
        guard accessibilityMonitorTimer == nil else { return }

        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.refreshPermissions()
        }
        RunLoop.main.add(timer, forMode: .common)
        accessibilityMonitorTimer = timer
    }

    public func requestAccessibility() {
        let hasPrompted = defaults.bool(forKey: promptKey)
        if !hasPrompted {
            _ = probe.isProcessTrusted(prompt: true)
            defaults.set(true, forKey: promptKey)
        } else {
            openAccessibilitySettings()
        }
    }

    public static let accessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
    )!
    public static let legacyAccessibilitySettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    )!
    public static let inputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_ListenEvent"
    )!
    public static let legacyInputMonitoringSettingsURL = URL(
        string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
    )!

    /// True on macOS 27.3+, where global UI/event control moved from "Accessibility"
    /// to "System & App Protection Override" («Обход защиты системы и приложений»).
    public static func isSystemProtectionOverrideOS(
        version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> Bool {
        if version.majorVersion > 27 { return true }
        return version.majorVersion == 27 && version.minorVersion >= 3
    }

    public static func accessibilityPermissionTitle(
        for version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> String {
        isSystemProtectionOverrideOS(version: version)
            ? "Обход защиты системы и приложений"
            : "Универсальный доступ"
    }

    public static func accessibilityShortLabel(
        for version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> String {
        isSystemProtectionOverrideOS(version: version)
            ? "Обход защиты"
            : "Accessibility"
    }

    public static func accessibilityGuidance(
        for version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion
    ) -> String {
        isSystemProtectionOverrideOS(version: version)
            ? "Включите «Управление Mac и всеми приложениями» для подавления курсора и прямого ввода Unicode."
            : "Подавление системного курсора в режиме клавиатуры и прямой ввод Unicode."
    }

    public func openAccessibilitySettings() {
        if !NSWorkspace.shared.open(Self.accessibilitySettingsURL) {
            NSWorkspace.shared.open(Self.legacyAccessibilitySettingsURL)
        }
    }

    public func requestInputMonitoring() {
        let granted = CGRequestListenEventAccess()
        isInputMonitoringGranted = granted
        if !granted {
            openInputMonitoringSettings()
        }
    }

    public func openInputMonitoringSettings() {
        if !NSWorkspace.shared.open(Self.inputMonitoringSettingsURL) {
            NSWorkspace.shared.open(Self.legacyInputMonitoringSettingsURL)
        }
    }
}
