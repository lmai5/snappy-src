import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let enabledKey = "enabled"

    private let defaults = UserDefaults.standard
    private let hotkeys = Hotkeys()
    private let dragSnapper = DragSnapper()
    /// The website's support section holds the donation link, so it can change without an app update.
    private static let supportURL = URL(string: "https://lmai5.github.io/snappy/#support")!

    private var statusItem: NSStatusItem!
    private var actionItems: [(NSMenuItem, Action)] = []
    private let enabledItem = NSMenuItem(title: "Enable Snappy", action: #selector(toggleEnabled), keyEquivalent: "")
    private let setupItem = NSMenuItem(title: "Set Up Permissions…", action: #selector(showSetup), keyEquivalent: "")
    private let thumbnailsItem = NSMenuItem(title: "Show Window Previews", action: #selector(toggleThumbnails), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Launch at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let supportItem = NSMenuItem(title: "Support Snappy…", action: #selector(openSupport), keyEquivalent: "")

    private var settings: SettingsWindow?
    private var setupWindow: SetupWindowController?

    func applicationDidFinishLaunching(_ note: Notification) {
        defaults.register(defaults: [Self.enabledKey: true, Thumbnailer.enabledKey: true])
        applyShortcuts()
        dragSnapper.isAllowed = { [unowned self] in isEnabled }
        dragSnapper.start()
        setUpMenu()
        #if HERO_SHOT
        if HeroShot.isActive { return HeroShot.run() }
        #endif
        if needsSetup { showSetup() }
    }

    private var needsSetup: Bool {
        !AXIsProcessTrusted() || (defaults.bool(forKey: Thumbnailer.enabledKey) && !Thumbnailer.hasPermission)
    }

    private var isEnabled: Bool { defaults.bool(forKey: Self.enabledKey) }

    @objc private func toggleEnabled() {
        defaults.set(!isEnabled, forKey: Self.enabledKey)
        if !isEnabled { SnapAssist.shared.dismiss() }
        applyShortcuts()
        updateMenu()
    }

    /// While disabled, no hotkeys are registered, so the combos go back to other apps.
    private func applyShortcuts() {
        hotkeys.removeAll()
        guard isEnabled else { return }
        for action in Action.allCases {
            guard let s = action.shortcut else { continue }
            hotkeys.register(s.keyCode, s.modifiers) { [unowned self] in perform(action) }
        }
    }

    private func perform(_ action: Action) {
        action.perform()
    }

    // MARK: - Menu

    private func setUpMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Snappy")
        image?.isTemplate = true
        statusItem.button?.image = image

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        enabledItem.target = self
        menu.addItem(enabledItem)
        menu.addItem(.separator())
        for action in Action.allCases {
            let item = menu.addItem(withTitle: action.title, action: #selector(performFromMenu(_:)), keyEquivalent: "")
            item.target = self
            actionItems.append((item, action))
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Keyboard Shortcuts…", action: #selector(showSettings), keyEquivalent: ",").target = self
        thumbnailsItem.target = self
        menu.addItem(thumbnailsItem)
        menu.addItem(.separator())
        for item in [setupItem, loginItem, supportItem] {
            item.target = self
            menu.addItem(item)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Snappy", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        updateMenu()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        updateMenu()
    }

    private func updateMenu() {
        for (item, action) in actionItems {
            let s = action.shortcut
            item.keyEquivalent = s?.menuKey ?? ""
            item.keyEquivalentModifierMask = s?.menuModifiers ?? []
            item.isEnabled = isEnabled
        }
        enabledItem.state = isEnabled ? .on : .off
        setupItem.isHidden = !needsSetup
        thumbnailsItem.state = defaults.bool(forKey: Thumbnailer.enabledKey) ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        statusItem.button?.appearsDisabled = !isEnabled || !AXIsProcessTrusted()
    }

    @objc private func performFromMenu(_ sender: NSMenuItem) {
        if let action = actionItems.first(where: { $0.0 === sender })?.1 { perform(action) }
    }

    @objc private func toggleThumbnails() {
        setThumbnails(!defaults.bool(forKey: Thumbnailer.enabledKey))
        if defaults.bool(forKey: Thumbnailer.enabledKey) && !Thumbnailer.hasPermission { showSetup() }
    }

    private func setThumbnails(_ show: Bool) {
        defaults.set(show, forKey: Thumbnailer.enabledKey)
        updateMenu()
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() } else { try service.register() }
        } catch {
            NSLog("Launch at login failed: \(error)")
        }
        updateMenu()
    }

    // MARK: - Windows

    @objc private func showSettings() {
        if settings == nil {
            settings = SettingsWindow(
                pauseHotkeys: { [weak self] in self?.hotkeys.removeAll() },
                applyHotkeys: { [weak self] in self?.applyShortcuts() },
                onClose: { [weak self] in self?.settings = nil })
        }
        settings?.show()
    }

    @objc private func showSetup() {
        if setupWindow == nil {
            let controller = SetupWindowController()
            controller.wantsPreviews = { [unowned self] in defaults.bool(forKey: Thumbnailer.enabledKey) }
            controller.onSkipPreviews = { [unowned self] in setThumbnails(false) }
            controller.onRestart = { [unowned self] in restart() }
            controller.onClose = { [unowned self] in
                setupWindow = nil
                updateMenu()
            }
            setupWindow = controller
        }
        NSApp.activate()
        setupWindow?.showWindow(nil)
    }

    @objc private func openSupport() {
        NSWorkspace.shared.open(Self.supportURL)
    }

    /// macOS only applies a new Screen Recording grant to a freshly launched process.
    private func restart() {
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? relaunch.run()
        NSApp.terminate(nil)
    }
}
