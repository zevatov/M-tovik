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

/// Non-activating Glass HUD sized 1:1 to the physical trackpad dimensions on the
/// active display, with an independent clickable top-left close button child panel
/// while keeping the keyboard overlay click-through (`ignoresMouseEvents = true`).
@MainActor
public final class HUDPanelController {
    private var panel: NonActivatingHUDPanel?
    private var closeButtonPanel: NonActivatingHUDPanel?
    private var lastAppliedSize: CGSize = .zero
    private let hudState: HUDState

    public var onCloseHUDRequested: (() -> Void)?

    public init(hudState: HUDState) {
        self.hudState = hudState
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refreshPhysicalSize()
            }
        }
    }

    public func updateVisibility(shouldShow: Bool) {
        if shouldShow {
            show()
        } else {
            hide()
        }
    }

    public func refreshPhysicalSize() {
        guard let panel else { return }
        let targetScreen = NSScreen.main ?? NSScreen.screens.first
        let targetSize = TrackpadPhysicalSizer.hudPanelSize(for: hudState.activeTrackpad, on: targetScreen)
        guard abs(targetSize.width - lastAppliedSize.width) > 1.0 || abs(targetSize.height - lastAppliedSize.height) > 1.0 else {
            return
        }
        lastAppliedSize = targetSize
        panel.setContentSize(targetSize)
        panel.contentView?.frame = NSRect(origin: .zero, size: targetSize)
        positionAtBottomCenter(panel, on: targetScreen)
        positionCloseButton(relativeTo: panel)
    }

    public func show() {
        let targetScreen = NSScreen.main ?? NSScreen.screens.first
        let targetSize = TrackpadPhysicalSizer.hudPanelSize(for: hudState.activeTrackpad, on: targetScreen)

        if let panel {
            if abs(targetSize.width - lastAppliedSize.width) > 1.0 || abs(targetSize.height - lastAppliedSize.height) > 1.0 {
                lastAppliedSize = targetSize
                panel.setContentSize(targetSize)
                panel.contentView?.frame = NSRect(origin: .zero, size: targetSize)
            }
            if !panel.isVisible {
                positionAtBottomCenter(panel, on: targetScreen)
                panel.orderFrontRegardless()
                if let closeButtonPanel {
                    positionCloseButton(relativeTo: panel)
                    closeButtonPanel.orderFrontRegardless()
                }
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
        closePanel.ignoresMouseEvents = false
        closePanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        closePanel.contentView = closeHosting

        lastAppliedSize = targetSize
        positionAtBottomCenter(mainPanel, on: targetScreen)
        mainPanel.addChildWindow(closePanel, ordered: .above)
        positionCloseButton(relativeTo: mainPanel, child: closePanel)

        mainPanel.orderFrontRegardless()
        closePanel.orderFrontRegardless()

        self.panel = mainPanel
        self.closeButtonPanel = closePanel
    }

    public func hide() {
        closeButtonPanel?.orderOut(nil)
        panel?.orderOut(nil)
    }

    private func positionAtBottomCenter(_ panel: NSPanel, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let visible = screen.visibleFrame
        let x = visible.origin.x + (visible.width - panel.frame.width) / 2.0
        let y = visible.origin.y + 24.0
        panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
    }

    private func positionCloseButton(relativeTo parent: NSPanel, child: NSPanel? = nil) {
        guard let target = child ?? closeButtonPanel else { return }
        let origin = NSPoint(
            x: parent.frame.minX + 10,
            y: parent.frame.maxY - 28
        )
        target.setFrameOrigin(origin)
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
