import Foundation
import ServiceManagement

/// Protocol seam around `SMAppService.mainApp` so launch-at-login sync and error
/// rollback can be unit-tested offline without touching system login items.
public protocol LaunchAtLoginServicing {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

public struct MainAppLaunchService: LaunchAtLoginServicing {
    public init() {}

    public var status: SMAppService.Status {
        SMAppService.mainApp.status
    }

    public func register() throws {
        try SMAppService.mainApp.register()
    }

    public func unregister() throws {
        try SMAppService.mainApp.unregister()
    }
}

/// Manages the "Launch at Login" toggle via `SMAppService.mainApp`,
/// adapted from SingAR's `LaunchAtLoginManager` with authoritative system sync
/// and automatic rollback on failure.
@MainActor
public final class LaunchAtLoginManager: ObservableObject {
    public static let shared = LaunchAtLoginManager()

    @Published public private(set) var isEnabled: Bool

    private let service: LaunchAtLoginServicing

    public init(service: LaunchAtLoginServicing = MainAppLaunchService()) {
        self.service = service
        self.isEnabled = (service.status == .enabled)
    }

    /// Reflects the authoritative `SMAppService` state so the UI toggle never lies.
    public func syncFromSystem() {
        let systemEnabled = (service.status == .enabled)
        guard isEnabled != systemEnabled else { return }
        AppLogger.shared.log("🔄 launchAtLogin: UI flag \(isEnabled) -> SM status enabled=\(systemEnabled)")
        isEnabled = systemEnabled
    }

    /// Registers or unregisters login launch, rolling back and resyncing on failure.
    @discardableResult
    public func setEnabled(_ enabled: Bool) -> Bool {
        let previous = isEnabled
        isEnabled = enabled

        do {
            if enabled {
                try service.register()
            } else if service.status != .notRegistered {
                try service.unregister()
            }
            AppLogger.shared.log("✅ launchAtLogin: SMAppService \(enabled ? "register" : "unregister") ok")
            syncFromSystem()
            return true
        } catch {
            AppLogger.shared.log(
                "❌ launchAtLogin: SMAppService \(enabled ? "register" : "unregister") failed (\(AppLogger.sanitizedError(error))) — rolling back to \(previous)"
            )
            isEnabled = previous
            syncFromSystem()
            return false
        }
    }
}
