import AppKit
import Carbon
import ReicastCore
import ServiceManagement
import SwiftUI

@MainActor
public final class SettingsViewModel: ObservableObject {
    @Published public var hotKeyDisplay: String = "⌘Space"
    @Published public var hotKeyStatus: HotKeyStatus = .registered(displayString: "⌘Space")
    @Published public var isRecordingShortcut: Bool = false
    @Published public var showMenuBarIcon: Bool = true
    @Published public var launchAtLogin: Bool = false
    @Published public var catalogItems: [CatalogItem] = []
    @Published public var aliasTexts: [String: String] = [:]
    @Published public var filterQuery: String = ""
    @Published public var selectedCategory: AliasFilterCategory = .all
    @Published public var didResetHistoryBanner: Bool = false

    public enum AliasFilterCategory: String, CaseIterable, Identifiable {
        case all = "All"
        case withAlias = "With Alias"
        case apps = "Apps"
        case settings = "Settings"
        case commands = "Commands"

        public var id: String { rawValue }
    }

    private let usageStore: UsageStore
    private let hotKeyManager: HotKeyManager
    private let onPreferencesUpdated: () -> Void
    private let onAliasesChanged: () -> Void
    private var recordMonitor: Any?

    public init(
        usageStore: UsageStore,
        hotKeyManager: HotKeyManager,
        catalog: [CatalogItem],
        onPreferencesUpdated: @escaping () -> Void,
        onAliasesChanged: @escaping () -> Void
    ) {
        self.usageStore = usageStore
        self.hotKeyManager = hotKeyManager
        self.onPreferencesUpdated = onPreferencesUpdated
        self.onAliasesChanged = onAliasesChanged

        let prefs = usageStore.currentPreferences()
        self.hotKeyDisplay = HotKeyManager.formatShortcut(
            keyCode: prefs.hotKeyCode,
            carbonModifiers: prefs.hotKeyModifiers
        )
        self.hotKeyStatus = hotKeyManager.status
        self.showMenuBarIcon = prefs.showMenuBarIcon
        self.launchAtLogin = (SMAppService.mainApp.status == .enabled)
        reloadCatalogAndAliases(catalog)
    }

    public func reloadCatalogAndAliases(_ items: [CatalogItem]) {
        self.catalogItems = items.sorted {
            $0.title.localizedStandardCompare($1.title) == .orderedAscending
        }
        let all = usageStore.allAliasesByItemID()
        var map: [String: String] = [:]
        for item in self.catalogItems {
            if let list = all[item.id], !list.isEmpty {
                map[item.id] = list.joined(separator: ", ")
            }
        }
        self.aliasTexts = map
        self.hotKeyStatus = hotKeyManager.status
    }

    public var filteredItems: [CatalogItem] {
        let q = CatalogItem.normalize(filterQuery)
        return catalogItems.filter { item in
            switch selectedCategory {
            case .all:
                break
            case .withAlias:
                guard let txt = aliasTexts[item.id], !txt.trimmingCharacters(in: .whitespaces).isEmpty else {
                    return false
                }
            case .apps:
                guard item.kind == .application else { return false }
            case .settings:
                guard item.kind == .systemSetting else { return false }
            case .commands:
                guard item.kind == .systemCommand || item.kind == .reicastCommand else { return false }
            }

            if q.isEmpty { return true }
            if item.normalizedTitle.contains(q) { return true }
            if let alias = aliasTexts[item.id]?.lowercased(), alias.contains(q) { return true }
            return FuzzyMatcher.match(query: q, item: item) != nil
        }
    }

    public func updateAlias(for itemID: String, newValue: String) {
        aliasTexts[itemID] = newValue
        usageStore.parseAndSetAliases(newValue, for: itemID)
        // Refresh full map in case an alias was reassigned from another item
        let all = usageStore.allAliasesByItemID()
        for item in catalogItems {
            let joined = (all[item.id] ?? []).joined(separator: ", ")
            if (aliasTexts[item.id] ?? "") != joined && item.id != itemID {
                aliasTexts[item.id] = joined
            }
        }
        onAliasesChanged()
    }

    public func applyHotKey(keyCode: UInt32, carbonModifiers: UInt32) {
        stopRecordingShortcut()
        usageStore.updatePreferences { prefs in
            prefs.hotKeyCode = keyCode
            prefs.hotKeyModifiers = carbonModifiers
        }
        hotKeyDisplay = HotKeyManager.formatShortcut(keyCode: keyCode, carbonModifiers: carbonModifiers)
        hotKeyManager.register(keyCode: keyCode, carbonModifiers: carbonModifiers)
        hotKeyStatus = hotKeyManager.status
        onPreferencesUpdated()
    }

