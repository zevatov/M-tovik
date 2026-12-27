import Foundation
import AppKit
import SwiftUI

/// Borderless non-activating panel subclass that never steals key/main window focus.
private final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Observable HUD snapshot updated from the touch pipeline onto `@MainActor`.
@MainActor
public final class HUDState: ObservableObject {
    public struct TapProbeMarker: Identifiable, Equatable {
        public let id = UUID()
        public let x: Double
        public let y: Double
        public let pressure: Double
        public let createdAt: TimeInterval
    }

    @Published public var fsmState: CornerFSMState = .idle
    @Published public var activeTouches: [TouchPoint] = []
    @Published public var fingerRoles: [Int32: FingerRole] = [:]
    @Published public var launchTriggerMode: LaunchTriggerMode = .cornerArc
    @Published public var activationCorner: ActivationCorner = .bottomRight
    @Published public var cornerPocketWidth: Double = 0.22
    @Published public var cornerPocketHeight: Double = 0.28
    @Published public var splitZoneProfile: SplitZoneProfile = .hybrid
    @Published public var splitY: Double = 0.65
    @Published public var tapCount: Int = 0
    @Published public var recentTaps: [TapProbeMarker] = []
    @Published public var statusBanner: String?

    @Published public var activeTrackpad: TrackpadDeviceInfo = .defaultBuiltIn
    @Published public var keyboardLanguage: KeyboardLanguage = .en
    @Published public var keyboardLayer: KeyboardLayer = .letters
    @Published public var shiftState: ShiftState = .off
    @Published public var candidates: [WordCandidate] = []
    @Published public var rawCurrentWord: String = ""
    @Published public var highlightedKeyID: String?
    @Published public var activeSwipePoints: [CGPoint] = []
    @Published public var experimentalSwipeEnabled: Bool = false
    @Published public var forceTouchShiftEnabled: Bool = false
    @Published public var showKeyLabels: Bool = true

    public init() {}

    public func recordTap(x: Double, y: Double, pressure: Double) {
        tapCount += 1
        let now = ProcessInfo.processInfo.systemUptime
        recentTaps.append(TapProbeMarker(x: x, y: y, pressure: pressure, createdAt: now))
        recentTaps.removeAll { now - $0.createdAt > 0.8 }
        if recentTaps.count > 10 {
            recentTaps.removeFirst(recentTaps.count - 10)
        }
    }
}

/// Non-activating Glass HUD sized 1:1 to the physical trackpad dimensions (or user-resized
/// custom bounds) on the active display, with independent clickable child panels for the
/// top-left close button and bottom-right resize grip while keeping the keyboard overlay
/// click-through (`ignoresMouseEvents = true`).
@MainActor
public final class HUDPanelController {
    private var panel: NonActivatingHUDPanel?
    private var closeButtonPanel: NonActivatingHUDPanel?
    private var resizeHandlePanel: NonActivatingHUDPanel?
    private var lastAppliedSize: CGSize = .zero
    private let hudState: HUDState
    nonisolated(unsafe) private var screenParametersObserver: NSObjectProtocol?

    public var customSizeOverride: CGSize?
    public var onCloseHUDRequested: (() -> Void)?
    public var onCustomSizeCommitted: ((CGSize) -> Void)?

    internal var managedPanels: [NSPanel] {
        [panel, closeButtonPanel, resizeHandlePanel].compactMap { $0 }
    }

