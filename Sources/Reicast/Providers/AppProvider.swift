import AppKit
import Foundation
import ReicastCore

@MainActor
public final class IconCache {
    public static let shared = IconCache()

    private var cache: [String: NSImage] = [:]

    public func icon(for item: CatalogItem) -> NSImage {
        if let cached = cache[item.id] {
            return cached
        }

        let image: NSImage
        switch item.kind {
        case .application:
            if let url = item.bundleURL {
                let raw = NSWorkspace.shared.icon(forFile: url.path)
                raw.size = NSSize(width: 32, height: 32)
                image = raw
            } else {
                image = symbolIcon(named: "app.fill", tint: .systemBlue)
            }

        case .systemSetting:
            if let symbol = item.sfSymbolName {
                image = badgedSymbolIcon(named: symbol, background: NSColor(calibratedWhite: 0.30, alpha: 1.0), foreground: .white)
            } else {
                let settingsPath = "/System/Applications/System Settings.app"
                if FileManager.default.fileExists(atPath: settingsPath) {
                    let raw = NSWorkspace.shared.icon(forFile: settingsPath)
                    raw.size = NSSize(width: 32, height: 32)
                    image = raw
                } else {
                    image = badgedSymbolIcon(named: "gearshape.fill", background: .systemGray, foreground: .white)
                }
            }

        case .systemCommand:
            let symbol = item.sfSymbolName ?? "bolt.fill"
            let bg: NSColor
            switch item.id {
            case "cmd:lock-screen":
                bg = NSColor(calibratedRed: 0.92, green: 0.38, blue: 0.24, alpha: 1.0)
            case "cmd:sleep", "cmd:sleep-displays":
                bg = NSColor(calibratedRed: 0.36, green: 0.38, blue: 0.88, alpha: 1.0)
            default:
                bg = NSColor(calibratedRed: 0.26, green: 0.54, blue: 0.86, alpha: 1.0)
            }
            image = badgedSymbolIcon(named: symbol, background: bg, foreground: .white)

        case .reicastCommand:
            let symbol = item.sfSymbolName ?? "sparkles"
            image = badgedSymbolIcon(
                named: symbol,
                background: NSColor(calibratedRed: 0.88, green: 0.27, blue: 0.36, alpha: 1.0),
                foreground: .white
            )
        }

        cache[item.id] = image
        return image
    }

    private func symbolIcon(named name: String, tint: NSColor) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 20, weight: .medium)
        let img = (NSImage(systemSymbolName: name, accessibilityDescription: nil)
            ?? NSImage(systemSymbolName: "app.fill", accessibilityDescription: nil)!)
            .withSymbolConfiguration(config) ?? NSImage(size: NSSize(width: 32, height: 32))
        img.size = NSSize(width: 32, height: 32)
        return img
    }

    private func badgedSymbolIcon(named name: String, background: NSColor, foreground: NSColor) -> NSImage {
        let size = NSSize(width: 32, height: 32)
        let rendered = NSImage(size: size, flipped: false) { rect in
            let inset = rect.insetBy(dx: 2, dy: 2)
            let path = NSBezierPath(roundedRect: inset, xRadius: 7.5, yRadius: 7.5)
            background.setFill()
            path.fill()

            let border = NSBezierPath(roundedRect: inset.insetBy(dx: 0.5, dy: 0.5), xRadius: 7.0, yRadius: 7.0)
            NSColor.white.withAlphaComponent(0.16).setStroke()
            border.lineWidth = 1.0
            border.stroke()

            let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
                .applying(.init(paletteColors: [foreground]))
            if let symbol = (NSImage(systemSymbolName: name, accessibilityDescription: nil)
                ?? NSImage(systemSymbolName: "gearshape.fill", accessibilityDescription: nil))?
                .withSymbolConfiguration(config) {
                let sSize = symbol.size
                let drawRect = NSRect(
                    x: rect.midX - sSize.width / 2.0,
                    y: rect.midY - sSize.height / 2.0,
                    width: sSize.width,
                    height: sSize.height
                )
                symbol.draw(in: drawRect)
            }
            return true
        }
        return rendered
    }
}

@MainActor
public final class AppProvider {
    public var onAppsChanged: (([CatalogItem]) -> Void)?

    private(set) public var apps: [CatalogItem] = []
    private var directoryWatchers: [DispatchSourceFileSystemObject] = []
    private var rescanWorkItem: DispatchWorkItem?
    private let scanQueue = DispatchQueue(label: "com.reicast.appscanner", qos: .userInitiated)
    private let ownBundleID = Bundle.main.bundleIdentifier ?? "com.reicast.app"

    public init() {
        observeWorkspaceNotifications()
        setupDirectoryWatchers()
    }

    public func reload() {
        let ownID = self.ownBundleID
        scanQueue.async { [weak self] in
            let discovered = Self.scanInstalledApplications(excludingBundleID: ownID)
            DispatchQueue.main.async {
                guard let self else { return }
                self.apps = Self.applyRunningState(to: discovered)
                self.onAppsChanged?(self.apps)
            }
        }
    }

    public func refreshRunningStates() {
        apps = Self.applyRunningState(to: apps)
        onAppsChanged?(apps)
    }

