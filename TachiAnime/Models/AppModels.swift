import Foundation

enum ExtensionRuntime: String, Codable, Hashable {
    case tachianimeJS = "tachianime-js"
    case mangayomiJS = "mangayomi-js"
    case companionBridge = "bridge"
    case mangayomiDart = "mangayomi-dart"
    case aniyomiApk = "aniyomi-apk"

    var isRunnableOnIOS: Bool {
        self == .tachianimeJS || self == .mangayomiJS || self == .companionBridge
    }

    var badgeLabel: String {
        switch self {
        case .tachianimeJS: return "JS"
        case .mangayomiJS: return "MANGAYOMI JS"
        case .companionBridge: return "BRIDGE"
        case .mangayomiDart: return "DART ONLY"
        case .aniyomiApk: return "APK ONLY"
        }
    }
}

enum LibraryCategory: String, Codable, CaseIterable, Identifiable {
    case watching = "watching"
    case plan = "plan"
    case completed = "completed"
    case onHold = "on_hold"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .watching: return "Watching"
        case .plan: return "Plan to Watch"
        case .completed: return "Completed"
        case .onHold: return "On Hold"
        }
    }
}

struct LanguageMeta: Hashable, Identifiable {
    let code: String
    let name: String
    let nativeName: String
    let badge: String
    let sortOrder: Int

    var id: String { code }
}

enum LanguageCatalog {
    static let allKnown: [LanguageMeta] = [
        LanguageMeta(code: "en", name: "English", nativeName: "English", badge: "EN", sortOrder: 0),
        LanguageMeta(code: "ar", name: "Arabic", nativeName: "العربية", badge: "AR", sortOrder: 1),
        LanguageMeta(code: "fr", name: "French", nativeName: "Français", badge: "FR", sortOrder: 2),
        LanguageMeta(code: "it", name: "Italian", nativeName: "Italiano", badge: "IT", sortOrder: 3),
        LanguageMeta(code: "multi", name: "Multi-Language", nativeName: "All", badge: "MULTI", sortOrder: 4),
        LanguageMeta(code: "ja", name: "Japanese", nativeName: "日本語", badge: "JA", sortOrder: 5),
        LanguageMeta(code: "es", name: "Spanish", nativeName: "Español", badge: "ES", sortOrder: 6),
        LanguageMeta(code: "de", name: "German", nativeName: "Deutsch", badge: "DE", sortOrder: 7),
        LanguageMeta(code: "pt", name: "Portuguese", nativeName: "Português", badge: "PT", sortOrder: 8),
        LanguageMeta(code: "ko", name: "Korean", nativeName: "한국어", badge: "KO", sortOrder: 9),
        LanguageMeta(code: "zh", name: "Chinese", nativeName: "中文", badge: "ZH", sortOrder: 10),
        LanguageMeta(code: "ru", name: "Russian", nativeName: "Русский", badge: "RU", sortOrder: 11),
        LanguageMeta(code: "id", name: "Indonesian", nativeName: "Bahasa Indonesia", badge: "ID", sortOrder: 12),
        LanguageMeta(code: "tr", name: "Turkish", nativeName: "Türkçe", badge: "TR", sortOrder: 13),
    ]

    private static let lookup: [String: LanguageMeta] = Dictionary(
        uniqueKeysWithValues: allKnown.map { ($0.code, $0) }
    )

    static func normalize(_ raw: String?) -> String {
        let s = (raw ?? "multi").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty || s == "all" || s == "multi" || s == "other" { return "multi" }
        if s.hasPrefix("pt") { return "pt" }
        if s.hasPrefix("zh") { return "zh" }
        if s.hasPrefix("es") { return "es" }
        if s.hasPrefix("fr") { return "fr" }
        if s.hasPrefix("en") { return "en" }
        if s.hasPrefix("ja") || s == "jp" { return "ja" }
        if s.hasPrefix("ar") { return "ar" }
        if s.hasPrefix("de") { return "de" }
        if s.hasPrefix("it") { return "it" }
        if s.hasPrefix("ko") { return "ko" }
        return String(s.split(separator: "-").first ?? Substring(s))
    }

    static func get(_ code: String) -> LanguageMeta {
        let norm = normalize(code)
        return lookup[norm] ?? LanguageMeta(
            code: norm,
            name: norm.uppercased(),
            nativeName: norm.uppercased(),
            badge: String(norm.uppercased().prefix(4)),
            sortOrder: 99
        )
    }
}

struct StoredRepo: Codable, Identifiable, Hashable {
    var id: String { url }
    let url: String
    var name: String
    var format: String
    var extensionCount: Int
    var lastSyncedAt: TimeInterval
    var error: String?
}