    public init(hudState: HUDState) {
        self.hudState = hudState
        self.screenParametersObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPhysicalSize()
            }
        }
    }

    deinit {
        if let observer = screenParametersObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    public func updateVisibility(shouldShow: Bool) {
        if shouldShow {
            show()
        } else {
            hide()
        }
    }

    private func resolvedTargetSize(on screen: NSScreen?) -> CGSize {
        if let custom = customSizeOverride, custom.width >= 340, custom.height >= 220 {
            let maxW = max(340, (screen?.visibleFrame.width ?? 1440) * 0.94)
            let maxH = max(220, (screen?.visibleFrame.height ?? 900) * 0.88)
            return CGSize(
                width: min(max(340, custom.width), maxW).rounded(),
                height: min(max(220, custom.height), maxH).rounded()
            )
        }
        return TrackpadPhysicalSizer.hudPanelSize(for: hudState.activeTrackpad, on: screen)
    }

    public func refreshPhysicalSize() {
        guard let panel else { return }
        let targetScreen = NSScreen.main ?? NSScreen.screens.first
        let targetSize = resolvedTargetSize(on: targetScreen)
        guard abs(targetSize.width - lastAppliedSize.width) > 1.0 || abs(targetSize.height - lastAppliedSize.height) > 1.0 else {
            return
        }
        lastAppliedSize = targetSize
        panel.setContentSize(targetSize)
        panel.contentView?.frame = NSRect(origin: .zero, size: targetSize)
        positionAtBottomCenter(panel, on: targetScreen)
        positionChildPanels(relativeTo: panel)
    }

    public func show() {
        let targetScreen = NSScreen.main ?? NSScreen.screens.first
        let targetSize = resolvedTargetSize(on: targetScreen)

        if let panel {
            if abs(targetSize.width - lastAppliedSize.width) > 1.0 || abs(targetSize.height - lastAppliedSize.height) > 1.0 {
                lastAppliedSize = targetSize
                panel.setContentSize(targetSize)
                panel.contentView?.frame = NSRect(origin: .zero, size: targetSize)
                positionChildPanels(relativeTo: panel)
            }
            if !panel.isVisible {
                positionAtBottomCenter(panel, on: targetScreen)
                panel.orderFrontRegardless()
                positionChildPanels(relativeTo: panel)
                closeButtonPanel?.orderFrontRegardless()
                resizeHandlePanel?.orderFrontRegardless()
            }
            return
        }

        let rootView = KeyboardCanvasView(hudState: hudState)
        let hostingView = NSHostingView(rootView: rootView)
        hostingView.frame = NSRect(origin: .zero, size: targetSize)

        let mainPanel = NonActivatingHUDPanel(
            contentRect: NSRect(origin: .zero, size: targetSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        mainPanel.isOpaque = false
        mainPanel.backgroundColor = .clear
        mainPanel.hasShadow = true
        mainPanel.level = .floating
        mainPanel.isFloatingPanel = true
        mainPanel.hidesOnDeactivate = false
        mainPanel.ignoresMouseEvents = true
        mainPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        mainPanel.contentView = hostingView

        let closeView = HUDCloseTrafficLightButton { [weak self] in
            self?.onCloseHUDRequested?()
        }
        let closeHosting = NSHostingView(rootView: closeView)
        closeHosting.frame = NSRect(x: 0, y: 0, width: 26, height: 26)

        let closePanel = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 26, height: 26),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        closePanel.isOpaque = false
        closePanel.backgroundColor = .clear
        closePanel.hasShadow = false
        closePanel.level = .floating
        closePanel.isFloatingPanel = true
        closePanel.hidesOnDeactivate = false
        closePanel.ignoresMouseEvents = false
        closePanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        closePanel.contentView = closeHosting

        let gripView = HUDResizeGripView(frame: NSRect(x: 0, y: 0, width: 24, height: 24))
        gripView.onResizeDragged = { [weak self] newFrame in
            self?.applyLiveResizeFrame(newFrame)
        }
        gripView.onResizeCommitted = { [weak self] finalSize in
            self?.customSizeOverride = finalSize
            self?.onCustomSizeCommitted?(finalSize)
        }
        gripView.targetPanelProvider = { [weak mainPanel] in mainPanel }

        let resizePanel = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 24, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        resizePanel.isOpaque = false
        resizePanel.backgroundColor = .clear
        resizePanel.hasShadow = false
        resizePanel.level = .floating
        resizePanel.isFloatingPanel = true
        resizePanel.hidesOnDeactivate = false
        resizePanel.ignoresMouseEvents = false
        resizePanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        resizePanel.contentView = gripView

        lastAppliedSize = targetSize
        positionAtBottomCenter(mainPanel, on: targetScreen)
        mainPanel.addChildWindow(closePanel, ordered: .above)
        mainPanel.addChildWindow(resizePanel, ordered: .above)

        self.panel = mainPanel
        self.closeButtonPanel = closePanel
        self.resizeHandlePanel = resizePanel

        positionChildPanels(relativeTo: mainPanel)
        mainPanel.orderFrontRegardless()
        closePanel.orderFrontRegardless()
        resizePanel.orderFrontRegardless()
    }

    public func hide() {
        resizeHandlePanel?.orderOut(nil)
        closeButtonPanel?.orderOut(nil)
        panel?.orderOut(nil)
    }

    private func applyLiveResizeFrame(_ frame: NSRect) {
        guard let panel else { return }
        lastAppliedSize = frame.size
        panel.setFrame(frame, display: true)
        panel.contentView?.frame = NSRect(origin: .zero, size: frame.size)
        positionChildPanels(relativeTo: panel)
    }

    private func positionAtBottomCenter(_ panel: NSPanel, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let x = visible.origin.x + (visible.width - panel.frame.width) / 2.0
        let y = visible.origin.y + 24.0
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    private func positionChildPanels(relativeTo parent: NSPanel) {
        closeButtonPanel?.setFrameOrigin(NSPoint(
            x: parent.frame.minX + 10,
            y: parent.frame.maxY - 28
        ))
        resizeHandlePanel?.setFrameOrigin(NSPoint(
            x: parent.frame.maxX - 24,
            y: parent.frame.minY + 2
        ))
    }
}

private final class HUDResizeGripView: NSView {
    var targetPanelProvider: (() -> NSPanel?)?
    var onResizeDragged: ((NSRect) -> Void)?
    var onResizeCommitted: ((CGSize) -> Void)?

    private var isHovered = false
    private var dragStartMouse: NSPoint = .zero
    private var dragStartFrame: NSRect = .zero
    private var trackingArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
        NSCursor.crosshair.set()
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
        NSCursor.arrow.set()
    }

    override func mouseDown(with event: NSEvent) {
        guard let panel = targetPanelProvider?() else { return }
        dragStartMouse = NSEvent.mouseLocation
        dragStartFrame = panel.frame
    }

    override func mouseDragged(with event: NSEvent) {
        guard let panel = targetPanelProvider?() else { return }
        let current = NSEvent.mouseLocation
        let dx = current.x - dragStartMouse.x
        let dy = current.y - dragStartMouse.y

        let visible = (panel.screen ?? NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let maxW = max(340, visible.width * 0.94)
        let maxH = max(220, visible.height * 0.88)

        let newW = min(max(340.0, dragStartFrame.width + dx), maxW).rounded()
        let newH = min(max(220.0, dragStartFrame.height - dy), maxH).rounded()

        // Anchor top-left corner so bottom-right corner follows cursor smoothly.
        let topY = dragStartFrame.maxY
        let newFrame = NSRect(x: dragStartFrame.minX, y: topY - newH, width: newW, height: newH)
        onResizeDragged?(newFrame)
    }

    override func mouseUp(with event: NSEvent) {
        if let panel = targetPanelProvider?() {
            onResizeCommitted?(panel.frame.size)
        }
        NSCursor.arrow.set()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        let alpha: CGFloat = isHovered ? 0.90 : 0.42
        NSColor.white.withAlphaComponent(alpha).setStroke()

        let path = NSBezierPath()
        path.lineWidth = 1.6
        path.lineCapStyle = .round

        // Two subtle diagonal resize grip lines in bottom-right corner.
        path.move(to: NSPoint(x: bounds.maxX - 13, y: bounds.minY + 4))
        path.line(to: NSPoint(x: bounds.maxX - 4, y: bounds.minY + 13))

        path.move(to: NSPoint(x: bounds.maxX - 8, y: bounds.minY + 4))
        path.line(to: NSPoint(x: bounds.maxX - 4, y: bounds.minY + 8))

        path.stroke()
    }
}

private struct HUDCloseTrafficLightButton: View {
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(isHovered ? Color(red: 1.0, green: 0.36, blue: 0.34) : Color(red: 1.0, green: 0.28, blue: 0.24).opacity(0.85))
                    .frame(width: 14, height: 14)
                    .overlay(
                        Circle()
                            .stroke(Color.black.opacity(0.25), lineWidth: 0.5)
                    )

                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundColor(Color.black.opacity(isHovered ? 0.85 : 0.6))
            }
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help("Скрыть экранную клавиатуру")
    }
}
