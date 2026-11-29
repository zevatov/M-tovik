import SwiftUI
import AppKit

/// Compact menu-bar popover matching ReTypeR / SingAR layout and aesthetics.
public struct MenuBarView: View {
    @ObservedObject private var coordinator = AppCoordinator.shared
    @ObservedObject private var permissions = PermissionsManager.shared

    public init() {}

    private var statusDotColor: Color {
        if !permissions.isAccessibilityGranted {
            return Color.brandAmber
        }
        return coordinator.isKeyboardModeActive ? Color.brandGreen : Color.brandGreen.opacity(0.85)
    }

    private var statusSubtitle: String {
        if !permissions.isAccessibilityGranted {
            return "Требуются разрешения"
        }
        return coordinator.isKeyboardModeActive ? "KEYBOARD активен" : "Работает (IDLE)"
    }

    public var body: some View {
        VStack(spacing: 12) {
            // Header: Icon + Name + Version + Play/Stop & Power buttons
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Circle()
                            .fill(coordinator.isKeyboardModeActive ? Color.brandGreen.opacity(0.16) : Color.brandAccent.opacity(0.15))
                            .frame(width: 32, height: 32)
                        Image(systemName: coordinator.isKeyboardModeActive ? "keyboard.fill" : "hand.draw")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(coordinator.isKeyboardModeActive ? Color.brandGreen : Color.brandAccent)
                    }

                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 9, height: 9)
                        .overlay(
                            Circle()
                                .stroke(Color(red: 0.12, green: 0.12, blue: 0.15), lineWidth: 1.5)
                        )
                        .offset(x: 1, y: 1)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("M-tovik")
                            .font(.system(size: 14, weight: .bold))
                        Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")")
                            .font(.system(size: 10))
                            .foregroundColor(.secondary)
                    }
                    Text(statusSubtitle)
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        coordinator.toggleKeyboardModeManually()
                    } label: {
                        Image(systemName: coordinator.isKeyboardModeActive ? "stop.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(coordinator.isKeyboardModeActive ? Color.brandAmber : Color.brandGreen)
                            .frame(width: 26, height: 26)
                            .background(coordinator.isKeyboardModeActive ? Color.brandAmber.opacity(0.15) : Color.brandGreen.opacity(0.15))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(coordinator.isKeyboardModeActive ? "Выйти в IDLE" : "Включить клавиатуру")

                    Button {
                        coordinator.shutdown()
                        NSApplication.shared.terminate(nil)
                    } label: {
                        Image(systemName: "power")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Color.brandCard)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Выйти из M-tovik")
                }
            }

            Divider()

            // Compact Status & Language Card
            VStack(spacing: 8) {
                HStack {
                    Label("Язык", systemImage: "globe")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                    ForEach(KeyboardLanguage.allCases) { lang in
                        Button(lang.displayCode) {
                            coordinator.setKeyboardLanguage(lang)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .tint(coordinator.hudState.keyboardLanguage == lang ? Color.brandAccent : .secondary)
                    }
                }

                Divider()

                HStack {
                    Label("Трекпад", systemImage: "rectangle.and.hand.point.up.left")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(coordinator.hudState.activeTrackpad.formattedDimensions)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(.primary.opacity(0.85))
                }

                if !permissions.isAccessibilityGranted {
                    Divider()
                    HStack {
                        Label("Accessibility", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color.brandAmber)
                        Spacer()
                        Button("Выдать") {
                            permissions.requestAccessibility()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color.brandAccent)
                        .controlSize(.mini)
                    }
                }
            }
            .padding(10)
            .background(Color.brandCard)
            .cornerRadius(8)

            Divider()

            // Footer 50/50 actions matching ReTypeR
            HStack(spacing: 8) {
                Button {
                    coordinator.emergencyResetToIdle(reason: "Кнопка Menu Bar")
                } label: {
                    Label("Сброс (IDLE)", systemImage: "escape")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(coordinator.isKeyboardModeActive ? Color.brandAmber : .primary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .padding(6)
                .background(coordinator.isKeyboardModeActive ? Color.brandAmber.opacity(0.14) : Color.primary.opacity(0.04))
                .cornerRadius(6)

                Button {
                    DispatchQueue.main.async {
                        NSApp.sendAction(#selector(NSPopover.performClose(_:)), to: nil, from: nil)
                        WindowManager.shared.showSettings()
                    }
                } label: {
                    Label("Настройки", systemImage: "gearshape")
                        .font(.system(size: 11, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .padding(6)
                .background(Color.primary.opacity(0.04))
                .cornerRadius(6)
            }
        }
        .padding(14)
        .frame(width: 290)
        .onAppear {
            permissions.refreshPermissions()
        }
    }
}
