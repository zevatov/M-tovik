import SwiftUI

/// Brand palette following SingAR dark luxury neutrals, native macOS system accent
/// (`Color.accentColor`) for interactive controls/HUD zones, orange identity icon,
/// and emerald green ambient card/header highlights.
extension Color {
    // MARK: - Native System Accent

    /// Resolves dynamically to whatever accent color is selected in macOS System Settings.
    static let brandAccent = Color.accentColor

    // MARK: - Orange App Identity

    static let brandOrangeStart = Color(red: 1.0, green: 0.44, blue: 0.06)
    static let brandOrangeEnd = Color(red: 1.0, green: 0.62, blue: 0.14)
    static let brandOrange = Color(red: 1.0, green: 0.50, blue: 0.08)

    // MARK: - SingAR Dark Luxury Neutrals

    static let brandStart = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let brandEnd = Color(red: 0.14, green: 0.14, blue: 0.18)

    static let brandCard = Color.primary.opacity(0.04)
    static let brandCardHover = Color.primary.opacity(0.08)
    static let brandBorder = Color.primary.opacity(0.08)

    // MARK: - Semantic & Ambient Accents

    static let brandGreen = Color(red: 0.18, green: 0.80, blue: 0.48)
    static let brandGreenAmbient = Color(red: 0.14, green: 0.72, blue: 0.42)
    static let brandViolet = Color(red: 0.72, green: 0.32, blue: 0.95)
    static let brandAmber = Color(red: 1.0, green: 0.68, blue: 0.20)
}

extension LinearGradient {
    static let brandOrange = LinearGradient(
        colors: [.brandOrangeStart, .brandOrangeEnd],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    static let brandGreenAmbient = LinearGradient(
        colors: [
            Color.brandGreenAmbient.opacity(0.18),
            Color.brandGreen.opacity(0.06),
            Color.clear
        ],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
