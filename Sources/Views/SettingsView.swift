import SwiftUI
import AppKit

/// Clean release Settings window styled in the SingAR / ReTypeR design system.
public struct SettingsView: View {
    @ObservedObject private var coordinator = AppCoordinator.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var prefs = AppPreferences.shared

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBanner

                if !permissions.isAccessibilityGranted {
                    permissionsAlertCard
                }

                gestureAndZoneCard
                hardwareAndHapticCard
                experimentalCard
                safetyFooterCard
            }
            .padding(20)
        }
        .frame(width: 520, height: 600)
        .onAppear {
            permissions.refreshPermissions()
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(LinearGradient.brandRed)
                    .frame(width: 44, height: 44)
                    .shadow(color: Color.brandAccent.opacity(0.3), radius: 6, x: 0, y: 3)
                Image(systemName: "hand.draw")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("M-tovik")
                    .font(.system(size: 18, weight: .bold))
                Text("Бесшумная виртуальная клавиатура на трекпаде • v\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")")
                    .font(.system(size: 11))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Link(destination: URL(string: "https://github.com/zevatov/M-tovik")!) {
                HStack(spacing: 4) {
                    Image(systemName: "curlybraces")
                        .font(.system(size: 11))
                    Text("GitHub")
                        .font(.system(size: 11, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06))
                .cornerRadius(6)
            }
            .buttonStyle(.plain)
        }
    }

    private var permissionsAlertCard: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(Color.brandAmber)
            VStack(alignment: .leading, spacing: 2) {
                Text("Требуется Универсальный доступ (Accessibility)")
                    .font(.system(size: 12, weight: .semibold))
                Text("Без него M-tovik не сможет заморозить курсор при вводе с трекпада.")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Выдать") {
                permissions.requestAccessibility()
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.brandAccent)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.brandCard)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.brandAmber.opacity(0.4), lineWidth: 1))
    }

    private var gestureAndZoneCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Активация и зона мыши", systemImage: "rectangle.split.1x2")
                .font(.system(size: 13, weight: .semibold))

            HStack {
                Text("Угол входа/выхода")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $prefs.activationCorner) {
                    ForEach(ActivationCorner.allCases) { corner in
                        Text(corner.displayName).tag(corner)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }

            Divider()

            HStack {
                Text("Профиль зоны мыши")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $prefs.splitZoneProfile) {
                    ForEach(SplitZoneProfile.allCases) { profile in
                        Text(profile.displayName).tag(profile)
                    }
                }
                .frame(width: 240)
            }

            if prefs.splitZoneProfile.usesTopStrip {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Размер верхней полосы мыши")
                            .font(.system(size: 12))
                        Spacer()
                        Text(String(format: "%.0f%%", (1.0 - prefs.splitY) * 100))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundColor(Color.brandAccent)
                    }

                    HStack(spacing: 8) {
                        Slider(value: $prefs.splitY, in: 0.58...0.85, step: 0.01)
                            .tint(Color.brandAccent)

                        Button("По умолчанию (35%)") {
                            prefs.splitY = 0.65
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.brandCard)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))
    }

    private var hardwareAndHapticCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Трекпад и тактильный отклик", systemImage: "hand.tap")
                .font(.system(size: 13, weight: .semibold))

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Активный трекпад")
                        .font(.system(size: 12))
                    Text("HUD автоматически подстраивается под реальный размер трекпада в мм")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $prefs.selectedTrackpadID) {
                    Text("Авто (все)").tag(UInt64(0))
                    ForEach(coordinator.connectedTrackpads) { dev in
                        Text("\(dev.name) (\(dev.formattedDimensions))").tag(dev.deviceID)
                    }
                }
                .frame(width: 220)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Отклик Taptic Engine")
                        .font(.system(size: 12))
                    Text("Режим Whisper использует самый тихий импульс (ID \(prefs.whisperActuationID))")
                        .font(.system(size: 10))
                        .foregroundColor(.secondary)
                }
                Spacer()
                Picker("", selection: $prefs.hapticProfile) {
                    ForEach(HapticProfile.allCases) { profile in
                        Text(profile.displayName).tag(profile)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 240)
            }
        }
        .padding(14)
        .background(Color.brandCard)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))
    }

    private var experimentalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Экспериментальные функции", systemImage: "flask")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Text("Beta")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Color.brandAmber)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.brandAmber.opacity(0.14))
                    .cornerRadius(4)
            }

            Toggle("Свайп-ввод словами (CoreML + DTW)", isOn: $prefs.experimentalSwipeEnabled)
                .font(.system(size: 12))
                .toggleStyle(.switch)

            Toggle("Force Touch Shift (сильное нажатие = заглавная буква)", isOn: $prefs.forceTouchShiftEnabled)
                .font(.system(size: 12))
                .toggleStyle(.switch)

            Toggle("Показывать HUD в режиме ожидания (IDLE)", isOn: $prefs.showDebugHUDAlways)
                .font(.system(size: 12))
                .toggleStyle(.switch)
        }
        .padding(14)
        .background(Color.brandCard)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))
    }

    private var safetyFooterCard: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Безопасность и приватность")
                    .font(.system(size: 11, weight: .semibold))
                Text("100% оффлайн • без логирования ввода • аварийный выход: 5× Esc")
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Spacer()
            if !permissions.isInputMonitoringGranted {
                Button("Input Monitoring") {
                    permissions.requestInputMonitoring()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.brandCard)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.brandBorder, lineWidth: 1))
    }
}
