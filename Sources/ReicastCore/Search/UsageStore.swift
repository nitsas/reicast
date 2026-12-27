import Foundation

public struct FrecencyEntry: Codable, Sendable, Equatable {
    public var score: Double
    public var lastUsed: TimeInterval

    public init(score: Double, lastUsed: TimeInterval) {
        self.score = score
        self.lastUsed = lastUsed
    }

    /// Half-life of 14 days keeps frequently used apps durable while still adapting quickly when habits change.
    private static let halfLifeSeconds: Double = 14.0 * 24.0 * 3600.0
    private static let decayLambda: Double = log(2.0) / halfLifeSeconds

    public func decayedScore(at now: TimeInterval) -> Double {
        let elapsed = max(0.0, now - lastUsed)
        return score * exp(-Self.decayLambda * elapsed)
    }

    public mutating func recordUse(weight: Double, at now: TimeInterval) {
        self.score = decayedScore(at: now) + weight
        self.lastUsed = now
    }
}

public struct ReicastPreferences: Codable, Sendable, Equatable {
    /// Default: Space (Carbon kVK_Space = 49) + cmdKey (256)
    public var hotKeyCode: UInt32
    public var hotKeyModifiers: UInt32
    public var showMenuBarIcon: Bool
    public var maxResults: Int

    public static let carbonSpaceKeyCode: UInt32 = 49
    public static let carbonCmdModifier: UInt32 = 256      // cmdKey
    public static let carbonOptionModifier: UInt32 = 2048  // optionKey

    public init(
        hotKeyCode: UInt32 = Self.carbonSpaceKeyCode,
        hotKeyModifiers: UInt32 = Self.carbonCmdModifier,
        showMenuBarIcon: Bool = true,
        maxResults: Int = 12
    ) {
        self.hotKeyCode = hotKeyCode
        self.hotKeyModifiers = hotKeyModifiers
        self.showMenuBarIcon = showMenuBarIcon
        self.maxResults = maxResults
    }
}

private struct PersistedUsageData: Codable {
    var queryFrecency: [String: [String: FrecencyEntry]] = [:]
    var globalFrecency: [String: FrecencyEntry] = [:]
}

public final class UsageStore: @unchecked Sendable {
    private let lock = NSLock()
    private let storageDirectory: URL
    private let saveQueue = DispatchQueue(label: "com.reicast.usagestore.save", qos: .utility)

    /// normalizedAlias -> itemID
    private var aliasToItemID: [String: String] = [:]
    /// itemID -> sorted normalized aliases
    private var itemIDToAliases: [String: [String]] = [:]

    /// normalizedQuery -> [itemID: FrecencyEntry]
    private var queryFrecency: [String: [String: FrecencyEntry]] = [:]
    /// itemID -> FrecencyEntry
    private var globalFrecency: [String: FrecencyEntry] = [:]

    private var preferences: ReicastPreferences = ReicastPreferences()

    private var aliasesURL: URL { storageDirectory.appendingPathComponent("aliases.json") }
    private var usageURL: URL { storageDirectory.appendingPathComponent("usage.json") }
    private var preferencesURL: URL { storageDirectory.appendingPathComponent("preferences.json") }

    public init(storageDirectory: URL? = nil) {
        if let custom = storageDirectory {
            self.storageDirectory = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            self.storageDirectory = appSupport.appendingPathComponent("Reicast", isDirectory: true)
        }
        loadFromDisk()
    }

    // MARK: - Preferences

    public func currentPreferences() -> ReicastPreferences {
        lock.lock()
        defer { lock.unlock() }
        return preferences
    }

    public func updatePreferences(_ transform: (inout ReicastPreferences) -> Void) {
        let snapshot: ReicastPreferences
        lock.lock()
        transform(&preferences)
        snapshot = preferences
        lock.unlock()
        persistPreferences(snapshot)
    }

    // MARK: - Aliases

    public static func normalizeAlias(_ raw: String) -> String {
        CatalogItem.normalize(raw)
    }

