import SwiftUI
import AppKit

/// Compact menu-bar popover styled in SingAR / ReTypeR layout with emerald green
/// ambient accents, orange app icon, and native macOS system accent controls.
public struct MenuBarView: View {
    @ObservedObject private var coordinator = AppCoordinator.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var prefs = AppPreferences.shared

    public init() {}

    private var statusDotColor: Color {
        if !permissions.isAccessibilityGranted {
            return Color.brandAmber
        }
        return coordinator.isKeyboardModeActive ? Color.brandGreen : Color.brandGreen.opacity(0.75)
    }

    private var statusSubtitle: String {
        if !permissions.isAccessibilityGranted {
            return "Требуются разрешения"
        }
        return coordinator.isKeyboardModeActive ? "KEYBOARD активен" : "Работает (IDLE)"
    }

    private var launchGestureLabel: String {
        if coordinator.isRecordingLaunchGesture {
            return "Коснитесь угла / 4 пальца…"
        }
        switch prefs.launchTriggerMode {
        case .fourFingerTap:
            return "4 пальца"
        case .cornerArc:
            return prefs.activationCorner.shortName
        }
    }

    private var mouseAreaPercentBinding: Binding<Double> {
        Binding(
            get: { (1.0 - prefs.splitY) * 100.0 },
            set: { newPct in
                if !prefs.splitZoneProfile.usesTopStrip {
                    prefs.splitZoneProfile = .hybrid
                }
                let clampedPct = min(max(newPct, 15.0), 42.0)
                prefs.splitY = 1.0 - (clampedPct / 100.0)
            }
        )
    }

    public var body: some View {
        VStack(spacing: 11) {
            // Header with subtle green ambient card, orange app icon, Play/Stop & Power buttons
            HStack(spacing: 10) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(LinearGradient.brandOrange)
                            .frame(width: 32, height: 32)
                            .shadow(color: Color.brandOrange.opacity(0.32), radius: 4, x: 0, y: 2)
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
                        .offset(x: 2, y: 2)
                }

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 4) {
                        Text("M-tovik")
                            .font(.system(size: 14, weight: .bold))
                        Text("v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.1")")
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
                            .background(coordinator.isKeyboardModeActive ? Color.brandAmber.opacity(0.15) : Color.brandGreen.opacity(0.16))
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
            .padding(8)
            .background(LinearGradient.brandGreenAmbient)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.brandGreen.opacity(0.22), lineWidth: 1)
            )

            // Main quick controls card
            VStack(spacing: 9) {
                // Language selector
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

                // Launch Gesture configuration
                HStack(spacing: 6) {
                    Label("Жест запуска", systemImage: "hand.point.up.left")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                    Spacer()

                    Menu {
                        ForEach(ActivationCorner.allCases) { corner in
                            Button("Угол: \(corner.displayName)") {
                                coordinator.cancelLaunchGestureRecording()
                                prefs.launchTriggerMode = .cornerArc
                                prefs.activationCorner = corner
                            }
                        }
                        Divider()
                        Button("Тап 4 пальцами") {
                            coordinator.cancelLaunchGestureRecording()
                            prefs.launchTriggerMode = .fourFingerTap
                        }
                    } label: {
                        Text(launchGestureLabel)
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    Button(coordinator.isRecordingLaunchGesture ? "Отмена" : "Задать") {
                        if coordinator.isRecordingLaunchGesture {
                            coordinator.cancelLaunchGestureRecording()
                        } else {
                            coordinator.beginLaunchGestureRecording()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(coordinator.isRecordingLaunchGesture ? Color.brandAmber : Color.accentColor)
                }

                Divider()

                // Mouse strip area size slider
                VStack(spacing: 4) {
                    HStack {
                        Label("Область мыши", systemImage: "computermouse")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%.0f%%", (1.0 - prefs.splitY) * 100.0))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color.accentColor)
                    }
                    Slider(value: mouseAreaPercentBinding, in: 15...42, step: 1)
                        .controlSize(.small)
                }

                Divider()

                // Gesture typing mode (on/off + strength)
                VStack(spacing: 5) {
                    Toggle("Режим жестов (Свайп)", isOn: $prefs.experimentalSwipeEnabled)
                        .font(.system(size: 12))
                        .toggleStyle(.switch)
                        .controlSize(.mini)

                    HStack(spacing: 8) {
                        Text("Сила")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Slider(value: $prefs.swipeSensitivity, in: 0.2...1.0, step: 0.05)
                            .controlSize(.small)
                            .disabled(!prefs.experimentalSwipeEnabled)
                        Text(String(format: "%.0f%%", prefs.swipeSensitivity * 100.0))
                            .font(.system(size: 10, weight: .medium, design: .monospaced))
                            .foregroundColor(prefs.experimentalSwipeEnabled ? Color.accentColor : .secondary)
                            .frame(width: 32, alignment: .trailing)
                    }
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
                        .controlSize(.mini)
                    }
                }
            }
            .padding(10)
            .background(Color.brandCard)
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.brandBorder, lineWidth: 1))

            // Footer 50/50 actions (Reassigned from Reset -> Toggle Keyboard HUD + Settings)
            HStack(spacing: 8) {
                Button {
                    coordinator.toggleKeyboardModeManually()
                } label: {
                    Label(coordinator.isKeyboardModeActive ? "Скрыть HUD" : "Клавиатура", systemImage: "keyboard")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(coordinator.isKeyboardModeActive ? Color.accentColor : .primary)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .padding(7)
                .background(coordinator.isKeyboardModeActive ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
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
                .padding(7)
                .background(Color.primary.opacity(0.05))
                .cornerRadius(6)
            }
        }
        .padding(14)
        .frame(width: 300)
        .background(LinearGradient.brandGreenAmbient.opacity(0.45))
        .onAppear {
            permissions.refreshPermissions()
        }
    }
}
