import AppKit
import Darwin
import Foundation
import IOKit.pwr_mgt
import ReicastCore

public enum SystemCommandProvider {
    public static let lockScreenID = "cmd:lock-screen"
    public static let sleepID = "cmd:sleep"
    public static let sleepDisplaysID = "cmd:sleep-displays"
    public static let screenSaverID = "cmd:screen-saver"
    public static let openTrashID = "cmd:open-trash"
    public static let checkForUpdatesID = "reicast:check-updates"
    public static let reicastSettingsID = "reicast:settings"
    public static let reloadAppsID = "reicast:reload-apps"

    public static func builtInCommands() -> [CatalogItem] {
        [
            CatalogItem(
                id: lockScreenID,
                title: "Lock Screen",
                subtitle: "Immediately lock this Mac",
                kind: .systemCommand,
                keywords: ["lock", "security", "away", "screen lock"],
                sfSymbolName: "lock.fill"
            ),
            CatalogItem(
                id: sleepID,
                title: "Sleep",
                subtitle: "Put this Mac to sleep",
                kind: .systemCommand,
                keywords: ["sleep", "suspend", "nap", "power"],
                sfSymbolName: "moon.zzz.fill"
            ),
            CatalogItem(
                id: sleepDisplaysID,
                title: "Sleep Displays",
                subtitle: "Turn off displays immediately",
                kind: .systemCommand,
                keywords: ["turn off screen", "display sleep", "monitor off", "blank screen"],
                sfSymbolName: "display.trianglebadge.exclamationmark"
            ),
            CatalogItem(
                id: screenSaverID,
                title: "Start Screen Saver",
                subtitle: "Activate the macOS screen saver",
                kind: .systemCommand,
                keywords: ["screensaver"],
                sfSymbolName: "sparkles.tv.fill"
            ),
            CatalogItem(
                id: openTrashID,
                title: "Open Trash",
                subtitle: "Open Trash in Finder",
                kind: .systemCommand,
                keywords: ["bin", "trash", "recycle"],
                sfSymbolName: "trash.fill"
            ),
            CatalogItem(
                id: reicastSettingsID,
                title: "Reicast Settings",
                subtitle: "Configure hotkey, custom aliases, and startup",
                kind: .reicastCommand,
                keywords: ["preferences", "aliases", "hotkey", "shortcut", "reicast"],
                sfSymbolName: "slider.horizontal.3"
            ),
            CatalogItem(
                id: checkForUpdatesID,
                title: "Check for Updates",
                subtitle: "Check in your browser if a newer Reicast release is available",
                kind: .reicastCommand,
                keywords: ["update", "upgrade", "version", "release", "new"],
                sfSymbolName: "arrow.down.circle.fill"
            ),
            CatalogItem(
                id: reloadAppsID,
                title: "Reload Applications",
                subtitle: "Rescan installed applications",
                kind: .reicastCommand,
                keywords: ["refresh", "reindex", "rescan"],
                sfSymbolName: "arrow.clockwise"
            )
        ]
    }

    @MainActor
    public static func execute(
        _ item: CatalogItem,
        openSettings: @escaping () -> Void,
        reloadApps: @escaping () -> Void
    ) {
        switch item.id {
        case lockScreenID:
            // Slight 30ms delay lets the Reicast panel hide cleanly before macOS snapshots the lock screen
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) {
                lockScreenNow()
            }

        case sleepID:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                sleepSystemNow()
            }

        case sleepDisplaysID:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                runPMSet(argument: "displaysleepnow")
            }

        case screenSaverID:
            let url = URL(fileURLWithPath: "/System/Library/CoreServices/ScreenSaverEngine.app")
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil)

        case openTrashID:
            let trashURL = URL(fileURLWithPath: (NSHomeDirectory() as NSString).appendingPathComponent(".Trash"))
            NSWorkspace.shared.open(trashURL)

        case reicastSettingsID:
            openSettings()

        case checkForUpdatesID:
            openUpdateCheckPage()

        case reloadAppsID:
            reloadApps()

        default:
            break
        }
    }

    /// Delegates update checking to the user's default web browser so Reicast itself stays 100% offline.
    public static func openUpdateCheckPage() {
        var components = URLComponents(string: "https://nitsas.github.io/reicast/")
        components?.queryItems = [URLQueryItem(name: "installed", value: ReicastVersion.current)]
        if let url = components?.url {
            NSWorkspace.shared.open(url)
        }
    }

    /// Locks the screen natively using login.framework without requiring Accessibility or keystroke synthesis.
    private static func lockScreenNow() {
        typealias LockFn = @convention(c) () -> Void
        if let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
           let sym = dlsym(handle, "SACLockScreenImmediate") {
            let lockFn = unsafeBitCast(sym, to: LockFn.self)
            lockFn()
            return
        }
        runPMSet(argument: "displaysleepnow")
    }

    /// Puts the Mac to sleep natively via IOKit power management (with `/usr/bin/pmset sleepnow` fallback).
    private static func sleepSystemNow() {
        let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
        if port != 0 {
            let kr = IOPMSleepSystem(port)
            IOServiceClose(port)
            if kr == kIOReturnSuccess {
                return
            }
        }
        runPMSet(argument: "sleepnow")
    }

    private static func runPMSet(argument: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = [argument]
        try? process.run()
    }
}
