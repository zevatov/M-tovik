import Cocoa
import SwiftUI
import Combine

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover?
    private var globalClickMonitor: Any?
    private var cancellables = Set<AnyCancellable>()

    public func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        setupStatusItem()
        AppCoordinator.shared.start()

        if !PermissionsManager.shared.isAccessibilityGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                WindowManager.shared.showOnboarding()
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
    }

    public func applicationWillTerminate(_ notification: Notification) {
        AppCoordinator.shared.shutdown()
    }

    private func setupStatusItem() {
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
            closePopover()
        } else if let button = statusItem.button {
            showPopover(relativeTo: button)
        }
    }

    private func showPopover(relativeTo button: NSStatusBarButton) {
        closePopover()

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 300, height: 350)
        pop.behavior = .transient
        pop.animates = true
        pop.contentViewController = NSHostingController(rootView: MenuBarView())
        popover = pop

        NSApp.activate(ignoringOtherApps: true)
        pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)

        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.closePopover()
        }
    }

    private func closePopover() {
        popover?.performClose(nil)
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
        AppCoordinator.shared.shutdown()
        NSApplication.shared.terminate(nil)
    }

    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }

        let isActive = AppCoordinator.shared.isKeyboardModeActive
        let hasAX = PermissionsManager.shared.isAccessibilityGranted

        let dotColor: NSColor = {
            if !hasAX { return .systemOrange }
            return isActive ? .systemGreen : NSColor(white: 0.65, alpha: 1.0)
        }()

        let config = NSImage.SymbolConfiguration(pointSize: 11.5, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        guard let glyph = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "M-tovik")?
            .withSymbolConfiguration(config) else { return }

        let width: CGFloat = 32
        let height: CGFloat = 18

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            // Black pill badge so the icon stays crisp white even on a completely light/white menu bar.
            let pillRect = NSRect(x: 0.5, y: 1.0, width: width - 1.0, height: height - 2.0)
            let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 4.5, yRadius: 4.5)
            NSColor.black.withAlphaComponent(0.92).setFill()
            pillPath.fill()

            NSColor.white.withAlphaComponent(0.22).setStroke()
            pillPath.lineWidth = 0.75
            pillPath.stroke()

            let glyphRect = NSRect(
                x: 4.0,
                y: (height - glyph.size.height) / 2.0,
                width: glyph.size.width,
                height: glyph.size.height
            )
            glyph.draw(in: glyphRect)

            let dotSize: CGFloat = 5.5
            let dotRect = NSRect(
                x: width - dotSize - 4.0,
                y: (height - dotSize) / 2.0,
                width: dotSize,
                height: dotSize
            )
            dotColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()
            return true
        }

        image.isTemplate = false
        button.image = image
        button.toolTip = isActive ? "M-tovik: KEYBOARD" : (hasAX ? "M-tovik: IDLE" : "M-tovik: Требуется Accessibility")
    }
}
