import SwiftUI

/// Single-line informational toast styled after ReTypeR / SingAR (`hudWindow` glass
/// with M-tovik green success / system accent / amber warning badge).
public struct InfoToast: View {
    public enum Kind: Equatable, Sendable {
        case info
        case success
        case warning

        var symbolName: String {
            switch self {
            case .info: return "info"
            case .success: return "checkmark"
            case .warning: return "exclamationmark.triangle.fill"
            }
        }

        var tintColor: Color {
            switch self {
            case .info: return .brandAccent
            case .success: return .brandGreen
            case .warning: return .brandAmber
            }
        }
    }

    public let message: String
    public let kind: Kind

    public init(message: String, kind: Kind = .info) {
        self.message = message
        self.kind = kind
    }

    public var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(kind.tintColor.opacity(0.18))
                    .frame(width: 30, height: 30)
                Image(systemName: kind.symbolName)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(kind.tintColor)
            }

            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white)
                .lineLimit(2)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .frame(width: 340, height: 56)
        .background(
            ZStack {
                VisualEffectBackgroundView(material: .hudWindow, blendingMode: .behindWindow)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color(red: 0.08, green: 0.08, blue: 0.10).opacity(0.85))
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.white.opacity(0.12), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
