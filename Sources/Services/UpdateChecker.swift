import Foundation
import AppKit

/// Minimalist GitHub Releases update checker matching ReTypeR and SingAR:
/// performs one quiet GET on Settings open, shows a badge if a newer tag exists,
/// and degrades silently to `.upToDate` when offline or private.
@MainActor
public final class UpdateChecker: ObservableObject {
    public static let shared = UpdateChecker()

    public enum Status: Equatable, Sendable {
        case idle
        case checking
        case upToDate
        case updateAvailable(version: String, url: URL)
    }

    public typealias DataLoader = @Sendable (URLRequest) async throws -> (Data, URLResponse)

    @Published public private(set) var status: Status = .idle

    nonisolated public static let defaultReleaseAPIURL = URL(string: "https://api.github.com/repos/zevatov/M-tovik/releases/latest")!
    nonisolated public static let defaultFallbackURL = URL(string: "https://t.me/vostr_dev")!

    private let releaseAPIURL: URL
    private let fallbackURL: URL
    private let dataLoader: DataLoader
    private let currentVersionProvider: () -> String
    private let urlOpener: (URL) -> Void

    public init(
        releaseAPIURL: URL = UpdateChecker.defaultReleaseAPIURL,
        fallbackURL: URL = UpdateChecker.defaultFallbackURL,
        dataLoader: @escaping DataLoader = { request in
            try await URLSession.shared.data(for: request)
        },
        currentVersionProvider: @escaping () -> String = { AppVersion.displayVersion },
        urlOpener: @escaping (URL) -> Void = { url in
            NSWorkspace.shared.open(url)
        }
    ) {
        self.releaseAPIURL = releaseAPIURL
        self.fallbackURL = fallbackURL
        self.dataLoader = dataLoader
        self.currentVersionProvider = currentVersionProvider
        self.urlOpener = urlOpener
    }

    public func checkForUpdates() {
        guard status != .checking else { return }
        status = .checking

        let apiURL = releaseAPIURL
        let loader = dataLoader
        let currentVersion = currentVersionProvider()

        Task { @MainActor in
            let resolved = await Self.fetchStatus(
                apiURL: apiURL,
                currentVersion: currentVersion,
                dataLoader: loader
            )
            self.status = resolved
        }
    }

    /// Async variant useful for deterministic unit testing.
    @discardableResult
    public func performCheckNow() async -> Status {
        guard status != .checking else { return status }
        status = .checking
        let resolved = await Self.fetchStatus(
            apiURL: releaseAPIURL,
            currentVersion: currentVersionProvider(),
            dataLoader: dataLoader
        )
        status = resolved
        return resolved
    }

    public func openUpdateTarget() {
        if case .updateAvailable(_, let url) = status {
            urlOpener(url)
        } else {
            urlOpener(fallbackURL)
        }
    }

    // MARK: - Pure Helpers

    private static func fetchStatus(
        apiURL: URL,
        currentVersion: String,
        dataLoader: DataLoader
    ) async -> Status {
        do {
            var request = URLRequest(url: apiURL)
            request.timeoutInterval = 5.0
            request.setValue("application/vnd.github.v3+json", forHTTPHeaderField: "Accept")

            let (data, response) = try await dataLoader(request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                return .upToDate
            }
            return parseLatestReleaseStatus(from: data, currentVersion: currentVersion)
        } catch {
            return .upToDate
        }
    }

    public static func parseLatestReleaseStatus(from data: Data, currentVersion: String) -> Status {
        struct GitHubRelease: Decodable {
            let tag_name: String
            let html_url: String
        }

        guard let release = try? JSONDecoder().decode(GitHubRelease.self, from: data) else {
            return .upToDate
        }
        let latestVersion = release.tag_name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard !latestVersion.isEmpty,
              isVersion(latestVersion, newerThan: currentVersion),
              let url = URL(string: release.html_url) else {
            return .upToDate
        }
        return .updateAvailable(version: latestVersion, url: url)
    }

    public static func isVersion(_ v1: String, newerThan v2: String) -> Bool {
        v1.compare(v2, options: .numeric) == .orderedDescending
    }
}