struct RepoExtensionItem: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let lang: String
    let version: String
    let description: String
    let baseUrl: String
    let apiUrl: String?
    let scriptUrl: String
    let iconUrl: String?
    let runtime: ExtensionRuntime
    let repoUrl: String
    let repoName: String
    let nsfw: Bool
}

struct InstalledJSExtension: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let lang: String
    let version: String
    let description: String
    let baseUrl: String
    let apiUrl: String?
    let scriptUrl: String
    let iconUrl: String?
    let runtime: ExtensionRuntime
    let repoUrl: String
    let cachedScript: String
    let installedAt: TimeInterval
}

struct AnimeItem: Identifiable, Hashable {
    let id: String
    let title: String
    let coverUrl: String
    var bannerUrl: String? = nil
    var rating: String? = nil
    var year: String? = nil
    var status: String? = nil
    var episodeCount: Int? = nil
    var subOrDub: String? = nil
}

struct EpisodeItem: Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    var thumbnailUrl: String? = nil
    var duration: String? = nil
    var aired: String? = nil
}

struct AnimeDetail: Identifiable, Hashable {
    let id: String
    let title: String
    let coverUrl: String
    var bannerUrl: String? = nil
    var synopsis: String = ""
    var genres: [String] = []
    var studio: String? = nil
    var rating: String? = nil
    var year: String? = nil
    var status: String? = nil
    var episodes: [EpisodeItem] = []
}

struct SubtitleItem: Hashable, Identifiable {
    var id: String { "\(lang)-\(url)" }
    let url: String
    let lang: String
}

struct AudioTrackItem: Hashable, Identifiable {
    var id: String { "\(lang)-\(url)" }
    let url: String
    let lang: String
}

struct VideoStream: Identifiable, Hashable {
    var id: String { "\(server)-\(quality)-\(url)" }
    let url: String
    let quality: String
    let server: String
    let isHls: Bool
    var headers: [String: String] = [:]
    var subtitles: [SubtitleItem] = []
    var audioTracks: [AudioTrackItem] = []
}

struct PagedAnimeResult {
    let items: [AnimeItem]
    let hasNextPage: Bool
}

struct LibraryEntry: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    let sourceId: String
    let sourceName: String
    let sourceLang: String
    let animeId: String
    let title: String
    let coverUrl: String
    var category: LibraryCategory
    var totalEpisodes: Int
    var latestEpisodeNumber: Int
    var latestEpisodeTitle: String
    var latestEpisodeId: String
    var updatedAt: TimeInterval
}

struct WatchHistoryEntry: Codable, Identifiable, Hashable {
    var id: String { key }
    let key: String
    let sourceId: String
    let sourceName: String
    let sourceLang: String
    let animeId: String
    let animeTitle: String
    let animeCover: String
    let episodeId: String
    let episodeNumber: Int
    let episodeTitle: String
    var positionSeconds: Double
    var durationSeconds: Double
    var completed: Bool
    var updatedAt: TimeInterval
}

protocol UnifiedAnimeSource: AnyObject {
    var id: String { get }
    var name: String { get }
    var lang: String { get }
    var version: String { get }
    var description: String { get }
    var baseUrl: String { get }
    var iconUrl: String? { get }
    var isInstalledExtension: Bool { get }
    var runtime: ExtensionRuntime { get }

    func getPopular(page: Int) async throws -> PagedAnimeResult
    func getLatest(page: Int) async throws -> PagedAnimeResult
    func search(query: String, page: Int) async throws -> PagedAnimeResult
    func getDetails(animeId: String) async throws -> AnimeDetail
    func getVideoStreams(episodeId: String, animeId: String) async throws -> [VideoStream]
    func getAnimeWebUrl(animeId: String) -> String
    func getEpisodeWebUrl(episodeId: String, animeId: String) -> String
}

extension UnifiedAnimeSource {
    func getAnimeWebUrl(animeId: String) -> String {
        if animeId.lowercased().hasPrefix("http") { return animeId }
        if baseUrl.lowercased().hasPrefix("http") && animeId.hasPrefix("/") {
            return baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + animeId
        }
        return baseUrl
    }

    func getEpisodeWebUrl(episodeId: String, animeId: String) -> String {
        if episodeId.lowercased().hasPrefix("http") { return episodeId }
        if baseUrl.lowercased().hasPrefix("http") && episodeId.hasPrefix("/") {
            return baseUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + episodeId
        }
        return getAnimeWebUrl(animeId: animeId)
    }
}

struct SourceBox: Identifiable, Hashable {
    let source: UnifiedAnimeSource

    var id: String { source.id }

    static func == (lhs: SourceBox, rhs: SourceBox) -> Bool {
        lhs.source.id == rhs.source.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(source.id)
    }
}
