import SwiftUI

/// Brand palette following SingAR dark luxury carbon neutrals and ReTypeR's
/// signature fiery red accent family.
extension Color {
    // MARK: - Signature Brand Accents

    static let brandRedStart = Color(red: 1.0, green: 0.20, blue: 0.18)
    static let brandRedEnd = Color(red: 1.0, green: 0.46, blue: 0.28)
    static let brandAccent = Color(red: 1.0, green: 0.28, blue: 0.22)
    static let brandViolet = Color(red: 0.72, green: 0.32, blue: 0.95)

    // MARK: - SingAR Dark Luxury Neutrals

    static let brandStart = Color(red: 0.07, green: 0.07, blue: 0.09)
    static let brandEnd = Color(red: 0.14, green: 0.14, blue: 0.18)

    static let brandCard = Color.primary.opacity(0.04)
    static let brandCardHover = Color.primary.opacity(0.08)
    static let brandBorder = Color.primary.opacity(0.08)

    // MARK: - Semantic Status Accents

    static let brandGreen = Color(red: 0.20, green: 0.85, blue: 0.50)
    static let brandAmber = Color(red: 1.0, green: 0.68, blue: 0.20)
}

extension LinearGradient {
    static let brandRed = LinearGradient(
        colors: [.brandRedStart, .brandRedEnd],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}
