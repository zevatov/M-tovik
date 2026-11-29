import Foundation
import ApplicationServices
import AppKit

/// Monitors Accessibility & Input Monitoring permissions.
/// Adapted from ReTypeR's `PermissionsManager`: checks `AXIsProcessTrustedWithOptions`
/// and polls every 3 seconds after first confirmation so permission revocation
/// immediately disarms `GuardedEventTap` and returns the trackpad to normal mode.
public final class PermissionsManager: ObservableObject {
    public static let shared = PermissionsManager()

    @Published public private(set) var isAccessibilityGranted: Bool = false
    @Published public private(set) var isInputMonitoringGranted: Bool = false

    /// Called on the main actor when Accessibility transitions from granted -> revoked.
    public var onAccessibilityRevoked: (() -> Void)?

    private var accessibilityMonitorTimer: Timer?
    private let promptKey = "MTovikHasPromptedAccessibility"

    public init() {
        refreshPermissions()
    }

    deinit {
        accessibilityMonitorTimer?.invalidate()
    }

    public func refreshPermissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: false] as CFDictionary
        let axGranted = AXIsProcessTrustedWithOptions(options)
        let inputGranted = CGPreflightListenEventAccess()

        if isAccessibilityGranted != axGranted {
            isAccessibilityGranted = axGranted
        }
        if isInputMonitoringGranted != inputGranted {
            isInputMonitoringGranted = inputGranted
        }

        updateAccessibilityMonitor()
    }

    private func updateAccessibilityMonitor() {
        guard isAccessibilityGranted else { return }
        guard accessibilityMonitorTimer == nil else { return }

        let timer = Timer(timeInterval: 3.0, repeats: true) { [weak self] _ in
            self?.pollAccessibilityTrust()
        }
        RunLoop.main.add(timer, forMode: .common)
        accessibilityMonitorTimer = timer
    }

    private func pollAccessibilityTrust() {
        let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: false] as CFDictionary
        let granted = AXIsProcessTrustedWithOptions(options)
        let inputGranted = CGPreflightListenEventAccess()

        if inputGranted != isInputMonitoringGranted {
            isInputMonitoringGranted = inputGranted
        }

        guard granted != isAccessibilityGranted else { return }
        isAccessibilityGranted = granted

        if !granted {
            NSLog("[PermissionsManager] Accessibility revoked at runtime — triggering emergency disarm.")
            onAccessibilityRevoked?()
        }
    }

    public func requestAccessibility() {
        let hasPrompted = UserDefaults.standard.bool(forKey: promptKey)
        if !hasPrompted {
            let options = [kAXTrustedCheckOptionPrompt.takeRetainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)
            UserDefaults.standard.set(true, forKey: promptKey)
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
