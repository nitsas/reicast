import AppKit
import Foundation
import ReicastCore

public enum SystemSettingsProvider {
    private struct CuratedPane {
        let title: String
        let extensionID: String
        let symbol: String
        let keywords: [String]
    }

    private static let curatedPanes: [CuratedPane] = [
        CuratedPane(
            title: "Displays",
            extensionID: "com.apple.Displays-Settings.extension",
            symbol: "display",
            keywords: ["monitor", "screen", "resolution", "refresh rate", "night shift", "brightness", "arrangement", "external display"]
        ),
        CuratedPane(
            title: "Sound",
            extensionID: "com.apple.Sound-Settings.extension",
            symbol: "speaker.wave.3.fill",
            keywords: ["audio", "volume", "microphone", "speakers", "headphones", "input", "output"]
        ),
        CuratedPane(
            title: "Bluetooth",
            extensionID: "com.apple.BluetoothSettings",
            symbol: "dot.radiowaves.left.and.right",
            keywords: ["airpods", "wireless", "pair", "devices", "headphones"]
        ),
        CuratedPane(
            title: "Wi-Fi",
            extensionID: "com.apple.wifi-settings-extension",
            symbol: "wifi",
            keywords: ["wifi", "wireless", "internet", "hotspot", "network"]
        ),
        CuratedPane(
            title: "Network",
            extensionID: "com.apple.Network-Settings.extension",
            symbol: "network",
            keywords: ["ethernet", "dns", "firewall", "ip", "proxy", "lan"]
        ),
        CuratedPane(
            title: "VPN",
            extensionID: "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension",
            symbol: "network.badge.shield.half.filled",
            keywords: ["tunnel", "wireguard", "ipsec", "corporate network"]
        ),
        CuratedPane(
            title: "Battery",
            extensionID: "com.apple.Battery-Settings.extension",
            symbol: "battery.100",
            keywords: ["power", "energy", "low power mode", "charging", "battery health"]
        ),
        CuratedPane(
            title: "Keyboard",
            extensionID: "com.apple.Keyboard-Settings.extension",
            symbol: "keyboard",
            keywords: ["shortcuts", "key repeat", "modifier keys", "input sources", "dictation", "spotlight shortcut"]
        ),
        CuratedPane(
            title: "Trackpad",
            extensionID: "com.apple.Trackpad-Settings.extension",
            symbol: "rectangle.and.hand.point.up.left.filled",
            keywords: ["gestures", "tap to click", "scroll", "force click"]
        ),
        CuratedPane(
            title: "Mouse",
            extensionID: "com.apple.Mouse-Settings.extension",
            symbol: "computermouse.fill",
            keywords: ["pointer", "tracking speed", "scroll"]
        ),
        CuratedPane(
            title: "Appearance",
            extensionID: "com.apple.Appearance-Settings.extension",
            symbol: "circle.lefthalf.filled",
            keywords: ["dark mode", "light mode", "theme", "accent color"]
        ),
        CuratedPane(
            title: "Wallpaper",
            extensionID: "com.apple.Wallpaper-Settings.extension",
            symbol: "photo.on.rectangle",
            keywords: ["desktop picture", "background"]
        ),
        CuratedPane(
            title: "Desktop & Dock",
            extensionID: "com.apple.Desktop-Settings.extension",
            symbol: "dock.rectangle",
            keywords: ["dock", "stage manager", "mission control", "widgets", "hot corners", "windows"]
        ),
        CuratedPane(
            title: "Control Center",
            extensionID: "com.apple.ControlCenter-Settings.extension",
            symbol: "switch.2",
            keywords: ["menu bar", "modules"]
        ),
        CuratedPane(
            title: "Notifications",
            extensionID: "com.apple.Notifications-Settings.extension",
            symbol: "bell.badge.fill",
            keywords: ["alerts", "banners", "badges"]
        ),
        CuratedPane(
            title: "Focus",
            extensionID: "com.apple.Focus-Settings.extension",
            symbol: "moon.fill",
            keywords: ["do not disturb", "dnd", "work focus", "sleep focus"]
        ),
        CuratedPane(
            title: "Screen Time",
            extensionID: "com.apple.Screen-Time-Settings.extension",
            symbol: "hourglass",
            keywords: ["app limits", "downtime", "usage"]
        ),
        CuratedPane(
            title: "General",
            extensionID: "com.apple.systempreferences.GeneralSettings",
            symbol: "gearshape.fill",
            keywords: ["system settings", "preferences"]
        ),
        CuratedPane(
            title: "About",
            extensionID: "com.apple.SystemProfiler.AboutExtension",
            symbol: "laptopcomputer",
            keywords: ["about this mac", "serial number", "chip", "ram", "macos version"]
        ),
        CuratedPane(
            title: "Software Update",
            extensionID: "com.apple.Software-Update-Settings.extension",
            symbol: "arrow.triangle.2.circlepath",
            keywords: ["macos update", "upgrade", "system update"]
        ),
        CuratedPane(
            title: "Storage",
            extensionID: "com.apple.settings.Storage",
            symbol: "internaldrive.fill",
            keywords: ["disk space", "ssd", "free space"]
        ),
        CuratedPane(
            title: "AirDrop & Handoff",
            extensionID: "com.apple.AirDrop-Handoff-Settings.extension",
            symbol: "airplayaudio",
            keywords: ["continuity", "airplay receiver"]
        ),
        CuratedPane(
            title: "Login Items & Extensions",
            extensionID: "com.apple.LoginItems-Settings.extension",
            symbol: "person.badge.key.fill",
            keywords: ["startup apps", "background items", "launch at login"]
        ),
        CuratedPane(
            title: "Privacy & Security",
            extensionID: "com.apple.settings.PrivacySecurity.extension",
            symbol: "hand.raised.fill",
            keywords: ["permissions", "filevault", "camera", "microphone", "screen recording", "accessibility", "full disk access"]
        ),
        CuratedPane(
            title: "Lock Screen Settings",
            extensionID: "com.apple.Lock-Screen-Settings.extension",
            symbol: "lock.display",
            keywords: ["require password", "turn display off", "screen saver timeout"]
        ),
        CuratedPane(
            title: "Touch ID & Password",
            extensionID: "com.apple.Touch-ID-Settings.extension",
            symbol: "touchid",
            keywords: ["fingerprint", "login password", "apple watch unlock"]
        ),
        CuratedPane(
            title: "Users & Groups",
            extensionID: "com.apple.Users-Groups-Settings.extension",
            symbol: "person.2.fill",
            keywords: ["accounts", "admin", "guest"]
        ),
        CuratedPane(
            title: "Accessibility",
            extensionID: "com.apple.Accessibility-Settings.extension",
            symbol: "accessibility",
            keywords: ["zoom", "voiceover", "reduce motion", "contrast"]
        ),
        CuratedPane(
            title: "Language & Region",
            extensionID: "com.apple.Localization-Settings.extension",
            symbol: "globe",
            keywords: ["locale", "region", "temperature unit"]
        ),
        CuratedPane(
            title: "Date & Time",
            extensionID: "com.apple.Date-Time-Settings.extension",
            symbol: "clock.fill",
            keywords: ["timezone", "clock", "24-hour"]
        ),
        CuratedPane(
            title: "Sharing",
            extensionID: "com.apple.Sharing-Settings.extension",
            symbol: "person.crop.circle.badge.checkmark",
            keywords: ["computer name", "hostname", "file sharing", "screen sharing", "ssh", "remote login"]
        ),
        CuratedPane(
            title: "Time Machine",
            extensionID: "com.apple.Time-Machine-Settings.extension",
            symbol: "clock.arrow.circlepath",
            keywords: ["backup", "restore"]
        ),
        CuratedPane(
            title: "Printers & Scanners",
            extensionID: "com.apple.Print-Scan-Settings.extension",
            symbol: "printer.fill",
            keywords: ["print", "scanner"]
        ),
        CuratedPane(
            title: "Internet Accounts",
            extensionID: "com.apple.Internet-Accounts-Settings.extension",
            symbol: "at",
            keywords: ["mail", "calendar", "google", "exchange"]
        ),
        CuratedPane(
            title: "Apple Account",
            extensionID: "com.apple.systempreferences.AppleIDSettings",
            symbol: "apple.logo",
            keywords: ["apple id", "icloud"]
        ),
        CuratedPane(
            title: "Wallet & Apple Pay",
            extensionID: "com.apple.WalletSettingsExtension",
            symbol: "creditcard.fill",
            keywords: ["cards", "apple pay"]
        ),
        CuratedPane(
            title: "Device Management",
            extensionID: "com.apple.Profiles-Settings.extension",
            symbol: "checkmark.shield.fill",
            keywords: ["profiles", "mdm", "work profile"]
        ),
        CuratedPane(
            title: "Spotlight Settings",
            extensionID: "com.apple.Spotlight-Settings.extension",
            symbol: "magnifyingglass",
            keywords: ["spotlight", "search categories"]
        ),
        CuratedPane(
            title: "Siri",
            extensionID: "com.apple.Siri-Settings.extension",
            symbol: "mic.circle.fill",
            keywords: ["apple intelligence", "voice assistant"]
        ),
        CuratedPane(
            title: "Game Controllers",
            extensionID: "com.apple.Game-Controller-Settings.extension",
            symbol: "gamecontroller.fill",
            keywords: ["gamepad", "bluetooth controller"]
        ),
        CuratedPane(
            title: "Startup Disk",
            extensionID: "com.apple.Startup-Disk-Settings.extension",
            symbol: "externaldrive.fill",
            keywords: ["boot disk"]
        ),
        CuratedPane(
            title: "Transfer or Reset",
            extensionID: "com.apple.Transfer-Reset-Settings.extension",
            symbol: "arrow.counterclockwise.circle.fill",
            keywords: ["migration assistant", "erase all content"]
        )
    ]

