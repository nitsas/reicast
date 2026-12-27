import Foundation

public struct FuzzyMatchResult: Sendable, Equatable {
    public let score: Double
    public let isExactOrPrefix: Bool

    public init(score: Double, isExactOrPrefix: Bool = false) {
        self.score = score
        self.isExactOrPrefix = isExactOrPrefix
    }
}

public enum FuzzyMatcher {
    /// Scores a normalized lowercase query against a CatalogItem's title, words, acronym, and keywords.
    /// Returns nil when the item does not match.
    public static func match(query rawQuery: String, item: CatalogItem) -> FuzzyMatchResult? {
        let query = CatalogItem.normalize(rawQuery)
        guard !query.isEmpty else { return nil }

        let title = item.normalizedTitle
        guard !title.isEmpty else { return nil }

        // 1. Exact title match
        if title == query {
            return FuzzyMatchResult(score: 260.0, isExactOrPrefix: true)
        }

        // 2. Title prefix match (e.g. "saf" -> "Safari", "disp" -> "Displays")
        if title.hasPrefix(query) {
            let coverage = Double(query.count) / Double(max(title.count, 1))
            return FuzzyMatchResult(score: 210.0 + coverage * 35.0, isExactOrPrefix: true)
        }

        // 3.Exact word match or word-prefix match (e.g. "c" or "chr" -> "Google Chrome")
        for (wordIndex, word) in item.titleWords.enumerated() {
            if word == query {
                let positionPenalty = Double(min(wordIndex, 4)) * 3.0
                return FuzzyMatchResult(score: 195.0 - positionPenalty, isExactOrPrefix: true)
            }
            if word.hasPrefix(query) {
                let coverage = Double(query.count) / Double(max(word.count, 1))
                let positionPenalty = Double(min(wordIndex, 4)) * 4.0
                return FuzzyMatchResult(score: 170.0 + coverage * 20.0 - positionPenalty, isExactOrPrefix: true)
            }
        }

        // 4. Acronym / initials match (e.g. "gc" -> "Google Chrome", "ss" -> "System Settings", "vsc" -> "Visual Studio Code")
        if item.acronym.count >= 2 && query.count >= 2 {
            if item.acronym == query {
                return FuzzyMatchResult(score: 190.0, isExactOrPrefix: true)
            }
            if item.acronym.hasPrefix(query) {
                return FuzzyMatchResult(score: 175.0, isExactOrPrefix: true)
            }
        }

        // For single-character queries, avoid matching random interior letters ("c" matching "Activity Monitor").
        // Only allow title prefix, word prefix, or keyword prefix on 1-char queries.
        if query.count == 1 {
            for kw in item.normalizedKeywords where kw.hasPrefix(query) {
                return FuzzyMatchResult(score: 110.0, isExactOrPrefix: false)
            }
            return nil
        }

        // 5. Multi-word prefix match (e.g. "goo chr" or "goochr" -> "Google Chrome")
        if let multiWordScore = matchAcrossWordPrefixes(query: query, words: item.titleWords) {
            return FuzzyMatchResult(score: multiWordScore, isExactOrPrefix: true)
        }

        // 6. Subsequence / contiguous substring match on title
        var bestScore: Double? = subsequenceScore(query: query, candidate: title, isPrimaryTitle: true)

        // 7. Keyword match (e.g. "monitor" or "resolution" -> "Displays", "wifi" -> "Wi-Fi")
        for kw in item.normalizedKeywords {
            if kw == query {
                bestScore = max(bestScore ?? 0, 155.0)
            } else if kw.hasPrefix(query) {
                let coverage = Double(query.count) / Double(max(kw.count, 1))
                bestScore = max(bestScore ?? 0, 135.0 + coverage * 15.0)
            } else if let kwSub = subsequenceScore(query: query, candidate: kw, isPrimaryTitle: false) {
                bestScore = max(bestScore ?? 0, kwSub)
            }
        }

        if let best = bestScore {
            return FuzzyMatchResult(score: best, isExactOrPrefix: false)
        }
        return nil
    }

    /// Matches concatenated word prefixes like "gchr" -> ["google", "chrome"] or "syset" -> ["system", "settings"].
    private static func matchAcrossWordPrefixes(query: String, words: [String]) -> Double? {
        guard words.count >= 2 else { return nil }
        let qChars = Array(query.replacingOccurrences(of: " ", with: ""))
        guard qChars.count >= 2 else { return nil }
        let wordArrays = words.map { Array($0) }

        func dfs(qIdx: Int, wIdx: Int, matchedWords: Int) -> Bool {
            if qIdx == qChars.count {
                return matchedWords >= 2
            }
            if wIdx >= wordArrays.count {
                return false
            }
            // Option A: skip current word
            if dfs(qIdx: qIdx, wIdx: wIdx + 1, matchedWords: matchedWords) {
                return true
            }
            // Option B: consume 1..k prefix characters from current word
            let word = wordArrays[wIdx]
            var k = 0
            while qIdx + k < qChars.count && k < word.count && qChars[qIdx + k] == word[k] {
                k += 1
                if dfs(qIdx: qIdx + k, wIdx: wIdx + 1, matchedWords: matchedWords + 1) {
                    return true
                }
            }
            return false
        }

        if dfs(qIdx: 0, wIdx: 0, matchedWords: 0) {
            return 168.0
        }
        return nil
    }

    private static func subsequenceScore(query: String, candidate: String, isPrimaryTitle: Bool) -> Double? {
        let q = Array(query)
        let c = Array(candidate)
        guard q.count <= c.count else { return nil }

        // Contiguous substring fast-path bonus
        if let range = candidate.range(of: query) {
            let offset = candidate.distance(from: candidate.startIndex, to: range.lowerBound)
            let base = isPrimaryTitle ? 140.0 : 112.0
            let lengthPenalty = Double(min(c.count - q.count, 30)) * 0.4
            let offsetPenalty = Double(min(offset, 20)) * 1.1
            return max(40.0, base - offsetPenalty - lengthPenalty)
        }

        // Greedy word-boundary-aware subsequence alignment
        var qIdx = 0
        var lastMatchIdx = -2
        var firstMatchIdx = -1
        var consecutiveCount = 0
        var boundaryMatches = 0

        for cIdx in c.indices {
            if qIdx < q.count && c[cIdx] == q[qIdx] {
                if firstMatchIdx == -1 {
                    firstMatchIdx = cIdx
                }
                if cIdx == 0 || !c[cIdx - 1].isLetter && !c[cIdx - 1].isNumber {
                    boundaryMatches += 1
                }
                if cIdx == lastMatchIdx + 1 {
                    consecutiveCount += 1
                }
                lastMatchIdx = cIdx
                qIdx += 1
            }
        }

        guard qIdx == q.count else { return nil }

        let span = (lastMatchIdx - firstMatchIdx + 1)
        let gaps = span - q.count

        // Reject overly scattered accidental matches (e.g. 3 letters spread across 18 characters with no word boundaries)
        if gaps > q.count * 3 && boundaryMatches == 0 && consecutiveCount == 0 {
            return nil
        }

        var score = isPrimaryTitle ? 88.0 : 68.0
        score += Double(consecutiveCount) * 11.0
        score += Double(boundaryMatches) * 13.0
        score -= Double(gaps) * 2.5
        score -= Double(min(firstMatchIdx, 15)) * 1.0
        score -= Double(min(c.count - q.count, 25)) * 0.3

        return score >= 45.0 ? score : nil
    }
}
