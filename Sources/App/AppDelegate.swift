import Cocoa
import SwiftUI
import Combine

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private static let baseHandSymbol: NSImage? = {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        return NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "M-tovik")?
            .withSymbolConfiguration(config)
    }()

    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var previousFrontmostApp: NSRunningApplication?
    private var lastIconState: (isActive: Bool, hasAX: Bool)?
    private var globalClickMonitor: Any?
    nonisolated(unsafe) private var themeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var activeObserver: NSObjectProtocol?
    private var cancellables = Set<AnyCancellable>()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        _ = AppLogger.shared

        // Guard against blank placeholder SwiftUI windows on launch (SingAR pattern).
        DispatchQueue.main.async {
            for window in NSApp.windows where window.level == .normal && window.title.isEmpty {
                window.orderOut(nil)
            }
        }

        setupStatusItem()

        if !AppLogger.isRunningTests {
            AppCoordinator.shared.start()

            if !PermissionsManager.shared.isAccessibilityGranted && !AppPreferences.shared.hasCompletedOnboarding {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    WindowManager.shared.showOnboarding()
                }
            } else if PermissionsManager.shared.isAccessibilityGranted {
                let version = AppVersion.displayVersion
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    WindowManager.shared.showInfoToast(
                        message: "M-tovik \(version) запущен в строке меню",
                        kind: .success
                    )
                }
            }
        }

        AppCoordinator.shared.$isKeyboardModeActive
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusIcon()
            }
            .store(in: &cancellables)

        PermissionsManager.shared.$isAccessibilityGranted
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.updateStatusIcon()
            }
            .store(in: &cancellables)

        updateStatusIcon()

        themeObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusIcon(force: true)
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusIcon(force: true)
            }
        }

        activeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.updateStatusIcon()
            }
        }
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        togglePopover()
        return true
    }

    public func applicationWillTerminate(_ notification: Notification) {
        if let themeObserver {
            DistributedNotificationCenter.default().removeObserver(themeObserver)
            self.themeObserver = nil
        }
        if let wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
            self.activeObserver = nil
        }
        closePopover()
        AppCoordinator.shared.shutdown()
    }

    private func setupStatusItem() {
        // Clean up stale position artifacts and keep icon away from system Clock/Control Center (ReTypeR pattern).
        UserDefaults.standard.removeObject(forKey: "NSStatusItem Preferred Position MTovikStatusItem")
        let prefKey = "NSStatusItem Preferred Position Item-0"
        let currentPos = UserDefaults.standard.double(forKey: prefKey)
        if currentPos < 400 || currentPos > 1800 {
            UserDefaults.standard.set(620.0, forKey: prefKey)
        }

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.isVisible = true
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
    }

    @objc private func statusItemClicked(_ sender: Any?) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if let popover, popover.isShown {
            closePopover(restorePreviousAppFocus: true)
        } else if let button = statusItem.button {
            showPopover(relativeTo: button)
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        closePopover()

        if let front = NSWorkspace.shared.frontmostApplication,
           front.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            previousFrontmostApp = front
        }

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 300, height: 350)
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.contentViewController = NSHostingController(
            rootView: MenuBarView(onClosePopoverAndRestoreFocus: { [weak self] in
                self?.closePopover(restorePreviousAppFocus: true)
            })
        )
        popover = pop

        NSApp.activate()
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    private func closePopover(restorePreviousAppFocus: Bool = false) {
        popover?.performClose(nil)
        popover = nil
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
        if restorePreviousAppFocus,
           let target = previousFrontmostApp,
           !target.isTerminated {
            NSApp.yieldActivation(to: target)
            target.activate()
            DispatchQueue.main.async {
                if !target.isTerminated {
                    NSApp.yieldActivation(to: target)
                    target.activate()
                }
            }
        }
    }

    public func popoverDidClose(_ notification: Notification) {
        popover = nil
        if let globalClickMonitor {
            NSEvent.removeMonitor(globalClickMonitor)
            self.globalClickMonitor = nil
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let toggleTitle = AppCoordinator.shared.isKeyboardModeActive ? "Выйти в IDLE" : "Включить KEYBOARD"
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleMode), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let resetItem = NSMenuItem(title: "Аварийный сброс (IDLE)", action: #selector(emergencyReset), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        let settingsItem = NSMenuItem(title: "Настройки...", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Выйти", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        if let button = statusItem.button {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
        }
    }

    @objc private func toggleMode() {
        AppCoordinator.shared.toggleKeyboardModeManually()
    }

    @objc private func emergencyReset() {
        AppCoordinator.shared.emergencyResetToIdle(reason: "Контекстное меню")
    }

    @objc private func openSettings() {
        WindowManager.shared.showSettings()
    }

    @objc private func quitApp() {
        confirmExit()
    }

    private func confirmExit() {
        let alert = NSAlert()
        alert.messageText = "Выход"
        alert.informativeText = "Вы действительно хотите выйти из M-tovik?"
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Выйти")
        alert.addButton(withTitle: "Отмена")

        if alert.runModal() == .alertFirstButtonReturn {
            AppCoordinator.shared.shutdown()
            NSApplication.shared.terminate(nil)
        }
    }

    private func updateStatusIcon(force: Bool = false) {
        guard let button = statusItem?.button else { return }

        let isActive = AppCoordinator.shared.isKeyboardModeActive
        let hasAX = PermissionsManager.shared.isAccessibilityGranted
        if !force, let last = lastIconState, last.isActive == isActive, last.hasAX == hasAX {
            return
        }
        lastIconState = (isActive, hasAX)

        let dotColor: NSColor = {
            if !hasAX { return .systemOrange }
            return isActive ? .systemGreen : .systemGray
        }()

        guard let glyph = Self.baseHandSymbol else { return }

        let width: CGFloat = 28
        let height: CGFloat = 18

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            // AppKit sets NSAppearance.currentDrawing() per menu bar surface/display,
            // adapting automatically to macOS 26/27 Liquid Glass without KVO redraw loops.
            let match = NSAppearance.currentDrawing().bestMatch(from: [.darkAqua, .vibrantDark, .aqua, .vibrantLight])
            let isDark = (match == .darkAqua || match == .vibrantDark)
            let baseColor: NSColor = isDark ? .white : NSColor(white: 0.1, alpha: 1.0)

            let glyphRect = NSRect(
                x: 0,
                y: (height - glyph.size.height) / 2,
                width: glyph.size.width,
                height: glyph.size.height
            )

            if let cgImage = glyph.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                let ctx = NSGraphicsContext.current?.cgContext
                ctx?.saveGState()
                ctx?.clip(to: glyphRect, mask: cgImage)
                baseColor.setFill()
                ctx?.fill(glyphRect)
                ctx?.restoreGState()
            } else {
                baseColor.set()
                glyph.draw(in: glyphRect)
            }

            let dotSize: CGFloat = 6.0
            let dotRect = NSRect(
                x: width - dotSize - 1,
                y: (height - dotSize) / 2,
                width: dotSize,
                height: dotSize
            )
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }

        image.isTemplate = false
        button.image = image
        button.toolTip = isActive
            ? "M-tovik: KEYBOARD"
            : (hasAX ? "M-tovik: IDLE" : "M-tovik: Требуется \(PermissionsManager.accessibilityPermissionTitle())")
    }
}
