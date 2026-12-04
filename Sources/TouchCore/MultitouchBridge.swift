import Foundation
import Darwin

/// C-ABI layout matching Apple's private `MTTouch` struct on 64-bit macOS (96 bytes).
internal struct RawMTTouch {
    static let expectedStride = 96

    var frame: Int32
    var timestamp: Double
    var pathIndex: Int32
    var state: UInt32
    var fingerID: Int32
    var handID: Int32
    var normalizedPositionX: Float
    var normalizedPositionY: Float
    var normalizedVelocityX: Float
    var normalizedVelocityY: Float
    var zTotal: Float
    var field9: Int32
    var angle: Float
    var majorAxis: Float
    var minorAxis: Float
    var absolutePositionX: Float
    var absolutePositionY: Float
    var absoluteVelocityX: Float
    var absoluteVelocityY: Float
    var field14: Int32
    var field15: Int32
    var zDensity: Float
}

public enum MultitouchBridgeError: Error, LocalizedError {
    case frameworkUnavailable
    case missingSymbol(String)
    case noTrackpadFound
    case failedToStartDevice(Int32)

    public var errorDescription: String? {
        switch self {
        case .frameworkUnavailable:
            return "Не удалось загрузить MultitouchSupport.framework."
        case .missingSymbol(let symbol):
            return "Отсутствует символ MultitouchSupport: \(symbol)."
        case .noTrackpadFound:
            return "Не найден поддерживаемый трекпад."
        case .failedToStartDevice(let code):
            return "MTDeviceStart завершился с кодом \(code)."
        }
    }
}

/// Dynamic `dlopen` wrapper around `MultitouchSupport.framework`.
/// Enumerates and streams ~120 Hz touch frames from both the built-in MacBook
/// trackpad and any connected external Apple Magic Trackpad via `MTDeviceCreateList()`.
public final class MultitouchBridge {
    private typealias MTContactCallbackWithRefcon = @convention(c) (
        UnsafeMutableRawPointer?,
        UnsafeRawPointer?,
        Int32,
        Double,
        Int32,
        UnsafeMutableRawPointer?
    ) -> Int32

    private typealias MTDeviceCreateDefaultFn = @convention(c) () -> UnsafeMutableRawPointer?
    private typealias MTDeviceCreateListFn = @convention(c) () -> Unmanaged<CFArray>?
    private typealias MTDeviceStartFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias MTDeviceStopFn = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private typealias MTDeviceReleaseFn = @convention(c) (UnsafeMutableRawPointer) -> Void
    private typealias MTDeviceGetDeviceIDFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias MTDeviceIsBuiltInFn = @convention(c) (UnsafeMutableRawPointer) -> Bool
    private typealias MTRegisterContactFrameCallbackWithRefconFn = @convention(c) (
        UnsafeMutableRawPointer,
        MTContactCallbackWithRefcon,
        UnsafeMutableRawPointer?
    ) -> Int32
    private typealias MTUnregisterContactFrameCallbackFn = @convention(c) (
        UnsafeMutableRawPointer,
        UnsafeMutableRawPointer
    ) -> Int32

    private static let frameworkPath = "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport"

    private final class DeviceContext {
        weak var bridge: MultitouchBridge?
        let devicePtr: UnsafeMutableRawPointer
        let deviceID: UInt64

        init(bridge: MultitouchBridge, devicePtr: UnsafeMutableRawPointer, deviceID: UInt64) {
            self.bridge = bridge
            self.devicePtr = devicePtr
            self.deviceID = deviceID
        }
    }

    private let processingQueue = DispatchQueue(label: "com.mtovik.touch-pipeline", qos: .userInteractive)
    private let stateLock = NSLock()

    private var libraryHandle: UnsafeMutableRawPointer?
    private var activeContexts: [DeviceContext] = []
    private var retainedRefs: [Unmanaged<DeviceContext>] = []
    private var isRunning = false
    public private(set) var connectedDevices: [TrackpadDeviceInfo] = []

