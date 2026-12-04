import Foundation

/// Single source of truth for the application semantic version.
/// Verified against `project.yml` (`MARKETING_VERSION`) in CI and `build_dmg.sh --dry-run`.
public enum AppVersion {
    public static let current = "1.0.3"

    public static var displayVersion: String {
        if let bundleVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
           !bundleVersion.isEmpty,
           !bundleVersion.contains("$(") {
            return bundleVersion
        }
        return current
    }
}
