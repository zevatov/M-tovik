import SwiftUI
import AppKit

/// Compact menu-bar popover styled cleanly in ReTypeR / SingAR stock layout,
/// with green strictly on the app logo and native macOS system accent controls.
public struct MenuBarView: View {
    @ObservedObject private var coordinator = AppCoordinator.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var prefs = AppPreferences.shared
    private let onClosePopoverAndRestoreFocus: (() -> Void)?

    public init(onClosePopoverAndRestoreFocus: (() -> Void)? = nil) {
        self.onClosePopoverAndRestoreFocus = onClosePopoverAndRestoreFocus
    }

    private func toggleKeyboardFromMenu() {
        let entering = !coordinator.isKeyboardModeActive
        if entering {
            onClosePopoverAndRestoreFocus?()
        }
        coordinator.toggleKeyboardModeManually()
    }

    private var statusDotColor: Color {
        if !permissions.isAccessibilityGranted {
            return Color.brandAmber
        }
        return coordinator.isKeyboardModeActive ? Color.brandGreen : Color.secondary
    }

    private var statusSubtitle: String {
        if !permissions.isAccessibilityGranted {
            return "Требуются разрешения"
        }
        return coordinator.isKeyboardModeActive ? "KEYBOARD активен" : "Работает (IDLE)"
    }

    private var launchGestureLabel: String {
        switch prefs.launchTriggerMode {
        case .fourFingerTap:
            return "Тап 4 пальцами"
        case .cornerArc:
            return "Угол: \(prefs.activationCorner.shortName)"
        }
    }

    private var mouseAreaPercentBinding: Binding<Double> {
        Binding(
            get: { (1.0 - prefs.splitY) * 100.0 },
            set: { newPct in
                if !prefs.splitZoneProfile.usesTopStrip {
                    prefs.splitZoneProfile = .hybrid
                }
                let roundedPct = min(max(newPct.rounded(), 15.0), 42.0)
                prefs.splitY = 1.0 - (roundedPct / 100.0)
            }
        )
    }

    public var body: some View {
        VStack(spacing: 12) {
            // Header: Green logo with status dot + App name + Play/Stop & Power buttons
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Circle()
                            .fill(LinearGradient.brandGreenLogo)
                            .frame(width: 32, height: 32)
                        Image(systemName: "hand.draw")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(.white)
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
                        Text("v\(AppVersion.displayVersion)")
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
                        toggleKeyboardFromMenu()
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

            // Main quick controls card
            VStack(spacing: 9) {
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
                        .tint(coordinator.hudState.keyboardLanguage == lang ? Color.accentColor : .secondary)
                    }
                }

                Divider()

                HStack {
                    Label("Запуск", systemImage: "hand.point.up.left")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()

                    Menu {
                        ForEach(ActivationCorner.allCases) { corner in
                            Button("Угол: \(corner.displayName)") {
                                prefs.launchTriggerMode = .cornerArc
                                prefs.activationCorner = corner
                            }
                        }
                        Divider()
                        Button("Тап 4 пальцами") {
                            prefs.launchTriggerMode = .fourFingerTap
                        }
                    } label: {
                        Text(launchGestureLabel)
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Color.primary.opacity(0.06))
                            .cornerRadius(5)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                Divider()

                HStack(spacing: 8) {
                    Label("Мышь", systemImage: "computermouse")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Slider(value: mouseAreaPercentBinding, in: 15...42)
                        .controlSize(.small)
                    Text(String(format: "%.0f%%", (1.0 - prefs.splitY) * 100.0))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.accentColor)
                        .frame(width: 34, alignment: .trailing)
                }

                Divider()

                VStack(spacing: 6) {
                    Toggle("Режим жестов (Свайп)", isOn: $prefs.experimentalSwipeEnabled)
                        .font(.system(size: 12))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    HStack(spacing: 8) {
                        Text("Сила")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Slider(value: $prefs.swipeSensitivity, in: 0.2...1.0)
                            .controlSize(.small)
                            .disabled(!prefs.experimentalSwipeEnabled)
                        Text(String(format: "%.0f%%", prefs.swipeSensitivity * 100.0))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(prefs.experimentalSwipeEnabled ? Color.accentColor : .secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }

                if !permissions.isAccessibilityGranted {
                    Divider()
                    HStack {
                        Label(PermissionsManager.accessibilityShortLabel(), systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color.brandAmber)
                        Spacer()
                        Button("Выдать") {
                            permissions.requestAccessibility()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                }
            }
            .padding(10)
            .background(Color.brandCard)
            .cornerRadius(8)

            Divider()

            // Footer 50/50 actions
            HStack(spacing: 8) {
                Button {
                    toggleKeyboardFromMenu()
                } label: {
                    Label(coordinator.isKeyboardModeActive ? "Скрыть HUD" : "Клавиатура", systemImage: "keyboard")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(coordinator.isKeyboardModeActive ? Color.accentColor : .primary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .padding(6)
                .background(coordinator.isKeyboardModeActive ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.04))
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
        .frame(width: 300)
        .onAppear {
            permissions.refreshPermissions()
        }
    }
}