    public static func loadSettingsItems() -> [CatalogItem] {
        var items: [CatalogItem] = []
        var knownExtensionIDs = Set<String>()

        for pane in curatedPanes {
            knownExtensionIDs.insert(pane.extensionID)
            let url = URL(string: "x-apple.systempreferences:\(pane.extensionID)")
            items.append(CatalogItem(
                id: "setting:\(pane.extensionID)",
                title: pane.title,
                subtitle: "System Settings",
                kind: .systemSetting,
                keywords: pane.keywords + ["settings", "preferences"],
                targetURL: url,
                sfSymbolName: pane.symbol
            ))
        }

        // Dynamically discover any additional OS settings extensions supporting x-apple.systempreferences:
        let extDir = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions")
        if let entries = try? FileManager.default.contentsOfDirectory(
            at: extDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) {
            for url in entries where url.pathExtension == "appex" {
                guard let bundle = Bundle(url: url),
                      let bid = bundle.bundleIdentifier,
                      !knownExtensionIDs.contains(bid),
                      let info = bundle.infoDictionary,
                      let exAttrs = info["EXAppExtensionAttributes"] as? [String: Any],
                      (exAttrs["EXExtensionPointIdentifier"] as? String) == "com.apple.Settings.extension.ui",
                      let settingsAttrs = exAttrs["SettingsExtensionAttributes"] as? [String: Any],
                      (settingsAttrs["allowsXAppleSystemPreferencesURLScheme"] as? Bool) == true else {
                    continue
                }

                let rawName = (bundle.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
                    ?? (info["CFBundleDisplayName"] as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                let cleanedName = cleanExtensionDisplayName(rawName)
                guard !cleanedName.isEmpty else { continue }

                knownExtensionIDs.insert(bid)
                items.append(CatalogItem(
                    id: "setting:\(bid)",
                    title: cleanedName,
                    subtitle: "System Settings",
                    kind: .systemSetting,
                    keywords: ["settings", "preferences"],
                    targetURL: URL(string: "x-apple.systempreferences:\(bid)"),
                    sfSymbolName: "gearshape.fill"
                ))
            }
        }

        return items
    }

    public static func openSetting(_ item: CatalogItem) -> Bool {
        if let url = item.targetURL {
            return NSWorkspace.shared.open(url)
        }
        return false
    }

    public static func openKeyboardShortcutsSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func cleanExtensionDisplayName(_ raw: String) -> String {
        var name = raw
        for suffix in ["SettingsExtension", "Extension", "Settings"] where name.count > suffix.count && name.hasSuffix(suffix) {
            name = String(name.dropLast(suffix.count))
        }
        // Split camelCase if unspaced (e.g. "InternetAccounts" -> "Internet Accounts")
        var out = ""
        let chars = Array(name)
        for i in chars.indices {
            if i > 0 && chars[i - 1].isLowercase && chars[i].isUppercase {
                out.append(" ")
            }
            out.append(chars[i])
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
