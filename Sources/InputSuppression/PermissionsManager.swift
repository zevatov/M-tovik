import Foundation
import ApplicationServices
import AppKit
import Carbon.HIToolbox

/// Protocol seam around macOS Accessibility, Input Monitoring, and Carbon Secure Input APIs
/// so permission revocation, restoration, and password-field guards can be tested offline.
public protocol AccessibilityTrustProbing: AnyObject {
    func isProcessTrusted(prompt: Bool) -> Bool
    func isInputMonitoringGranted() -> Bool
    func isSecureEventInputEnabled() -> Bool
}

public final class LiveAccessibilityTrustProbe: AccessibilityTrustProbing {
    public init() {}

    public func isProcessTrusted(prompt: Bool) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: prompt] as CFDictionary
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

    public func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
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
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }
}
