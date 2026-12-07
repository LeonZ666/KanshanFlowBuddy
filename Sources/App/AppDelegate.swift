import AppKit
import SwiftUI

@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    public let coordinator = FlowCoordinator()

    private var statusItem: NSStatusItem?
    private var petWindow: PetFloatingWindow?
    private var capsuleWindow: TopCapsuleWindow?
    private lazy var assistant = AssistantSession(coordinator: coordinator)
    private var assistantWindow: NSWindow?
    private var settingsWindow: NSWindow?
    private var screenChangeObserver: NSObjectProtocol?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }
        NSApp.setActivationPolicy(.accessory)

        setupMenuBar()
        setupFloatingPet()
        setupTopCapsule()
        setupHotKey()
        observeScreenChanges()

        coordinator.requestDisplayModeApply = { [weak self] in
            self?.applyDisplayMode()
            self?.statusItem?.menu = self?.buildAppMenu()
        }
        applyDisplayMode()
    }

    public func applicationWillTerminate(_ notification: Notification) {
        HotKeyManager.shared.unregister()
        if let screenChangeObserver {
            NotificationCenter.default.removeObserver(screenChangeObserver)
        }
        assistant.end()
        coordinator.stopMonitoring()
    }

    // MARK: - 载体构建

    private func setupMenuBar() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "看山智能搭子")
            button.title = " 看山"
        }
        item.menu = buildAppMenu()
        self.statusItem = item
    }

    private func setupFloatingPet() {
        let origin = coordinator.preferences.loadPetOrigin() ?? defaultPetOrigin()
        let window = PetFloatingWindow(contentRect: NSRect(x: origin.x, y: origin.y, width: 140, height: 164))

        let hosting = NSHostingController(rootView: AssistantFloatingPetView(session: assistant, preferences: coordinator.preferences))
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentViewController = hosting

        window.onPetClicked = { [weak self] in
            self?.togglePanel()
        }
        window.onPositionChanged = { [weak self] newOrigin in
            self?.coordinator.preferences.savePetOrigin(newOrigin)
        }
        window.contextMenuProvider = { [weak self] in
            self?.buildAppMenu() ?? NSMenu()
        }
        self.petWindow = window
    }

    private func setupTopCapsule() {
        let window = TopCapsuleWindow()
        let hosting = NSHostingController(rootView: TopCapsuleView(coordinator: coordinator, session: assistant))
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
        window.contentViewController = hosting

        window.onCapsuleClicked = { [weak self] in
            self?.togglePanel()
        }
        // 胶囊呼出改由 SwiftUI 侧手势触发（窗口不再截获 mouseUp，避免吞掉冲刺勾号按钮）
        coordinator.onCapsuleTapped = { [weak self] in
            self?.togglePanel()
        }
        window.contextMenuProvider = { [weak self] in
            self?.buildAppMenu() ?? NSMenu()
        }
        self.capsuleWindow = window
    }

    private func setupHotKey() {
        HotKeyManager.shared.registerOptionSpace { [weak self] in
            self?.togglePanel()
        }
    }

    /// 屏幕增删或分辨率变化时让顶部胶囊重新吸附主屏顶部中央（兼容外接显示器热插拔）
    private func observeScreenChanges() {
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if self.coordinator.preferences.petDisplayMode == .topCapsule {
                    self.capsuleWindow?.snapToTop(of: NSScreen.main)
                }
            }
        }
    }

    // MARK: - 双形态切换

    private func applyDisplayMode() {
        switch coordinator.preferences.petDisplayMode {
        case .floatingPet:
            capsuleWindow?.orderOut(nil)
            petWindow?.orderFrontRegardless()
        case .topCapsule:
            petWindow?.orderOut(nil)
            capsuleWindow?.snapToTop(of: NSScreen.main)
            capsuleWindow?.orderFrontRegardless()
        }
    }

    @objc private func switchToFloatingPet() {
        setDisplayMode(.floatingPet)
    }

    @objc private func switchToTopCapsule() {
        setDisplayMode(.topCapsule)
    }

    private func setDisplayMode(_ mode: PetDisplayMode) {
        guard coordinator.preferences.petDisplayMode != mode else { return }
        coordinator.preferences.petDisplayMode = mode
        applyDisplayMode()
        statusItem?.menu = buildAppMenu()
    }

    // MARK: - 菜单动作

    @objc private func togglePanel() {
        if assistantWindow == nil {
            assistant.openSettings = { [weak self] in self?.openSettingsWindow() }
            let window = NSWindow(contentViewController: NSHostingController(rootView: AssistantView(session: assistant)))
            window.title = "看山智能助手"
            window.styleMask = [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 710, height: 540))
            window.center()
            assistantWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        assistantWindow?.makeKeyAndOrderFront(nil)
        if assistant.phase == .speaking { assistant.resume() }
        else { assistant.start() }
    }

    public func windowWillClose(_ notification: Notification) {
        if notification.object as? NSWindow === assistantWindow { assistant.end() }
    }

    @objc private func openSettingsWindow() {
        if settingsWindow == nil {
            let hosting = NSHostingController(rootView: QuickConfigView(coordinator: coordinator, session: assistant))
            let window = NSWindow(contentViewController: hosting)
            window.title = "看山设置"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.isMovableByWindowBackground = true
            window.setContentSize(KanshanTheme.settingsWindowSize)
            window.isReleasedWhenClosed = false
            window.center()
            self.settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func resetPetPosition() {
        coordinator.preferences.clearPetOrigin()
        petWindow?.setFrameOrigin(defaultPetOrigin())
        capsuleWindow?.snapToTop(of: NSScreen.main)
    }

    @objc private func quitApp() { NSApp.terminate(nil) }

    private func buildAppMenu() -> NSMenu {
        let menu = NSMenu()

        let openItem = NSMenuItem(title: "打开看山语音助手 (⌥Space)", action: #selector(togglePanel), keyEquivalent: "")
        openItem.target = self
        openItem.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil)
        menu.addItem(openItem)

        menu.addItem(.separator())

        // 双形态一键切换
        let currentMode = coordinator.preferences.petDisplayMode
        let formItem = NSMenuItem(title: "显示形态", action: nil, keyEquivalent: "")
        let formSubmenu = NSMenu()
        let forms: [(PetDisplayMode, Selector)] = [
            (.floatingPet, #selector(switchToFloatingPet)),
            (.topCapsule, #selector(switchToTopCapsule))
        ]
        for (mode, selector) in forms {
            let sub = NSMenuItem(title: mode.displayName, action: selector, keyEquivalent: "")
            sub.target = self
            sub.state = currentMode == mode ? .on : .off
            formSubmenu.addItem(sub)
        }
        formItem.submenu = formSubmenu
        menu.addItem(formItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        settingsItem.target = self
        settingsItem.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: nil)
        menu.addItem(settingsItem)

        let resetItem = NSMenuItem(title: "重置载体位置", action: #selector(resetPetPosition), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 看山智能搭子", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    private func defaultPetOrigin() -> CGPoint {
        let visibleFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(
            x: visibleFrame.maxX - 140 - 32,
            y: visibleFrame.minY + 32
        )
    }
}