    public func retryHotKey() {
        hotKeyManager.retryCurrentRegistration()
        hotKeyStatus = hotKeyManager.status
        onPreferencesUpdated()
    }

    public func startRecordingShortcut() {
        stopRecordingShortcut()
        isRecordingShortcut = true
        hotKeyManager.unregister()

        recordMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isRecordingShortcut else { return event }
            if Int(event.keyCode) == kVK_Escape {
                self.stopRecordingShortcut()
                self.retryHotKey()
                return nil
            }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard !flags.isEmpty else { return nil }
            let mods = HotKeyManager.carbonModifiers(from: flags)
            self.applyHotKey(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
            return nil
        }
    }

    public func stopRecordingShortcut() {
        isRecordingShortcut = false
        if let monitor = recordMonitor {
            NSEvent.removeMonitor(monitor)
            recordMonitor = nil
        }
    }

    public func setShowMenuBarIcon(_ enabled: Bool) {
        showMenuBarIcon = enabled
        usageStore.updatePreferences { prefs in
            prefs.showMenuBarIcon = enabled
        }
        onPreferencesUpdated()
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    public func resetLearnedHistory() {
        usageStore.resetLearnedHistory()
        didResetHistoryBanner = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            self?.didResetHistoryBanner = false
        }
    }
}

public struct SettingsRootView: View {
    @ObservedObject var viewModel: SettingsViewModel

    public var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            aliasesTab
                .tabItem {
                    Label("Aliases", systemImage: "text.badge.star")
                }

