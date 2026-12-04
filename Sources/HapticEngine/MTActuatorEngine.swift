import Foundation
import IOKit
import Darwin

/// Direct `MTActuator` haptic driver via IOKit (`AppleMultitouchDevice` + `Multitouch ID`)
/// and `dlopen` on `MultitouchSupport.framework`.
public final class MTActuatorEngine: HapticEngineProtocol {
    private typealias MTActuatorCreateFromDeviceIDFn = @convention(c) (UInt64) -> UnsafeMutableRawPointer?
    private typealias MTActuatorOpenFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private typealias MTActuatorCloseFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private typealias MTActuatorActuateFn = @convention(c) (UnsafeMutableRawPointer, Int32, UInt32, Float, Float) -> Int32

    private static let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    private let lock = NSLock()
    private var libraryHandle: UnsafeMutableRawPointer?
    private var actuator: UnsafeMutableRawPointer?
    private var isOpen = false

    private var fnCreateFromDeviceID: MTActuatorCreateFromDeviceIDFn?
    private var fnOpen: MTActuatorOpenFn?
    private var fnClose: MTActuatorCloseFn?
    private var fnActuate: MTActuatorActuateFn?

    /// Default Whisper actuation ID; tuned during Phase 0 acoustic tests (ID 1 confirmed cleanest).
    public var whisperActuationID: Int32 = 1
    public var isEnabled: Bool = false

    public init() {}

    deinit {
        closeActuator()
        if let handle = libraryHandle {
            dlclose(handle)
        }
    }

    public func trigger(_ event: HapticFeedbackEvent) {
        guard isEnabled else { return }
        switch event {
        case .modeEntered, .modeExited:
            _ = testActuation(id: whisperActuationID, unknown1: 0, unknown2: 0, unknown3: 0)
        case .boundaryCrossed, .tapProbe:
            _ = testActuation(id: whisperActuationID, unknown1: 0, unknown2: 0, unknown3: 0)
        }
    }

    @discardableResult
    public func testActuation(id: Int32, unknown1: UInt32 = 0, unknown2: Float = 0, unknown3: Float = 0) -> Bool {
        lock.lock()
        defer { lock.unlock() }

        guard ensureActuatorOpenLocked(), let actuator, let fnActuate else {
            return false
        }
        let status = fnActuate(actuator, id, unknown1, unknown2, unknown3)
        if status == 0 {
            return true
        }

        // Recover once if the actuator handle went stale after sleep/wake.
        closeActuatorLocked()
        guard ensureActuatorOpenLocked(), let reopened = self.actuator else {
            return false
        }
        return fnActuate(reopened, id, unknown1, unknown2, unknown3) == 0
    }

    public func closeActuator() {
        lock.lock()
        defer { lock.unlock() }
        closeActuatorLocked()
    }

    private func closeActuatorLocked() {
        if isOpen, let actuator, let fnClose {
            _ = fnClose(actuator)
        }
        if let actuator {
            Unmanaged<CFTypeRef>.fromOpaque(actuator).release()
        }
        actuator = nil
        isOpen = false
    }

    private func ensureActuatorOpenLocked() -> Bool {
        if isOpen && actuator != nil {
            return true
        }
        guard loadSymbolsLocked() else { return false }
        guard let deviceID = Self.findBuiltInMultitouchDeviceID() else { return false }
        guard let act = fnCreateFromDeviceID?(deviceID) else { return false }
        let openStatus = fnOpen?(act) ?? -1
        guard openStatus == 0 else {
            Unmanaged<CFTypeRef>.fromOpaque(act).release()
            return false
        }
        self.actuator = act
        self.isOpen = true
        return true
    }

    private func loadSymbolsLocked() -> Bool {
        if libraryHandle == nil {
            libraryHandle = dlopen(Self.frameworkPath, RTLD_LAZY)
        }
        guard let handle = libraryHandle else { return false }

        if fnCreateFromDeviceID == nil, let sym = dlsym(handle, "MTActuatorCreateFromDeviceID") {
            fnCreateFromDeviceID = unsafeBitCast(sym, to: MTActuatorCreateFromDeviceIDFn.self)
        }
        if fnOpen == nil, let sym = dlsym(handle, "MTActuatorOpen") {
            fnOpen = unsafeBitCast(sym, to: MTActuatorOpenFn.self)
        }
        if fnClose == nil, let sym = dlsym(handle, "MTActuatorClose") {
            fnClose = unsafeBitCast(sym, to: MTActuatorCloseFn.self)
        }
        if fnActuate == nil, let sym = dlsym(handle, "MTActuatorActuate") {
            fnActuate = unsafeBitCast(sym, to: MTActuatorActuateFn.self)
        }

        return fnCreateFromDeviceID != nil && fnOpen != nil && fnClose != nil && fnActuate != nil
    }

    public static func findBuiltInMultitouchDeviceID() -> UInt64? {
        guard let matching = IOServiceMatching("AppleMultitouchDevice") else { return nil }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var fallbackID: UInt64?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }

            if let idProp = IORegistryEntryCreateCFProperty(
                service,
                "Multitouch ID" as CFString,
                kCFAllocatorDefault,
                0
            )?.takeRetainedValue() as? NSNumber {
                let idValue = idProp.uint64Value
                let builtInProp = IORegistryEntryCreateCFProperty(
                    service,
                    "MT Built-In" as CFString,
                    kCFAllocatorDefault,
                    0
                )?.takeRetainedValue() as? Bool

                if builtInProp == true {
                    return idValue
                }
                if fallbackID == nil {
                    fallbackID = idValue
                }
            }
        }
        return fallbackID
    }
}
