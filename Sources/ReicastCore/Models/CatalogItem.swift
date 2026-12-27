import Foundation

public enum CatalogItemKind: String, Codable, Sendable, CaseIterable {
    case application
    case systemSetting
    case systemCommand
    case reicastCommand

    public var displayBadge: String {
        switch self {
        case .application:
            return "Application"
        case .systemSetting:
            return "System Settings"
        case .systemCommand:
            return "System"
        case .reicastCommand:
            return "Reicast"
        }
    }
}

public struct CatalogItem: Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let kind: CatalogItemKind
    public let keywords: [String]
    public let bundleURL: URL?
    public let bundleIdentifier: String?
    public let targetURL: URL?
    public let sfSymbolName: String?
    public var isRunning: Bool
    public var isActiveApp: Bool

    // Precomputed normalized fields for sub-millisecond matching
    public let normalizedTitle: String
    public let titleWords: [String]
    public let acronym: String
    public let normalizedKeywords: [String]

    public init(
        id: String,
        title: String,
        subtitle: String,
        kind: CatalogItemKind,
        keywords: [String] = [],
        bundleURL: URL? = nil,
        bundleIdentifier: String? = nil,
        targetURL: URL? = nil,
        sfSymbolName: String? = nil,
        isRunning: Bool = false,
        isActiveApp: Bool = false
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.kind = kind
        self.keywords = keywords
        self.bundleURL = bundleURL
        self.bundleIdentifier = bundleIdentifier
        self.targetURL = targetURL
        self.sfSymbolName = sfSymbolName
        self.isRunning = isRunning
        self.isActiveApp = isActiveApp

        let lowered = Self.normalize(title)
        self.normalizedTitle = lowered
        let words = Self.extractWords(from: title)
        self.titleWords = words
        self.acronym = String(words.compactMap { $0.first })
        self.normalizedKeywords = keywords.map { Self.normalize($0) }.filter { !$0.isEmpty }
    }

    public static func normalize(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// Splits both on whitespace/punctuation and camelCase transitions (e.g. "WhatsApp" -> ["whats", "app"], "Google Chrome" -> ["google", "chrome"]).
    public static func extractWords(from text: String) -> [String] {
        var words: [String] = []
        var current = ""
        let scalars = Array(text)

        for i in scalars.indices {
            let ch = scalars[i]
            if ch.isLetter || ch.isNumber {
                if i > 0 {
                    let prev = scalars[i - 1]
                    let isCamelTransition = prev.isLowercase && ch.isUppercase
                    let isAcronymToWord = i + 1 < scalars.count && prev.isUppercase && ch.isUppercase && scalars[i + 1].isLowercase
                    if (isCamelTransition || isAcronymToWord) && !current.isEmpty {
                        words.append(normalize(current))
                        current = ""
                    }
                }
                current.append(ch)
            } else {
                if !current.isEmpty {
                    words.append(normalize(current))
                    current = ""
                }
            }
        }
        if !current.isEmpty {
            words.append(normalize(current))
        }
        return words.filter { !$0.isEmpty }
    }
}