            securityTab
                .tabItem {
                    Label("Security & Privacy", systemImage: "lock.shield")
                }
        }
        .frame(width: 660, height: 500)
        .padding(12)
    }

    private var generalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                GroupBox(label: Label("Global Hotkey", systemImage: "command").font(.headline)) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            Text("Current Shortcut:")
                                .foregroundColor(.secondary)
                            Text(viewModel.isRecordingShortcut ? "Press shortcut…" : viewModel.hotKeyDisplay)
                                .font(.system(.body, design: .monospaced).weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6)
                                        .fill(viewModel.isRecordingShortcut ? Color.accentColor.opacity(0.22) : Color.secondary.opacity(0.15))
                                )

                            statusBadge

                            Spacer()

                            Button(viewModel.isRecordingShortcut ? "Cancel" : "Record Custom…") {
                                if viewModel.isRecordingShortcut {
                                    viewModel.stopRecordingShortcut()
                                    viewModel.retryHotKey()
                                } else {
                                    viewModel.startRecordingShortcut()
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            Text("Quick Presets:")
                                .font(.caption)
                                .foregroundColor(.secondary)

                            Button("Use ⌘Space") {
                                viewModel.applyHotKey(
                                    keyCode: ReicastPreferences.carbonSpaceKeyCode,
                                    carbonModifiers: ReicastPreferences.carbonCmdModifier
                                )
                            }
                            .controlSize(.small)

                            Button("Use ⌥Space") {
                                viewModel.applyHotKey(
                                    keyCode: ReicastPreferences.carbonSpaceKeyCode,
                                    carbonModifiers: ReicastPreferences.carbonOptionModifier
                                )
                            }
                            .controlSize(.small)
                        }

                        if case .conflict(let shortcut) = viewModel.hotKeyStatus {
                            VStack(alignment: .leading, spacing: 8) {
                                Text("\(shortcut) is currently claimed by macOS Spotlight (or another launcher).")
                                    .font(.callout.weight(.medium))
                                    .foregroundColor(.orange)
                                Text("To use ⌘Space for Reicast: open Keyboard Settings → Keyboard Shortcuts… → Spotlight → uncheck \"Show Spotlight search\", then click Retry.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                HStack(spacing: 10) {
                                    Button("Open Keyboard Settings") {
                                        SystemSettingsProvider.openKeyboardShortcutsSettings()
                                    }
                                    Button("Retry \(shortcut)") {
                                        viewModel.retryHotKey()
                                    }
                                }
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.10)))
                        }
                    }
                    .padding(10)
                }

                GroupBox(label: Label("Startup & Appearance", systemImage: "menubar.rectangle").font(.headline)) {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Launch Reicast at Login", isOn: Binding(
                            get: { viewModel.launchAtLogin },
                            set: { viewModel.setLaunchAtLogin($0) }
                        ))
                        Toggle("Show Reicast icon in Menu Bar", isOn: Binding(
                            get: { viewModel.showMenuBarIcon },
                            set: { viewModel.setShowMenuBarIcon($0) }
                        ))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }

                GroupBox(label: Label("Smart Frecency Learning", systemImage: "brain.head.profile").font(.headline)) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Reicast automatically remembers which app, setting, or command you launch for any single-character or short query (stored strictly on-device in ~/Library/Application Support/Reicast).")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        HStack {
                            Button("Reset Learned History") {
                                viewModel.resetLearnedHistory()
                            }
                            if viewModel.didResetHistoryBanner {
                                Text("Learned history cleared (custom aliases preserved).")
                                    .font(.caption)
                                    .foregroundColor(.green)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                }
            }
            .padding(8)
        }
    }

    @ViewBuilder
    private var statusBadge: some View {
        switch viewModel.hotKeyStatus {
        case .registered:
            Text("Active")
                .font(.caption.weight(.semibold))
                .foregroundColor(.green)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.green.opacity(0.16)))
        case .conflict:
            Text("Conflict")
                .font(.caption.weight(.semibold))
                .foregroundColor(.orange)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.orange.opacity(0.16)))
        case .failed:
            Text("Unavailable")
                .font(.caption.weight(.semibold))
                .foregroundColor(.red)
                .padding(.horizontal, 8)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.red.opacity(0.16)))
        }
    }

    private var aliasesTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                TextField("Filter apps, settings, commands, or aliases…", text: $viewModel.filterQuery)
                    .textFieldStyle(.roundedBorder)

                Picker("", selection: $viewModel.selectedCategory) {
                    ForEach(SettingsViewModel.AliasFilterCategory.allCases) { cat in
                        Text(cat.rawValue).tag(cat)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)
            }

            Text("Tip: You can also press ⌘L directly inside the Reicast launcher to assign an alias (e.g. \"c\" for Google Chrome). Separate multiple aliases with commas.")
                .font(.caption)
                .foregroundColor(.secondary)

            List(viewModel.filteredItems) { item in
                HStack(spacing: 12) {
                    Image(nsImage: IconCache.shared.icon(for: item))
                        .resizable()
                        .frame(width: 24, height: 24)

                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(.system(size: 13, weight: .medium))
                        Text(item.kind.displayBadge)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    TextField("Alias (e.g. c)", text: Binding(
                        get: { viewModel.aliasTexts[item.id] ?? "" },
                        set: { viewModel.updateAlias(for: item.id, newValue: $0) }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 140)
                }
                .padding(.vertical, 2)
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
        .padding(8)
    }

    private var securityTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            GroupBox(label: Label("Enterprise & Security-Team Friendly Design", systemImage: "checkmark.shield.fill").font(.headline)) {
                VStack(alignment: .leading, spacing: 12) {
                    securityBullet(
                        title: "Zero Clipboard Functionality",
                        detail: "Reicast contains zero macOS pasteboard API references. It never reads, writes, polls, or stores clipboard history."
                    )
                    securityBullet(
                        title: "Zero Global Keystroke Monitoring",
                        detail: "Global shortcut activation uses Apple's Carbon RegisterEventHotKey API — requiring zero Accessibility or Input Monitoring permissions and making it impossible for Reicast to observe keystrokes in other apps."
                    )
                    securityBullet(
                        title: "100% Local & Offline",
                        detail: "No network connections, telemetry, analytics, accounts, cloud sync, or auto-updater daemons."
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
            Spacer()
            HStack(spacing: 12) {
                Text("Reicast v\(ReicastVersion.current)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Button("Check for Updates…") {
                    SystemCommandProvider.openUpdateCheckPage()
                }
                .controlSize(.small)
                Spacer()
                Text("Native Swift • 100% Local & Offline")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal, 4)
        }
        .padding(8)
    }

    private func securityBullet(title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(.green)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundColor(.secondary)
            }
        }
    }
}

@MainActor
public final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private let viewModel: SettingsViewModel

    public init(viewModel: SettingsViewModel) {
        self.viewModel = viewModel
        let hosting = NSHostingController(rootView: SettingsRootView(viewModel: viewModel))
        let win = NSWindow(contentViewController: hosting)
        win.title = "Reicast Settings — v\(ReicastVersion.current)"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.setContentSize(NSSize(width: 684, height: 524))
        win.center()
        win.isReleasedWhenClosed = false
        super.init(window: win)
        win.delegate = self
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func present(with catalog: [CatalogItem]) {
        viewModel.reloadCatalogAndAliases(catalog)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    public func windowWillClose(_ notification: Notification) {
        if viewModel.isRecordingShortcut {
            viewModel.stopRecordingShortcut()
            viewModel.retryHotKey()
        }
    }
}