    public func aliases(for itemID: String) -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return itemIDToAliases[itemID] ?? []
    }

    public func primaryAlias(for itemID: String) -> String? {
        aliases(for: itemID).first
    }

    public func itemID(forAlias rawAlias: String) -> String? {
        let alias = Self.normalizeAlias(rawAlias)
        guard !alias.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return aliasToItemID[alias]
    }

    public func allAliasesByItemID() -> [String: [String]] {
        lock.lock()
        defer { lock.unlock() }
        return itemIDToAliases
    }

    /// Sets the aliases for an item (accepts comma- or whitespace-separated input when passed via parseAndSetAliases).
    /// Any alias already bound to another item is reassigned cleanly to this item.
    public func setAliases(_ rawAliases: [String], for itemID: String, persistImmediately: Bool = false) {
        let cleaned = Array(
            NSOrderedSet(
                array: rawAliases
                    .map { Self.normalizeAlias($0) }
                    .filter { !$0.isEmpty }
            )
        ) as? [String] ?? []

        let snapshot: [String: String]
        lock.lock()
        // Remove existing aliases pointing to this itemID
        if let oldAliases = itemIDToAliases[itemID] {
            for old in oldAliases where aliasToItemID[old] == itemID {
                aliasToItemID.removeValue(forKey: old)
            }
        }
        itemIDToAliases.removeValue(forKey: itemID)

        // Assign new aliases (stealing from any previous owner if needed)
        for alias in cleaned {
            if let previousOwner = aliasToItemID[alias], previousOwner != itemID {
                itemIDToAliases[previousOwner]?.removeAll { $0 == alias }
                if itemIDToAliases[previousOwner]?.isEmpty == true {
                    itemIDToAliases.removeValue(forKey: previousOwner)
                }
            }
            aliasToItemID[alias] = itemID
        }

        if !cleaned.isEmpty {
            itemIDToAliases[itemID] = cleaned
        }
        snapshot = aliasToItemID
        lock.unlock()

        persistAliases(snapshot, synchronously: persistImmediately)
    }

    public func parseAndSetAliases(_ input: String, for itemID: String, persistImmediately: Bool = false) {
        let parts = input
            .components(separatedBy: CharacterSet(charactersIn: ", "))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        setAliases(parts, for: itemID, persistImmediately: persistImmediately)
    }

    // MARK: - Frecency Learning

    /// Records that the user chose `itemID` after typing `rawQuery`.
    public func recordSelection(query rawQuery: String, itemID: String, now: TimeInterval = Date().timeIntervalSince1970, persistImmediately: Bool = false) {
        let query = CatalogItem.normalize(rawQuery)

        let snapshot: PersistedUsageData
        lock.lock()
        var globalEntry = globalFrecency[itemID] ?? FrecencyEntry(score: 0, lastUsed: now)
        globalEntry.recordUse(weight: 1.0, at: now)
        globalFrecency[itemID] = globalEntry

        if !query.isEmpty {
            // Exact query receives full learning weight (+1.0)
            var exactBucket = queryFrecency[query] ?? [:]
            var exactEntry = exactBucket[itemID] ?? FrecencyEntry(score: 0, lastUsed: now)
            exactEntry.recordUse(weight: 1.0, at: now)
            exactBucket[itemID] = exactEntry
            queryFrecency[query] = exactBucket

            // Shorter prefixes (1..min(query.count-1, 6)) get a gentle hint (+0.28) so typing "chr" -> Chrome
            // also teaches "c" and "ch" to prefer Chrome until overridden by a direct selection for "c".
            let chars = Array(query)
            if chars.count > 1 {
                let maxPrefix = min(chars.count - 1, 6)
                for len in 1...maxPrefix {
                    let prefix = String(chars.prefix(len))
                    var prefixBucket = queryFrecency[prefix] ?? [:]
                    var prefixEntry = prefixBucket[itemID] ?? FrecencyEntry(score: 0, lastUsed: now)
                    prefixEntry.recordUse(weight: 0.28, at: now)
                    prefixBucket[itemID] = prefixEntry
                    queryFrecency[prefix] = prefixBucket
                }
            }
        }

        snapshot = PersistedUsageData(queryFrecency: queryFrecency, globalFrecency: globalFrecency)
        lock.unlock()

        persistUsage(snapshot, synchronously: persistImmediately)
    }

    public func learnedQueryScore(query rawQuery: String, itemID: String, now: TimeInterval = Date().timeIntervalSince1970) -> Double {
        let query = CatalogItem.normalize(rawQuery)
        guard !query.isEmpty else { return 0.0 }
        lock.lock()
        let entry = queryFrecency[query]?[itemID]
        lock.unlock()
        guard let entry else { return 0.0 }
        return entry.decayedScore(at: now)
    }

    public func globalScore(for itemID: String, now: TimeInterval = Date().timeIntervalSince1970) -> Double {
        lock.lock()
        let entry = globalFrecency[itemID]
        lock.unlock()
        guard let entry else { return 0.0 }
        return entry.decayedScore(at: now)
    }

    public func lastUsedTimestamp(for itemID: String) -> TimeInterval? {
        lock.lock()
        defer { lock.unlock() }
        return globalFrecency[itemID]?.lastUsed
    }

    public func resetLearnedHistory(persistImmediately: Bool = false) {
        let snapshot = PersistedUsageData()
        lock.lock()
        queryFrecency.removeAll()
        globalFrecency.removeAll()
        lock.unlock()
        persistUsage(snapshot, synchronously: persistImmediately)
    }

    // MARK: - Persistence

    private func loadFromDisk() {
        let fm = FileManager.default
        if let data = try? Data(contentsOf: aliasesURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            var forward: [String: String] = [:]
            var reverse: [String: [String]] = [:]
            for (rawAlias, itemID) in decoded {
                let alias = Self.normalizeAlias(rawAlias)
                guard !alias.isEmpty else { continue }
                forward[alias] = itemID
                reverse[itemID, default: []].append(alias)
            }
            for key in reverse.keys {
                reverse[key]?.sort()
            }
            self.aliasToItemID = forward
            self.itemIDToAliases = reverse
        }

        if let data = try? Data(contentsOf: usageURL),
           let decoded = try? JSONDecoder().decode(PersistedUsageData.self, from: data) {
            self.queryFrecency = decoded.queryFrecency
            self.globalFrecency = decoded.globalFrecency
        }

        if fm.fileExists(atPath: preferencesURL.path),
           let data = try? Data(contentsOf: preferencesURL),
           let decoded = try? JSONDecoder().decode(ReicastPreferences.self, from: data) {
            self.preferences = decoded
        }
    }

    private func ensureDirectory() {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
    }

    private func persistAliases(_ snapshot: [String: String], synchronously: Bool = false) {
        let url = aliasesURL
        let work = { [weak self] in
            self?.ensureDirectory()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
        if synchronously { work() } else { saveQueue.async(execute: work) }
    }

    private func persistUsage(_ snapshot: PersistedUsageData, synchronously: Bool = false) {
        let url = usageURL
        let work = { [weak self] in
            self?.ensureDirectory()
            let encoder = JSONEncoder()
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
        if synchronously { work() } else { saveQueue.async(execute: work) }
    }

    private func persistPreferences(_ snapshot: ReicastPreferences, synchronously: Bool = false) {
        let url = preferencesURL
        let work = { [weak self] in
            self?.ensureDirectory()
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
        if synchronously { work() } else { saveQueue.async(execute: work) }
    }
}
