import Foundation
import Combine

@MainActor
public final class AppPreferences: ObservableObject {
    public static let shared = AppPreferences()

    private enum Keys {
        static let launchTriggerMode = "mtovik.launchTriggerMode"
        static let activationCorner = "mtovik.activationCorner"
        static let splitZoneProfile = "mtovik.splitZoneProfile"
        static let splitY = "mtovik.splitY"
        static let hapticProfile = "mtovik.hapticProfile"
        static let whisperActuationID = "mtovik.whisperActuationID"
        static let showDebugHUDAlways = "mtovik.showDebugHUDAlways"
        static let experimentalSwipeEnabled = "mtovik.experimentalSwipeEnabled"
        static let swipeSensitivity = "mtovik.swipeSensitivity"
        static let forceTouchShiftEnabled = "mtovik.forceTouchShiftEnabled"
        static let showKeyLabels = "mtovik.showKeyLabels"
        static let trackpadModelPreset = "mtovik.trackpadModelPreset"
        static let selectedTrackpadID = "mtovik.selectedTrackpadID"
        static let customHUDWidth = "mtovik.customHUDWidth"
        static let customHUDHeight = "mtovik.customHUDHeight"
    }

    @Published public var launchTriggerMode: LaunchTriggerMode {
        didSet { UserDefaults.standard.set(launchTriggerMode.rawValue, forKey: Keys.launchTriggerMode) }
    }

    @Published public var activationCorner: ActivationCorner {
        didSet { UserDefaults.standard.set(activationCorner.rawValue, forKey: Keys.activationCorner) }
    }

    @Published public var splitZoneProfile: SplitZoneProfile {
        didSet { UserDefaults.standard.set(splitZoneProfile.rawValue, forKey: Keys.splitZoneProfile) }
    }

    @Published public var splitY: Double {
        didSet { UserDefaults.standard.set(splitY, forKey: Keys.splitY) }
    }

    @Published public var hapticProfile: HapticProfile {
        didSet { UserDefaults.standard.set(hapticProfile.rawValue, forKey: Keys.hapticProfile) }
    }

    @Published public var whisperActuationID: Int {
        didSet { UserDefaults.standard.set(whisperActuationID, forKey: Keys.whisperActuationID) }
    }

    @Published public var showDebugHUDAlways: Bool {
        didSet { UserDefaults.standard.set(showDebugHUDAlways, forKey: Keys.showDebugHUDAlways) }
    }

    @Published public var experimentalSwipeEnabled: Bool {
        didSet { UserDefaults.standard.set(experimentalSwipeEnabled, forKey: Keys.experimentalSwipeEnabled) }
    }

    @Published public var swipeSensitivity: Double {
        didSet { UserDefaults.standard.set(swipeSensitivity, forKey: Keys.swipeSensitivity) }
    }

    @Published public var forceTouchShiftEnabled: Bool {
        didSet { UserDefaults.standard.set(forceTouchShiftEnabled, forKey: Keys.forceTouchShiftEnabled) }
    }

    @Published public var showKeyLabels: Bool {
        didSet { UserDefaults.standard.set(showKeyLabels, forKey: Keys.showKeyLabels) }
    }

    @Published public var trackpadModelPreset: TrackpadModelPreset {
        didSet { UserDefaults.standard.set(trackpadModelPreset.rawValue, forKey: Keys.trackpadModelPreset) }
    }

    /// 0 = auto-follow whichever connected trackpad is actively touched.
    @Published public var selectedTrackpadID: UInt64 {
        didSet { UserDefaults.standard.set(NSNumber(value: selectedTrackpadID), forKey: Keys.selectedTrackpadID) }
    }

    /// 0 = auto 1:1 physical trackpad size; > 0 overrides HUD width/height from drag resize.
    @Published public var customHUDWidth: Double {
        didSet { UserDefaults.standard.set(customHUDWidth, forKey: Keys.customHUDWidth) }
    }

    @Published public var customHUDHeight: Double {
        didSet { UserDefaults.standard.set(customHUDHeight, forKey: Keys.customHUDHeight) }
    }

    public func resetCustomHUDSize() {
        customHUDWidth = 0
        customHUDHeight = 0
    }

    private init() {
        let defaults = UserDefaults.standard
        if let rawTrigger = defaults.string(forKey: Keys.launchTriggerMode),
           let trigger = LaunchTriggerMode(rawValue: rawTrigger) {
            self.launchTriggerMode = trigger
        } else {
            self.launchTriggerMode = .cornerArc
        }

        if let rawCorner = defaults.string(forKey: Keys.activationCorner),
           let corner = ActivationCorner(rawValue: rawCorner) {
            self.activationCorner = corner
        } else {
            self.activationCorner = .bottomRight
        }

        if let rawProfile = defaults.string(forKey: Keys.splitZoneProfile),
           let profile = SplitZoneProfile(rawValue: rawProfile) {
            self.splitZoneProfile = profile
        } else {
            self.splitZoneProfile = .hybrid
        }

        let storedSplitY = defaults.object(forKey: Keys.splitY) as? Double ?? 0.65
        self.splitY = min(max(storedSplitY, 0.55), 0.90)

        if let rawHaptic = defaults.string(forKey: Keys.hapticProfile),
           let haptic = HapticProfile(rawValue: rawHaptic) {
            self.hapticProfile = haptic
        } else {
            self.hapticProfile = .whisper
        }

        let storedID = defaults.object(forKey: Keys.whisperActuationID) as? Int ?? 1
        self.whisperActuationID = min(max(storedID, 1), 16)

        self.showDebugHUDAlways = defaults.bool(forKey: Keys.showDebugHUDAlways)
        self.experimentalSwipeEnabled = defaults.bool(forKey: Keys.experimentalSwipeEnabled)

        let storedSensitivity = defaults.object(forKey: Keys.swipeSensitivity) as? Double ?? 0.60
        self.swipeSensitivity = min(max(storedSensitivity, 0.2), 1.0)

        self.forceTouchShiftEnabled = defaults.bool(forKey: Keys.forceTouchShiftEnabled)

        if let storedShowLabels = defaults.object(forKey: Keys.showKeyLabels) as? Bool {
            self.showKeyLabels = storedShowLabels
        } else {
            self.showKeyLabels = true
        }

        if let rawModel = defaults.string(forKey: Keys.trackpadModelPreset),
           let model = TrackpadModelPreset(rawValue: rawModel) {
            self.trackpadModelPreset = model
        } else {
            self.trackpadModelPreset = .auto
        }

        self.selectedTrackpadID = (defaults.object(forKey: Keys.selectedTrackpadID) as? NSNumber)?.uint64Value ?? 0
        self.customHUDWidth = defaults.double(forKey: Keys.customHUDWidth)
        self.customHUDHeight = defaults.double(forKey: Keys.customHUDHeight)
    }
}