    private var fnCreateDefault: MTDeviceCreateDefaultFn?
    private var fnCreateList: MTDeviceCreateListFn?
    private var fnStart: MTDeviceStartFn?
    private var fnStop: MTDeviceStopFn?
    private var fnRelease: MTDeviceReleaseFn?
    private var fnGetDeviceID: MTDeviceGetDeviceIDFn?
    private var fnIsBuiltIn: MTDeviceIsBuiltInFn?
    private var fnRegisterCallback: MTRegisterContactFrameCallbackWithRefconFn?
    private var fnUnregisterCallback: MTUnregisterContactFrameCallbackFn?

    /// Invoked on `processingQueue` for every hardware frame from any connected trackpad.
    public var onFrame: ((TouchFrame) -> Void)?

    public init() {}

    deinit {
        stop()
        if let handle = libraryHandle {
            dlclose(handle)
        }
    }

    public func start() throws {
        stateLock.lock()
        defer { stateLock.unlock() }

        guard !isRunning else { return }

        precondition(
            MemoryLayout<RawMTTouch>.stride == RawMTTouch.expectedStride,
            "RawMTTouch stride mismatch"
        )

        try loadSymbolsIfNeeded()

        let rawDevices = enumerateDevices()
        guard !rawDevices.isEmpty else {
            throw MultitouchBridgeError.noTrackpadFound
        }

        let ioInfo = TrackpadPhysicalSizer.queryIORegistryDevices()
        var infos: [TrackpadDeviceInfo] = []
        var startedCount = 0
        var lastErr: Int32 = 0

        for dev in rawDevices {
            var id: UInt64 = 0
            if let fnGetDeviceID {
                _ = fnGetDeviceID(dev, &id)
            }
            let builtIn = fnIsBuiltIn?(dev) ?? false

            let context = DeviceContext(bridge: self, devicePtr: dev, deviceID: id)
            let ref = Unmanaged.passRetained(context)
            _ = fnRegisterCallback?(dev, MultitouchBridge.contactFrameCallback, ref.toOpaque())

            let startStatus = fnStart?(dev, 0) ?? -1
            if startStatus == 0 {
                activeContexts.append(context)
                retainedRefs.append(ref)
                startedCount += 1

                if let matched = ioInfo[id] {
                    infos.append(matched)
                } else {
                    infos.append(TrackpadDeviceInfo(
                        deviceID: id,
                        name: builtIn ? "Встроенный трекпад" : "Внешний Magic Trackpad",
                        isBuiltIn: builtIn,
                        physicalWidthMM: builtIn ? 157.8 : 160.0,
                        physicalHeightMM: builtIn ? 97.8 : 114.9
                    ))
                }
            } else {
                lastErr = startStatus
                let cbPtr = unsafeBitCast(MultitouchBridge.contactFrameCallback as MTContactCallbackWithRefcon, to: UnsafeMutableRawPointer.self)
                _ = fnUnregisterCallback?(dev, cbPtr)
                fnRelease?(dev)
                ref.release()
            }
        }

        guard startedCount > 0 else {
            throw MultitouchBridgeError.failedToStartDevice(lastErr)
        }

        self.connectedDevices = infos
        self.isRunning = true
    }

    public func restart() throws {
        stop()
        try start()
    }

    public func stop() {
        stateLock.lock()
        guard isRunning else {
            stateLock.unlock()
            return
        }

        let cbPtr = unsafeBitCast(
            MultitouchBridge.contactFrameCallback as MTContactCallbackWithRefcon,
            to: UnsafeMutableRawPointer.self
        )

        for ctx in activeContexts {
            _ = fnUnregisterCallback?(ctx.devicePtr, cbPtr)
            _ = fnStop?(ctx.devicePtr)
            fnRelease?(ctx.devicePtr)
        }

        let refsToRelease = retainedRefs
        activeContexts.removeAll()
        retainedRefs.removeAll()
        isRunning = false
        stateLock.unlock()

        processingQueue.async {
            for ref in refsToRelease {
                ref.release()
            }
        }
    }

