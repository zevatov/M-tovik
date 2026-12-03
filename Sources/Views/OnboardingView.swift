import SwiftUI
import AppKit

/// First-run onboarding styled in the SingAR / ReTypeR design language.
public struct OnboardingView: View {
    @ObservedObject private var permissions = PermissionsManager.shared

    public init() {}

    public var body: some View {
        VStack(spacing: 18) {
            VStack(spacing: 8) {
                ZStack {
                    Circle()
                        .fill(LinearGradient.brandGreenLogo)
                        .frame(width: 50, height: 50)
                        .shadow(color: Color.brandGreen.opacity(0.32), radius: 8, x: 0, y: 4)

                    Image(systemName: "hand.draw")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(.white)
                }

                Text("Добро пожаловать в M-tovik")
                    .font(.title3.bold())

                Text("Для изоляции курсора и печати без физической клавиатуры требуется разрешение:")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
            }

            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(permissions.isAccessibilityGranted ? Color.brandGreen.opacity(0.15) : Color.brandAmber.opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: "accessibility")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(permissions.isAccessibilityGranted ? Color.brandGreen : Color.brandAmber)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Универсальный доступ")
                        .font(.system(size: 12, weight: .semibold))
                    Text("Подавление системного курсора в режиме клавиатуры и прямой ввод Unicode.")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }

                Spacer()

                if permissions.isAccessibilityGranted {
                    Label("Готово", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(Color.brandGreen)
                } else {
                    Button("Разрешить") {
                        permissions.requestAccessibility()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.brandAccent)
                    .controlSize(.small)
                }
            }
            .padding(14)
            .background(Color.brandCard)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))

            HStack(spacing: 12) {
                if !permissions.isAccessibilityGranted {
                    Button("Проверить снова") {
                        permissions.refreshPermissions()
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    AppPreferences.shared.hasCompletedOnboarding = true
                    WindowManager.shared.closeOnboarding()
                } label: {
                    Text(permissions.isAccessibilityGranted ? "Начать использование" : "Закрыть")
                        .font(.system(size: 13, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.brandAccent)
                .controlSize(.large)
            }
        }
        .padding(20)
        .frame(width: 440, height: 290)
        .onAppear {
            permissions.refreshPermissions()
        }
    }
}
