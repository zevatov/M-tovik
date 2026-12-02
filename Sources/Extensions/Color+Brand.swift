import SwiftUI

/// Brand palette following SingAR dark luxury neutrals, native macOS system accent
/// (`Color.accentColor`) for interactive controls/HUD zones, and emerald green
/// reserved exclusively for the M-tovik logo icon.
extension Color {
    // MARK: - Native System Accent

    /// Resolves dynamically to whatever accent color is selected in macOS System Settings.
    static let brandAccent = Color.accentColor

    // MARK: - Green Logo Identity (Logo Only)

    static let brandGreenStart = Color(red: 0.09, green: 0.68, blue: 0.36)
    static let brandGreenEnd = Color(red: 0.16, green: 0.84, blue: 0.48)

    // MARK: - SingAR Dark Luxury Neutrals

    static let brandStart = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let brandEnd = Color(red: 0.14, green: 0.14, blue: 0.18)

    static let brandCard = Color.primary.opacity(0.04)
    static let brandCardHover = Color.primary.opacity(0.08)
    static let brandBorder = Color.primary.opacity(0.08)

    // MARK: - Semantic Status Accents

    static let brandGreen = Color(red: 0.16, green: 0.78, blue: 0.44)
    static let brandViolet = Color(red: 0.72, green: 0.32, blue: 0.95)
    static let brandAmber = Color(red: 1.0, green: 0.68, blue: 0.20)
}

extension LinearGradient {
    static let brandGreenLogo = LinearGradient(
        colors: [.brandGreenStart, .brandGreenEnd],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