    private func loadSymbolsIfNeeded() throws {
        if libraryHandle == nil {
            guard let handle = dlopen(Self.frameworkPath, RTLD_LAZY) else {
                throw MultitouchBridgeError.frameworkUnavailable
            }
            libraryHandle = handle
        }

        guard let handle = libraryHandle else {
            throw MultitouchBridgeError.frameworkUnavailable
        }

        fnCreateDefault = try resolveSymbol(handle, name: "MTDeviceCreateDefault")
        fnCreateList = try? resolveSymbol(handle, name: "MTDeviceCreateList")
        fnStart = try resolveSymbol(handle, name: "MTDeviceStart")
        fnStop = try resolveSymbol(handle, name: "MTDeviceStop")
        fnRelease = try resolveSymbol(handle, name: "MTDeviceRelease")
        fnGetDeviceID = try? resolveSymbol(handle, name: "MTDeviceGetDeviceID")
        fnIsBuiltIn = try? resolveSymbol(handle, name: "MTDeviceIsBuiltIn")
        fnRegisterCallback = try resolveSymbol(handle, name: "MTRegisterContactFrameCallbackWithRefcon")
        fnUnregisterCallback = try resolveSymbol(handle, name: "MTUnregisterContactFrameCallback")
    }

    private func resolveSymbol<T>(_ handle: UnsafeMutableRawPointer, name: String) throws -> T {
        guard let sym = dlsym(handle, name) else {
            throw MultitouchBridgeError.missingSymbol(name)
        }
        return unsafeBitCast(sym, to: T.self)
    }

    private func enumerateDevices() -> [UnsafeMutableRawPointer] {
        var result: [UnsafeMutableRawPointer] = []
        if let listUnmanaged = fnCreateList?() {
            let cfArray = listUnmanaged.takeRetainedValue()
            let count = CFArrayGetCount(cfArray)
            result.reserveCapacity(count)
            for idx in 0..<count {
                guard let rawPtr = CFArrayGetValueAtIndex(cfArray, idx) else { continue }
                let cfObj = Unmanaged<CFTypeRef>.fromOpaque(rawPtr).takeUnretainedValue()
                let retainedPtr = Unmanaged.passRetained(cfObj).toOpaque()
                result.append(retainedPtr)
            }
        }
        if result.isEmpty, let def = fnCreateDefault?() {
            result.append(def)
        }
        return result
    }

    private static let contactFrameCallback: MTContactCallbackWithRefcon = { _, touchesPtr, count, timestamp, frameNum, refcon in
        guard let refcon else { return 0 }
        let context = Unmanaged<DeviceContext>.fromOpaque(refcon).takeUnretainedValue()
        guard let bridge = context.bridge else { return 0 }

        var points: [TouchPoint] = []
        if let touchesPtr, count > 0 {
            let buffer = UnsafeBufferPointer(
                start: touchesPtr.assumingMemoryBound(to: RawMTTouch.self),
                count: Int(count)
            )
            points.reserveCapacity(Int(count))
            for raw in buffer {
                let point = TouchPoint(
                    id: raw.pathIndex,
                    fingerID: raw.fingerID,
                    x: Double(raw.normalizedPositionX),
                    y: Double(raw.normalizedPositionY),
                    velocityX: Double(raw.normalizedVelocityX),
                    velocityY: Double(raw.normalizedVelocityY),
                    state: TouchState(rawState: raw.state),
                    size: Double(raw.zTotal),
                    angle: Double(raw.angle),
                    majorAxis: Double(raw.majorAxis),
                    minorAxis: Double(raw.minorAxis),
                    pressure: Double(raw.zDensity),
                    timestamp: raw.timestamp
                )
                points.append(point)
            }
        }

        let frame = TouchFrame(
            deviceID: context.deviceID,
            frameNumber: frameNum,
            timestamp: timestamp,
            touches: points
        )

        bridge.processingQueue.async {
            bridge.onFrame?(frame)
        }
        return 0
    }
}