    @discardableResult
    public func launchOrSwitch(to item: CatalogItem) -> Bool {
        guard let url = item.bundleURL else { return false }

        // If already running, unhide and activate immediately for zero-lag app switching,
        // and also invoke openApplication so apps with zero open windows reopen their default window.
        if let bid = item.bundleIdentifier {
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
            for app in running {
                if app.isHidden {
                    app.unhide()
                }
                app.activate(options: [.activateAllWindows])
            }
        }

        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: nil)
        return true
    }

    @discardableResult
    public func quitRunningApp(_ item: CatalogItem) -> Bool {
        guard let bid = item.bundleIdentifier else { return false }
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: bid)
        guard !running.isEmpty else { return false }
        var terminatedAny = false
        for app in running {
            if app.terminate() {
                terminatedAny = true
            }
        }
        return terminatedAny
    }

    public func revealInFinder(_ item: CatalogItem) {
        if let url = item.bundleURL {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    // MARK: - Live Updates

    private func observeWorkspaceNotifications() {
        let nc = NSWorkspace.shared.notificationCenter
        let names: [NSNotification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.didActivateApplicationNotification
        ]
        for name in names {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    self?.refreshRunningStates()
                }
            }
        }
    }

    private func setupDirectoryWatchers() {
        let watchedPaths = [
            "/Applications",
            "/Applications/Utilities",
            (NSHomeDirectory() as NSString).appendingPathComponent("Applications")
        ]

        for path in watchedPaths where FileManager.default.fileExists(atPath: path) {
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { continue }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .rename, .delete],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                self?.scheduleDebouncedReload()
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            directoryWatchers.append(source)
        }
    }

    private func scheduleDebouncedReload() {
        rescanWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.reload()
        }
        rescanWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    // MARK: - File System Scanning

    private nonisolated static func applyRunningState(to items: [CatalogItem]) -> [CatalogItem] {
        let runningApps = NSWorkspace.shared.runningApplications
        var runningByBundleID: Set<String> = []
        var runningByPath: Set<String> = []
        let frontmostID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier

        for app in runningApps where app.activationPolicy == .regular {
            if let bid = app.bundleIdentifier {
                runningByBundleID.insert(bid)
            }
            if let url = app.bundleURL {
                runningByPath.insert(url.standardizedFileURL.path)
            }
        }

        return items.map { item in
            var copy = item
            let isRunningByID = item.bundleIdentifier.map { runningByBundleID.contains($0) } ?? false
            let isRunningByURL = item.bundleURL.map { runningByPath.contains($0.standardizedFileURL.path) } ?? false
            copy.isRunning = isRunningByID || isRunningByURL
            copy.isActiveApp = (item.bundleIdentifier != nil && item.bundleIdentifier == frontmostID)
            return copy
        }
    }

    private nonisolated static func scanInstalledApplications(excludingBundleID: String) -> [CatalogItem] {
        let fm = FileManager.default
        let homeApps = (NSHomeDirectory() as NSString).appendingPathComponent("Applications")

        let searchRoots: [String] = [
            "/Applications",
            "/System/Applications",
            "/System/Cryptexes/App/System/Applications",
            homeApps,
            "/System/Library/CoreServices/Applications"
        ]

        var candidateURLs: [URL] = []

        // Explicitly include Finder
        let finderURL = URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        if fm.fileExists(atPath: finderURL.path) {
            candidateURLs.append(finderURL)
        }

        for root in searchRoots where fm.fileExists(atPath: root) {
            collectAppBundles(in: URL(fileURLWithPath: root), depth: 0, maxDepth: 2, into: &candidateURLs)
        }

        var seenIDs = Set<String>()
        var results: [CatalogItem] = []
        results.reserveCapacity(candidateURLs.count)

        for url in candidateURLs {
            let standardized = url.standardizedFileURL
            let bundle = Bundle(url: standardized)
            let bundleID = bundle?.bundleIdentifier

            if bundleID == excludingBundleID || standardized.lastPathComponent == "Reicast.app" {
                continue
            }

            // Deduplicate by bundle identifier (preferring earlier roots like /Applications) or standardized path
            let dedupeKey = bundleID ?? standardized.path
            guard seenIDs.insert(dedupeKey).inserted else { continue }

            let fallbackName = standardized.deletingPathExtension().lastPathComponent
            let localizedInfo = bundle?.localizedInfoDictionary
            let info = bundle?.infoDictionary

            let displayName = (localizedInfo?["CFBundleDisplayName"] as? String)
                ?? (info?["CFBundleDisplayName"] as? String)
                ?? (localizedInfo?["CFBundleName"] as? String)
                ?? (info?["CFBundleName"] as? String)
                ?? fallbackName

            let cleanTitle = displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? fallbackName
                : displayName

            var keywords: [String] = []
            if fallbackName.caseInsensitiveCompare(cleanTitle) != .orderedSame {
                keywords.append(fallbackName)
            }
            if let bid = bundleID, let lastSegment = bid.split(separator: ".").last {
                let seg = String(lastSegment)
                if seg.caseInsensitiveCompare(cleanTitle) != .orderedSame {
                    keywords.append(seg)
                }
            }

            let itemID = "app:\(dedupeKey)"
            let subtitle = standardized.deletingLastPathComponent().path
                .replacingOccurrences(of: NSHomeDirectory(), with: "~")

            results.append(CatalogItem(
                id: itemID,
                title: cleanTitle,
                subtitle: subtitle,
                kind: .application,
                keywords: keywords,
                bundleURL: standardized,
                bundleIdentifier: bundleID
            ))
        }

        return results
    }

    private nonisolated static func collectAppBundles(in dir: URL, depth: Int, maxDepth: Int, into out: inout [URL]) {
        guard depth <= maxDepth else { return }
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey],
            options: [.skipsHiddenFiles]
        ) else {
            return
        }

        for entry in entries {
            let ext = entry.pathExtension.lowercased()
            if ext == "app" {
                out.append(entry)
            } else if depth < maxDepth {
                if let vals = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]),
                   vals.isDirectory == true,
                   vals.isPackage != true {
                    collectAppBundles(in: entry, depth: depth + 1, maxDepth: maxDepth, into: &out)
                }
            }
        }
    }
}
