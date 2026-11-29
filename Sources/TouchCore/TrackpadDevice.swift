import Foundation
import AppKit
import CoreGraphics
import IOKit

public struct TrackpadDeviceInfo: Identifiable, Equatable, Sendable {
    public let deviceID: UInt64
    public let name: String
    public let isBuiltIn: Bool
    public let physicalWidthMM: Double
    public let physicalHeightMM: Double

    public var id: UInt64 { deviceID }

    public var formattedDimensions: String {
        String(format: "%.0f × %.0f мм", physicalWidthMM, physicalHeightMM)
    }

    public static let defaultBuiltIn = TrackpadDeviceInfo(
        deviceID: 0,
        name: "Встроенный трекпад",
        isBuiltIn: true,
        physicalWidthMM: 157.8,
        physicalHeightMM: 97.8
    )
}

/// Selectable hardware trackpad model presets so users do not depend on automatic detection.
public enum TrackpadModelPreset: String, CaseIterable, Sendable, Codable, Identifiable {
    case auto = "auto"
    case macBookAir13 = "mba_13"
    case macBookAir15 = "mba_15"
    case macBookPro14 = "mbp_14"
    case macBookPro16 = "mbp_16"
    case magicTrackpad = "magic_trackpad"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "Авто (по железу)"
        case .macBookAir13: return "MacBook Air 13\""
        case .macBookAir15: return "MacBook Air 15\""
        case .macBookPro14: return "MacBook Pro 14\""
        case .macBookPro16: return "MacBook Pro 16\""
        case .magicTrackpad: return "Magic Trackpad"
        }
    }

    public var fixedDimensionsMM: (width: Double, height: Double)? {
        switch self {
        case .auto: return nil
        case .macBookAir13: return (130.0, 80.5)
        case .macBookAir15: return (140.0, 88.0)
        case .macBookPro14: return (134.5, 83.5)
        case .macBookPro16: return (160.0, 100.0)
        case .magicTrackpad: return (160.0, 114.9)
        }
    }

    public func resolvedDeviceInfo(hardwareFallback: TrackpadDeviceInfo) -> TrackpadDeviceInfo {
        guard let dims = fixedDimensionsMM else {
            return hardwareFallback
        }
        return TrackpadDeviceInfo(
            deviceID: hardwareFallback.deviceID,
            name: displayName,
            isBuiltIn: self != .magicTrackpad,
            physicalWidthMM: dims.width,
            physicalHeightMM: dims.height
        )
    }
}

/// Computes the exact on-screen macOS point size matching the trackpad's real
/// physical dimensions in millimeters on the target display.
public enum TrackpadPhysicalSizer {
    public static let titleBarHeight: CGFloat = 30.0
    public static let surfacePadding: CGFloat = 10.0

    public static func surfacePointSize(
        for trackpad: TrackpadDeviceInfo,
        screenFrame: CGSize,
        displayPhysicalMM: CGSize,
        visibleFrame: CGSize
    ) -> CGSize {
        let validDisplayMM = displayPhysicalMM.width > 40 && displayPhysicalMM.height > 40
        let ptsPerMmX = validDisplayMM ? (screenFrame.width / displayPhysicalMM.width) : 5.0
        let ptsPerMmY = validDisplayMM ? (screenFrame.height / displayPhysicalMM.height) : 5.0

        var width = CGFloat(trackpad.physicalWidthMM) * ptsPerMmX
        var height = CGFloat(trackpad.physicalHeightMM) * ptsPerMmY

        // Preserve exact physical aspect ratio if scaled down on smaller displays.
        let maxAllowedW = max(360.0, visibleFrame.width * 0.88 - surfacePadding * 2)
        let maxAllowedH = max(240.0, visibleFrame.height * 0.72 - titleBarHeight - surfacePadding)

        let scaleW = maxAllowedW / max(1.0, width)
        let scaleH = maxAllowedH / max(1.0, height)
        let clampScale = min(1.0, min(scaleW, scaleH))
        width *= clampScale
        height *= clampScale

        return CGSize(width: width.rounded(), height: height.rounded())
    }

    @MainActor
    public static func hudPanelSize(for trackpad: TrackpadDeviceInfo, on screen: NSScreen?) -> CGSize {
        let targetScreen = screen ?? NSScreen.main ?? NSScreen.screens.first
        guard let targetScreen else {
            return CGSize(width: 780, height: 520)
        }

        let displayMM: CGSize
        if let screenNumber = targetScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID {
            displayMM = CGDisplayScreenSize(screenNumber)
        } else {
            displayMM = .zero
        }

        let surface = surfacePointSize(
            for: trackpad,
            screenFrame: targetScreen.frame.size,
            displayPhysicalMM: displayMM,
            visibleFrame: targetScreen.visibleFrame.size
        )

        return CGSize(
            width: surface.width + surfacePadding * 2,
            height: surface.height + titleBarHeight + surfacePadding
        )
    }

    /// Queries IORegistry `AppleMultitouchDevice` entries for physical sensor dimensions & product names.
    public static func queryIORegistryDevices() -> [UInt64: TrackpadDeviceInfo] {
        var result: [UInt64: TrackpadDeviceInfo] = [:]
        guard let matching = IOServiceMatching("AppleMultitouchDevice") else { return result }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return result
        }
        defer { IOObjectRelease(iterator) }

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            guard let idNum = IORegistryEntryCreateCFProperty(
                service, "Multitouch ID" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? NSNumber else { continue }

            let deviceID = idNum.uint64Value
            let builtIn = (IORegistryEntryCreateCFProperty(
                service, "MT Built-In" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? Bool) ?? false

            let rawProduct = IORegistryEntryCreateCFProperty(
                service, "Product" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? String

            let widthHundredths = (IORegistryEntryCreateCFProperty(
                service, "Sensor Surface Width" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? NSNumber)?.doubleValue ?? 15780.0

            let heightHundredths = (IORegistryEntryCreateCFProperty(
                service, "Sensor Surface Height" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue() as? NSNumber)?.doubleValue ?? 9780.0

            let friendlyName: String = {
                if builtIn { return "Встроенный трекпад" }
                if let rawProduct, !rawProduct.isEmpty { return rawProduct }
                return "Внешний Magic Trackpad"
            }()

            result[deviceID] = TrackpadDeviceInfo(
                deviceID: deviceID,
                name: friendlyName,
                isBuiltIn: builtIn,
                physicalWidthMM: max(60.0, widthHundredths / 100.0),
                physicalHeightMM: max(40.0, heightHundredths / 100.0)
            )
        }
        return result
    }
}
