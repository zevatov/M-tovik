import SwiftUI
import AppKit

/// Stock macOS release Settings window styled in the ReTypeR / SingAR layout,
/// keeping green strictly on the app logo and native macOS accent colors everywhere else.
public struct SettingsView: View {
    @ObservedObject private var coordinator = AppCoordinator.shared
    @ObservedObject private var permissions = PermissionsManager.shared
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var stats = StatisticsManager.shared
    @ObservedObject private var launchAtLogin = LaunchAtLoginManager.shared
    @ObservedObject private var updateChecker = UpdateChecker.shared

    @State private var isResetStatsConfirmationShown = false

    public init() {}

    private var hapticEnabledBinding: Binding<Bool> {
        Binding(
            get: { prefs.hapticProfile == .whisper },
            set: { enabled in
                prefs.hapticProfile = enabled ? .whisper : .deadSilent
            }
        )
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
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                headerBanner

                if !permissions.isAccessibilityGranted {
                    permissionsAlertCard
                }

                gestureAndZoneCard
                hardwareAndHapticCard
                displayAndExperimentalCard
                statisticsCard
            }
            .padding(20)
        }
        .frame(width: 530, height: 670)
        .onAppear {
            permissions.refreshPermissions()
            launchAtLogin.syncFromSystem()
            updateChecker.checkForUpdates()
        }
        .confirmationDialog(
            "Сбросить статистику ввода?",
            isPresented: $isResetStatsConfirmationShown,
            titleVisibility: .visible
        ) {
            Button("Сбросить", role: .destructive) {
                stats.reset()
            }
            Button("Отмена", role: .cancel) {}
        }
    }

    private var headerBanner: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(LinearGradient.brandGreenLogo)
                    .frame(width: 44, height: 44)
                    .shadow(color: Color.brandGreen.opacity(0.28), radius: 6, x: 0, y: 3)
                Image(systemName: "hand.draw")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("M-tovik")
                    .font(.system(size: 18, weight: .bold))
                HStack(spacing: 6) {
                    Text("Бесшумная виртуальная клавиатура на трекпаде • v\(AppVersion.displayVersion)")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)

                    if case .updateAvailable(let version, _) = updateChecker.status {
                        Button {
                            updateChecker.openUpdateTarget()
                        } label: {
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(Color.orange)
                                    .frame(width: 6, height: 6)
                                Text("Доступна \(version)")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundColor(.orange)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.12))
                            .cornerRadius(4)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Link(destination: URL(string: "https://t.me/vostr_dev")!) {
                    HStack(spacing: 4) {
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 11))
                            .foregroundColor(Color(red: 0.2, green: 0.65, blue: 0.95))
                        Text("Telegram")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06))
                    .cornerRadius(6)
                }
                .buttonStyle(.plain)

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
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.brandCard)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.brandAmber.opacity(0.4), lineWidth: 1))
    }

    private var gestureAndZoneCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Жест запуска и область мыши", systemImage: "rectangle.split.1x2")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.accentColor)

            HStack {
                Text("Способ запуска")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $prefs.launchTriggerMode) {
                    ForEach(LaunchTriggerMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }

            if prefs.launchTriggerMode == .cornerArc {
                HStack {
                    Text("Угол трекпада")
                        .font(.system(size: 12))
                    Spacer()
                    Picker("", selection: $prefs.activationCorner) {
                        ForEach(ActivationCorner.allCases) { corner in
                            Text(corner.displayName).tag(corner)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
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
                .labelsHidden()
                .frame(width: 240)
            }

            if prefs.splitZoneProfile.usesTopStrip {
                HStack(spacing: 12) {
                    Text("Размер области мыши")
                        .font(.system(size: 12))
                    Slider(value: mouseAreaPercentBinding, in: 15...42)
                    Text(String(format: "%.0f%%", (1.0 - prefs.splitY) * 100.0))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.accentColor)
                        .frame(width: 36, alignment: .trailing)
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
                .foregroundColor(.accentColor)

            HStack {
                Text("Модель трекпада")
                    .font(.system(size: 12))
                Spacer()
                Picker("", selection: $prefs.trackpadModelPreset) {
                    ForEach(TrackpadModelPreset.allCases) { model in
                        Text(model.displayName).tag(model)
                    }
                }
                .labelsHidden()
                .frame(width: 240)
            }

            if prefs.trackpadModelPreset == .auto && coordinator.connectedTrackpads.count > 1 {
                HStack {
                    Text("Активное устройство")
                        .font(.system(size: 12))
                    Spacer()
                    Picker("", selection: $prefs.selectedTrackpadID) {
                        Text("Авто (любое)").tag(UInt64(0))
                        ForEach(coordinator.connectedTrackpads) { dev in
                            Text("\(dev.name) (\(dev.formattedDimensions))").tag(dev.deviceID)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 240)
                }
            }

            if prefs.customHUDWidth >= 340 && prefs.customHUDHeight >= 220 {
                HStack {
                    Text("Текущий размер HUD задан вручную")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Вернуть 1:1") {
                        coordinator.resetHUDToPhysicalSize()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            Divider()

            Toggle("Тактильный отклик Taptic Engine", isOn: hapticEnabledBinding)
                .font(.system(size: 12))
                .toggleStyle(.switch)
        }
        .padding(14)
        .background(Color.brandCard)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))
    }

    private var displayAndExperimentalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Отображение и режимы ввода", systemImage: "keyboard")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.accentColor)
                Spacer()
                Text("Beta")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundColor(Color.brandAmber)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.brandAmber.opacity(0.14))
                    .cornerRadius(4)
            }

            Toggle("Показывать буквы на клавишах HUD", isOn: $prefs.showKeyLabels)
                .font(.system(size: 12))
                .toggleStyle(.switch)

            Toggle("Режим ввода жестами (CoreML + DTW)", isOn: $prefs.experimentalSwipeEnabled)
                .font(.system(size: 12))
                .toggleStyle(.switch)

            if prefs.experimentalSwipeEnabled {
                HStack(spacing: 12) {
                    Text("Сила режима жестов")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                    Slider(value: $prefs.swipeSensitivity, in: 0.2...1.0)
                    Text(String(format: "%.0f%%", prefs.swipeSensitivity * 100.0))
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(.accentColor)
                        .frame(width: 36, alignment: .trailing)
                }
            }

            Toggle("Force Touch Shift (сильное нажатие = заглавная буква)", isOn: $prefs.forceTouchShiftEnabled)
                .font(.system(size: 12))
                .toggleStyle(.switch)

            Toggle("Показывать HUD в режиме ожидания (IDLE)", isOn: $prefs.showDebugHUDAlways)
                .font(.system(size: 12))
                .toggleStyle(.switch)

            Divider()

            Toggle(
                "Запускать M-tovik при входе в систему",
                isOn: Binding(
                    get: { launchAtLogin.isEnabled },
                    set: { launchAtLogin.setEnabled($0) }
                )
            )
            .font(.system(size: 12))
            .toggleStyle(.switch)
        }
        .padding(14)
        .background(Color.brandCard)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))
    }

    private var statisticsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Статистика и диагностика", systemImage: "chart.bar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.accentColor)
                Spacer()
                if !permissions.isInputMonitoringGranted {
                    Button("Input Monitoring") {
                        permissions.requestInputMonitoring()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
            }

            HStack(spacing: 8) {
                metricTile(
                    title: "Символы",
                    value: "\(stats.totalCharactersTyped)",
                    icon: "character.textbox"
                )
                metricTile(
                    title: "Слова",
                    value: "\(stats.totalWordsTyped)",
                    icon: "text.word.spacing"
                )
                metricTile(
                    title: "Нажатия",
                    value: "\(stats.totalInteractions)",
                    icon: "hand.tap"
                )
            }

            Divider()

            HStack(spacing: 8) {
                Button {
                    NSWorkspace.shared.open(AppLogger.logFileURL)
                } label: {
                    Label("Лог (mtovik.log)", systemImage: "doc.text.magnifyingglass")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)

                Button {
                    NSWorkspace.shared.open(AppLogger.appSupportDirectory)
                } label: {
                    Label("Папка данных", systemImage: "folder")
                        .font(.system(size: 11))
                }
                .buttonStyle(.bordered)

                Spacer()

                Button {
                    isResetStatsConfirmationShown = true
                } label: {
                    Label("Сбросить", systemImage: "trash")
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.bordered)
                .disabled(stats.totalCharactersTyped == 0 && stats.totalWordsTyped == 0 && stats.totalInteractions == 0)
            }
        }
        .padding(14)
        .background(Color.brandCard)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.brandBorder, lineWidth: 1))
    }

    private func metricTile(title: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundColor(.accentColor)
                Text(title)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.primary.opacity(0.03))
        .cornerRadius(8)
    }
}
