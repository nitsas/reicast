import AppKit
import Foundation
import ReicastCore

@MainActor
public final class AppCoordinator: NSObject, NSApplicationDelegate {
    private let usageStore = UsageStore()
    private lazy var searchEngine = SearchEngine(usageStore: usageStore)
    private let appProvider = AppProvider()
    private let hotKeyManager = HotKeyManager()

    private var settingsItems: [CatalogItem] = []
    private var commandItems: [CatalogItem] = []
    private var combinedCatalog: [CatalogItem] = []

    private var launcherPanel: LauncherPanel!
    private var launcherVC: LauncherViewController!
    private var settingsWC: SettingsWindowController?
    private var statusItem: NSStatusItem?

    private weak var previousFrontmostApp: NSRunningApplication?

    public func applicationDidFinishLaunching(_ notification: Notification) {
        // Run as a lightweight accessory agent (no Dock clutter or Cmd+Tab clutter)
        NSApp.setActivationPolicy(.accessory)

        settingsItems = SystemSettingsProvider.loadSettingsItems()
        commandItems = SystemCommandProvider.builtInCommands()

        setupLauncherWindow()
        setupAppProvider()
        setupHotKey()
        updateMenuBarStatusItem()
    }

    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showLauncher()
        return true
    }

    // MARK: - Setup

    private func setupLauncherWindow() {
        launcherVC = LauncherViewController(searchEngine: searchEngine)
        launcherPanel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 680, height: 420))
        launcherPanel.contentViewController = launcherVC

        launcherPanel.onResignKeyPanel = { [weak self] in
            self?.hideLauncher(restoreFocus: false)
        }

        launcherVC.onDesiredHeightChanged = { [weak self] newHeight in
            guard let self, self.launcherPanel.isVisible else { return }
            self.launcherPanel.resizeKeepingTopAnchor(newHeight: newHeight)
        }

        launcherVC.onDismiss = { [weak self] in
            self?.hideLauncher(restoreFocus: true)
        }

        launcherVC.onExecuteItem = { [weak self] item, query in
            self?.executeCatalogItem(item, query: query)
        }

        launcherVC.onRevealInFinder = { [weak self] item in
            guard let self else { return }
            self.usageStore.recordSelection(query: "", itemID: item.id)
            self.hideLauncher(restoreFocus: false)
            self.appProvider.revealInFinder(item)
        }

        launcherVC.onQuitRunningApp = { [weak self] item in
            guard let self else { return }
            _ = self.appProvider.quitRunningApp(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                self.appProvider.refreshRunningStates()
            }
        }

        launcherVC.onOpenSettings = { [weak self] in
            self?.hideLauncher(restoreFocus: false)
            self?.openSettingsWindow()
        }

        launcherVC.onAliasesUpdated = { [weak self] in
            guard let self else { return }
            self.settingsWC?.presentIfAlreadyOpen(with: self.combinedCatalog)
        }
    }

    private func setupAppProvider() {
        rebuildCombinedCatalog(withApps: [])
        appProvider.onAppsChanged = { [weak self] apps in
            self?.rebuildCombinedCatalog(withApps: apps)
        }
        appProvider.reload()
    }

    private func rebuildCombinedCatalog(withApps apps: [CatalogItem]) {
        combinedCatalog = apps + settingsItems + commandItems
        launcherVC.updateCatalog(combinedCatalog)
    }

    private func setupHotKey() {
        hotKeyManager.onTrigger = { [weak self] in
            self?.toggleLauncher()
        }
        hotKeyManager.onStatusChange = { [weak self] _ in
            self?.rebuildStatusMenu()
        }

        let prefs = usageStore.currentPreferences()
        hotKeyManager.register(keyCode: prefs.hotKeyCode, carbonModifiers: prefs.hotKeyModifiers)

        // If ⌘Space was initially held by Spotlight and the user disables Spotlight's shortcut in System Settings,
        // automatically retry grabbing ⌘Space whenever System Settings resigns or Reicast activates.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didDeactivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self else { return }
            if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
               app.bundleIdentifier == "com.apple.systempreferences" {
                Task { @MainActor in
                    if case .conflict = self.hotKeyManager.status {
                        self.hotKeyManager.retryCurrentRegistration()
                    }
                }
            }
        }
    }

    // MARK: - Launcher Show / Hide / Execute

    public func toggleLauncher() {
        if launcherPanel.isVisible && launcherPanel.isKeyWindow {
            hideLauncher(restoreFocus: true)
        } else {
            showLauncher()
        }
    }

    public func showLauncher() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousFrontmostApp = front
        }

        appProvider.refreshRunningStates()
        launcherVC.prepareForPresentation()

        let height = launcherVC.currentDesiredHeight
        launcherPanel.positionForLaunch(height: height)
        launcherPanel.orderFrontRegardless()
        launcherPanel.makeKeyAndOrderFront(nil)
        launcherVC.focusSearchField()
    }

    public func hideLauncher(restoreFocus: Bool) {
        guard launcherPanel.isVisible else { return }
        launcherPanel.orderOut(nil)

        if restoreFocus, let prev = previousFrontmostApp, !prev.isTerminated {
            prev.activate(options: [])
        }
    }

    private func executeCatalogItem(_ item: CatalogItem, query: String) {
        usageStore.recordSelection(query: query, itemID: item.id)
        hideLauncher(restoreFocus: false)

        switch item.kind {
        case .application:
            appProvider.launchOrSwitch(to: item)

        case .systemSetting:
            _ = SystemSettingsProvider.openSetting(item)

        case .systemCommand, .reicastCommand:
            SystemCommandProvider.execute(
                item,
                openSettings: { [weak self] in self?.openSettingsWindow() },
                reloadApps: { [weak self] in self?.appProvider.reload() }
            )
        }
    }

    // MARK: - Settings & Menu Bar

    public func openSettingsWindow() {
        if settingsWC == nil {
            let vm = SettingsViewModel(
                usageStore: usageStore,
                hotKeyManager: hotKeyManager,
                catalog: combinedCatalog,
                onPreferencesUpdated: { [weak self] in
                    self?.updateMenuBarStatusItem()
                    self?.launcherVC.refreshResults()
                },
                onAliasesChanged: { [weak self] in
                    self?.launcherVC.refreshResults()
                }
            )
            settingsWC = SettingsWindowController(viewModel: vm)
        }
        settingsWC?.present(with: combinedCatalog)
    }

    private func updateMenuBarStatusItem() {
        let prefs = usageStore.currentPreferences()
        if prefs.showMenuBarIcon {
            if statusItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                if let button = item.button {
                    let img = NSImage(systemSymbolName: "bolt.horizontal.circle.fill", accessibilityDescription: "Reicast")
                    img?.isTemplate = true
                    button.image = img
                }
                statusItem = item
            }
            rebuildStatusMenu()
        } else if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func rebuildStatusMenu() {
        guard let statusItem else { return }
        let menu = NSMenu()
        let prefs = usageStore.currentPreferences()
        let shortcutLabel = HotKeyManager.formatShortcut(
            keyCode: prefs.hotKeyCode,
            carbonModifiers: prefs.hotKeyModifiers
        )

        let versionHeader = NSMenuItem(title: "Reicast v\(ReicastVersion.current)", action: nil, keyEquivalent: "")
        versionHeader.isEnabled = false
        menu.addItem(versionHeader)

        let openItem = NSMenuItem(title: "Toggle Reicast (\(shortcutLabel))", action: #selector(menuToggleLauncher), keyEquivalent: "")
        openItem.target = self
        menu.addItem(openItem)

        if case .conflict(let conflictShortcut) = hotKeyManager.status {
            let warnItem = NSMenuItem(
                title: "⚠️ \(conflictShortcut) used by Spotlight — Configure…",
                action: #selector(menuOpenSettings),
                keyEquivalent: ""
            )
            warnItem.target = self
            menu.addItem(warnItem)
        }

        menu.addItem(.separator())

        let settingsMenuItem = NSMenuItem(title: "Settings & Aliases…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsMenuItem.target = self
        menu.addItem(settingsMenuItem)

        let updateMenuItem = NSMenuItem(title: "Check for Updates…", action: #selector(menuCheckForUpdates), keyEquivalent: "u")
        updateMenuItem.target = self
        menu.addItem(updateMenuItem)

        let reloadItem = NSMenuItem(title: "Reload Applications", action: #selector(menuReloadApps), keyEquivalent: "r")
        reloadItem.target = self
        menu.addItem(reloadItem)

        menu.addItem(.separator())

        let lockItem = NSMenuItem(title: "Lock Screen", action: #selector(menuLockScreen), keyEquivalent: "")
        lockItem.target = self
        menu.addItem(lockItem)

        let sleepItem = NSMenuItem(title: "Sleep", action: #selector(menuSleep), keyEquivalent: "")
        sleepItem.target = self
        menu.addItem(sleepItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Reicast", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    @objc private func menuToggleLauncher() { toggleLauncher() }
    @objc private func menuOpenSettings() { openSettingsWindow() }
    @objc private func menuCheckForUpdates() { SystemCommandProvider.openUpdateCheckPage() }
    @objc private func menuReloadApps() { appProvider.reload() }

    @objc private func menuLockScreen() {
        if let cmd = commandItems.first(where: { $0.id == SystemCommandProvider.lockScreenID }) {
            SystemCommandProvider.execute(cmd, openSettings: {}, reloadApps: {})
        }
    }

    @objc private func menuSleep() {
        if let cmd = commandItems.first(where: { $0.id == SystemCommandProvider.sleepID }) {
            SystemCommandProvider.execute(cmd, openSettings: {}, reloadApps: {})
        }
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

private extension SettingsWindowController {
    func presentIfAlreadyOpen(with catalog: [CatalogItem]) {
        if window?.isVisible == true {
            present(with: catalog)
        }
    }
}
