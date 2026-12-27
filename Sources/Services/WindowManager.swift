import SwiftUI
import AppKit

/// Manages Settings and Onboarding windows in the SingAR / ReTypeR pattern.
@MainActor
public final class WindowManager: ObservableObject {
    public static let shared = WindowManager()

    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private var toastWindow: NSPanel?
    private var toastTimer: Timer?

    private init() {}

    public func showSettings() {
        if let window = settingsWindow {
            window.orderFrontRegardless()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let hostingView = NSHostingView(rootView: SettingsView())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 530, height: 670),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "M-tovik — Настройки"
        window.contentView = hostingView
        window.center()
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .visible

        self.settingsWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsWindowWillClose),
            name: NSWindow.willCloseNotification,
            object: window
        )
    }

    @objc private func settingsWindowWillClose(notification: Notification) {
        if let window = notification.object as? NSWindow {
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
            if window == settingsWindow {
                settingsWindow = nil
            }
        }
    }

    public func showOnboarding() {
        if let window = onboardingWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let hostingView = NSHostingView(rootView: OnboardingView())
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 310),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = PermissionsManager.accessibilityPermissionTitle()
        window.contentView = hostingView
        window.center()
        window.isReleasedWhenClosed = false

        self.onboardingWindow = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(onboardingWindowWillClose),
            name: NSWindow.willCloseNotification,
            object: window
        )
    }

    public func closeOnboarding() {
        onboardingWindow?.close()
        onboardingWindow = nil
    }

    @objc private func onboardingWindowWillClose(notification: Notification) {
        if let window = notification.object as? NSWindow {
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: window)
            if window == onboardingWindow {
                onboardingWindow = nil
            }
        }
    }

    // MARK: - Non-activating Info Toasts (ReTypeR / SingAR pattern)

    public func showInfoToast(message: String, kind: InfoToast.Kind = .info, duration: TimeInterval = 2.0) {
        toastTimer?.invalidate()
        toastTimer = nil
        toastWindow?.close()
        toastWindow = nil

        let toastSize = NSSize(width: 340, height: 56)
        let hostingView = NSHostingView(rootView: InfoToast(message: message, kind: kind))
        hostingView.frame = NSRect(origin: .zero, size: toastSize)

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: toastSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView = hostingView

        let mouseLocation = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        if let screen = targetScreen {
            let visible = screen.visibleFrame
            let x = visible.origin.x + (visible.width - toastSize.width) / 2.0
            let y = visible.origin.y + 40.0
            panel.setFrameOrigin(NSPoint(x: x.rounded(), y: y.rounded()))
        }

        toastWindow = panel
        panel.alphaValue = 0
        panel.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            panel.animator().alphaValue = 1.0
        }

        toastTimer = Timer.scheduledTimer(withTimeInterval: max(0.6, duration), repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.hideToast(panel)
            }
        }
    }

    private func hideToast(_ targetPanel: NSPanel) {
        guard toastWindow === targetPanel else { return }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.35
            targetPanel.animator().alphaValue = 0.0
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                targetPanel.close()
                if self?.toastWindow === targetPanel {
                    self?.toastWindow = nil
                }
            }
        })
    }
}
