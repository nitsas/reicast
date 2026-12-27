import Foundation

public enum MatchReason: Sendable, Equatable {
    case exactAlias(String)
    case prefixAlias(String)
    case learned
    case fuzzy
    case recentOrRunning
}

public struct ScoredCatalogItem: Identifiable, Sendable, Equatable {
    public let item: CatalogItem
    public let score: Double
    public let reason: MatchReason
    public let aliases: [String]

    public var id: String { item.id }

    public init(item: CatalogItem, score: Double, reason: MatchReason, aliases: [String]) {
        self.item = item
        self.score = score
        self.reason = reason
        self.aliases = aliases
    }
}

public struct SearchResponse: Sendable, Equatable {
    public let query: String
    public let calculatorResult: CalculatorResult?
    public let items: [ScoredCatalogItem]

    public init(query: String, calculatorResult: CalculatorResult?, items: [ScoredCatalogItem]) {
        self.query = query
        self.calculatorResult = calculatorResult
        self.items = items
    }
}

public final class SearchEngine: @unchecked Sendable {
    public let usageStore: UsageStore

    public init(usageStore: UsageStore) {
        self.usageStore = usageStore
    }

    public func search(
        query rawQuery: String,
        catalog: [CatalogItem],
        limit: Int = 12,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> SearchResponse {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedQuery = CatalogItem.normalize(trimmed)

        if normalizedQuery.isEmpty {
            let rootItems = rankEmptyQuery(catalog: catalog, limit: limit, now: now)
            return SearchResponse(query: trimmed, calculatorResult: nil, items: rootItems)
        }

        let calcResult = CalculatorEngine.evaluate(trimmed)
        let allAliases = usageStore.allAliasesByItemID()

        var scored: [ScoredCatalogItem] = []
        scored.reserveCapacity(min(catalog.count, 32))

        for item in catalog {
            let itemAliases = allAliases[item.id] ?? []

            // 1. Check custom aliases first
            var matchedExactAlias: String?
            var matchedPrefixAlias: String?
            for alias in itemAliases {
                if alias == normalizedQuery {
                    matchedExactAlias = alias
                    break
                } else if matchedPrefixAlias == nil && alias.hasPrefix(normalizedQuery) {
                    matchedPrefixAlias = alias
                }
            }

            // 2. Check learned affinity for this exact query
            let learnedQuery = usageStore.learnedQueryScore(query: normalizedQuery, itemID: item.id, now: now)
            let globalFrecency = usageStore.globalScore(for: item.id, now: now)

            // 3. Text fuzzy match
            let fuzzy = FuzzyMatcher.match(query: normalizedQuery, item: item)

            // Must match via alias, fuzzy text, or direct learned query
            guard matchedExactAlias != nil || matchedPrefixAlias != nil || fuzzy != nil || learnedQuery > 0.05 else {
                continue
            }

            var totalScore = 0.0
            let reason: MatchReason

            if let exactAlias = matchedExactAlias {
                // Custom exact alias ALWAYS dominates so user aliases ("c" -> Google Chrome) win immediately
                totalScore += 10_000.0
                reason = .exactAlias(exactAlias)
            } else if let prefixAlias = matchedPrefixAlias {
                let coverage = Double(normalizedQuery.count) / Double(max(prefixAlias.count, 1))
                totalScore += 750.0 + coverage * 150.0
                reason = .prefixAlias(prefixAlias)
            } else if learnedQuery >= 0.5 {
                reason = .learned
            } else {
                reason = .fuzzy
            }

            if let fuzzy {
                totalScore += fuzzy.score
            }

            // Learned query affinity: even a single selection (+1.0) adds +450 pts (and scales smoothly via log1p),
            // which decisively promotes the user's preferred app above other prefix contenders (max fuzzy score = 260).
            if learnedQuery > 0 {
                totalScore += 450.0 * log1p(learnedQuery * 1.75)
            }

            // Global frecency tie-breaker (+0..60 pts)
            if globalFrecency > 0 {
                totalScore += 28.0 * log1p(globalFrecency)
            }

            // Slight preference for running apps (fast app switching!) and applications over obscure settings on ties
            if item.isRunning {
                totalScore += 14.0
            }
            if item.kind == .application {
                totalScore += 6.0
            }

            scored.append(ScoredCatalogItem(
                item: item,
                score: totalScore,
                reason: reason,
                aliases: itemAliases
            ))
        }

        scored.sort { a, b in
            if abs(a.score - b.score) > 0.001 {
                return a.score > b.score
            }
            if a.item.isRunning != b.item.isRunning {
                return a.item.isRunning && !b.item.isRunning
            }
            return a.item.title.localizedStandardCompare(b.item.title) == .orderedAscending
        }

        if scored.count > limit {
            scored.removeSubrange(limit..<scored.count)
        }

        return SearchResponse(query: trimmed, calculatorResult: calcResult, items: scored)
    }

    /// Empty query view: highlights frequently/recently used items and currently running apps for instant app switching.
    private func rankEmptyQuery(catalog: [CatalogItem], limit: Int, now: TimeInterval) -> [ScoredCatalogItem] {
        let allAliases = usageStore.allAliasesByItemID()
        var candidates: [ScoredCatalogItem] = []

        for item in catalog {
            let global = usageStore.globalScore(for: item.id, now: now)
            let aliases = allAliases[item.id] ?? []

            guard global > 0.01 || item.isRunning || !aliases.isEmpty else {
                continue
            }

            var score = 0.0
            if global > 0 {
                score += 200.0 * log1p(global)
                if let lastUsed = usageStore.lastUsedTimestamp(for: item.id) {
                    // Mild recency tie-breaker
                    let hoursAgo = max(0.0, (now - lastUsed) / 3600.0)
                    score += 40.0 / (1.0 + hoursAgo * 0.25)
                }
            }
            if item.isRunning && !item.isActiveApp {
                score += 85.0
            } else if item.isRunning {
                score += 45.0
            }
            if !aliases.isEmpty {
                score += 30.0
            }

            candidates.append(ScoredCatalogItem(
                item: item,
                score: score,
                reason: .recentOrRunning,
                aliases: aliases
            ))
        }

        candidates.sort { a, b in
            if abs(a.score - b.score) > 0.001 {
                return a.score > b.score
            }
            return a.item.title.localizedStandardCompare(b.item.title) == .orderedAscending
        }

        // Fallback on fresh launch if few running/used apps
        if candidates.count < limit {
            let existingIDs = Set(candidates.map(\.id))
            let remaining = catalog
                .filter { !existingIDs.contains($0.id) && ($0.kind == .application || $0.kind == .systemCommand) }
                .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
            for item in remaining.prefix(limit - candidates.count) {
                candidates.append(ScoredCatalogItem(
                    item: item,
                    score: 1.0,
                    reason: .recentOrRunning,
                    aliases: allAliases[item.id] ?? []
                ))
            }
        }

        return Array(candidates.prefix(limit))
    }
}
