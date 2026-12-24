import Foundation

enum BuiltInOpenSources {
    static let openDemoStreams: [VideoStream] = [
        VideoStream(
            url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8",
            quality: "Auto (Adaptive HLS)",
            server: "Mux Adaptive HLS",
            isHls: true
        ),
        VideoStream(
            url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4",
            quality: "1080p MP4",
            server: "Blender CC Mirror 1",
            isHls: false
        ),
        VideoStream(
            url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4",
            quality: "720p MP4",
            server: "Blender CC Mirror 2",
            isHls: false
        ),
    ]

    static func createAll() -> [UnifiedAnimeSource] {
        [
            OpenCinemaSource(),
            AniListOpenSource(
                id: "builtin.en.anilist",
                name: "AniList Open",
                lang: "en",
                description: "English anime catalog (AniList GraphQL) with demo HLS/MP4 streams",
                epPrefix: "Episode"
            ),
            JikanJpSource(),
            AniListOpenSource(
                id: "builtin.fr.anilist",
                name: "AnimeFR Open",
                lang: "fr",
                description: "Catalogue animé francophone avec lecteur HLS & MP4 natif",
                epPrefix: "Épisode"
            ),
            AniListOpenSource(
                id: "builtin.ar.anilist",
                name: "AnimeAR (أنمي)",
                lang: "ar",
                description: "دليل الأنمي بالعربية مع دعم البث المتكيف HLS و MP4",
                epPrefix: "الحلقة"
            ),
        ]
    }
}

private final class OpenCinemaSource: UnifiedAnimeSource {
    let id = "builtin.multi.open-cinema"
    let name = "Open Animation Cinema"
    let lang = "multi"
    let version = "1.0.0"
    let description = "Creative Commons animated films (Blender Studio) with HLS & MP4"
    let baseUrl = "https://studio.blender.org"
    let iconUrl: String? = nil
    let isInstalledExtension = false
    let runtime: ExtensionRuntime = .tachianimeJS

    private let catalog: [AnimeDetail] = [
        AnimeDetail(
            id: "sintel",
            title: "Sintel",
            coverUrl: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/Sintel.jpg",
            synopsis: "A lonely young woman named Sintel searches across harsh lands for a baby dragon she once rescued and named Scales.",
            genres: ["Action", "Adventure", "Fantasy"],
            studio: "Blender Foundation",
            rating: "8.9",
            year: "2010",
            status: "FINISHED",
            episodes: [
                EpisodeItem(id: "sintel-1", number: 1, title: "Feature Film (1080p MP4)", duration: "14:48"),
                EpisodeItem(id: "sintel-2", number: 2, title: "Adaptive HLS Showcase", duration: "10:34"),
            ]
        ),
        AnimeDetail(
            id: "bbb",
            title: "Big Buck Bunny",
            coverUrl: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/BigBuckBunny.jpg",
            synopsis: "A gentle giant rabbit deals with three mischievous forest rodents in this classic open-source animated film.",
            genres: ["Comedy", "Animation", "Short"],
            studio: "Blender Institute",
            rating: "8.4",
            year: "2008",
            status: "FINISHED",
            episodes: [
                EpisodeItem(id: "bbb-1", number: 1, title: "Adaptive HLS Stream", duration: "09:56"),
                EpisodeItem(id: "bbb-2", number: 2, title: "Direct MP4 Stream", duration: "09:56"),
            ]
        ),
        AnimeDetail(
            id: "tos",
            title: "Tears of Steel",
            coverUrl: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/TearsOfSteel.jpg",
            synopsis: "In an apocalyptic Amsterdam, warriors and scientists attempt to change the past and save humanity from robots.",
            genres: ["Sci-Fi", "Action", "Cyberpunk"],
            studio: "Blender Foundation",
            rating: "8.2",
            year: "2012",
            status: "FINISHED",
            episodes: [EpisodeItem(id: "tos-1", number: 1, title: "Full Film", duration: "12:14")]
        ),
        AnimeDetail(
            id: "ed",
            title: "Elephants Dream",
            coverUrl: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/images/ElephantsDream.jpg",
            synopsis: "Two characters explore a vast mechanical world as their views of reality diverge.",
            genres: ["Sci-Fi", "Surreal", "Animation"],
            studio: "Orange Open Movie Project",
            rating: "7.9",
            year: "2006",
            status: "FINISHED",
            episodes: [EpisodeItem(id: "ed-1", number: 1, title: "Full Film", duration: "10:53")]
        ),
    ]

    private func toItem(_ d: AnimeDetail) -> AnimeItem {
        AnimeItem(
            id: d.id,
            title: d.title,
            coverUrl: d.coverUrl,
            rating: d.rating,
            year: d.year,
            status: d.status,
            episodeCount: d.episodes.count,
            subOrDub: "MULTI"
        )
    }

    func getPopular(page: Int) async throws -> PagedAnimeResult {
        PagedAnimeResult(items: catalog.map(toItem), hasNextPage: false)
    }

    func getLatest(page: Int) async throws -> PagedAnimeResult {
        PagedAnimeResult(items: catalog.reversed().map(toItem), hasNextPage: false)
    }

    func search(query: String, page: Int) async throws -> PagedAnimeResult {
        let q = query.lowercased()
        let filtered = catalog.filter { $0.title.lowercased().contains(q) }.map(toItem)
        return PagedAnimeResult(items: filtered, hasNextPage: false)
    }

    func getDetails(animeId: String) async throws -> AnimeDetail {
        catalog.first { $0.id == animeId } ?? catalog[0]
    }

    func getVideoStreams(episodeId: String, animeId: String) async throws -> [VideoStream] {
        switch episodeId {
        case "sintel-1": return [BuiltInOpenSources.openDemoStreams[1], BuiltInOpenSources.openDemoStreams[0]]
        case "tos-1":
            return [
                VideoStream(url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4", quality: "1080p MP4", server: "Direct CDN", isHls: false),
                BuiltInOpenSources.openDemoStreams[0],
            ]
        case "ed-1":
            return [
                VideoStream(url: "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/ElephantsDream.mp4", quality: "1080p MP4", server: "Direct CDN", isHls: false),
                BuiltInOpenSources.openDemoStreams[0],
            ]
        default: return BuiltInOpenSources.openDemoStreams
        }
    }
}

private final class AniListOpenSource: UnifiedAnimeSource {
    let id: String
    let name: String
    let lang: String
    let version = "1.0.0"
    let description: String
    let baseUrl = "https://graphql.anilist.co"
    let iconUrl: String? = nil
    let isInstalledExtension = false
    let runtime: ExtensionRuntime = .tachianimeJS
    private let epPrefix: String

    init(id: String, name: String, lang: String, description: String, epPrefix: String) {
        self.id = id
        self.name = name
        self.lang = lang
        self.description = description
        self.epPrefix = epPrefix
    }

    private let listQuery = """
    query ($page: Int, $sort: [MediaSort], $search: String, $status: MediaStatus) {
      Page(page: $page, perPage: 18) {
        pageInfo { hasNextPage }
        media(type: ANIME, sort: $sort, search: $search, status: $status, isAdult: false) {
          id
          title { english romaji native }
          coverImage { extraLarge large }
          bannerImage
          averageScore
          seasonYear
          status
          episodes
        }
      }
    }
    """

    private let detailQuery = """
    query ($id: Int) {
      Media(id: $id, type: ANIME) {
        id
        title { english romaji native }
        description(asHtml: false)
        coverImage { extraLarge large }
        bannerImage
        averageScore
        seasonYear
        status
        episodes
        duration
        genres
        studios(isMain: true) { nodes { name } }
      }
    }
    """

    private func postGraphQL(_ query: String, variables: [String: Any]) async throws -> [String: Any] {
        let payload = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        let res = try await NetworkClient.shared.fetchAsync(
            url: baseUrl,
            method: "POST",
            headers: ["Content-Type": "application/json", "Accept": "application/json"],
            body: payload
        )
        guard (200..<300).contains(res.statusCode),
              let data = res.body.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let out = json["data"] as? [String: Any] else {
            throw NSError(domain: "AniList", code: res.statusCode, userInfo: [NSLocalizedDescriptionKey: "AniList HTTP \(res.statusCode)"])
        }
        return out
    }

    private func mapMedia(_ m: [String: Any]) -> AnimeItem {
        let titleDict = m["title"] as? [String: Any]
        let title = (titleDict?["english"] as? String)
            ?? (titleDict?["romaji"] as? String)
            ?? (titleDict?["native"] as? String)
            ?? "Untitled"
        let coverDict = m["coverImage"] as? [String: Any]
        let cover = (coverDict?["extraLarge"] as? String) ?? (coverDict?["large"] as? String) ?? ""
        let score = m["averageScore"] as? Int
        return AnimeItem(
            id: String(describing: m["id"] ?? ""),
            title: title,
            coverUrl: cover,
            bannerUrl: m["bannerImage"] as? String,
            rating: score.map { String(format: "%.1f", Double($0) / 10.0) },
            year: (m["seasonYear"] as? Int).map(String.init),
            status: m["status"] as? String,
            episodeCount: m["episodes"] as? Int,
            subOrDub: "SUB"
        )
    }

    func getPopular(page: Int) async throws -> PagedAnimeResult {
        let data = try await postGraphQL(listQuery, variables: ["page": page, "sort": ["TRENDING_DESC"]])
        let pageObj = data["Page"] as? [String: Any]
        let media = pageObj?["media"] as? [[String: Any]] ?? []
        let hasNext = (pageObj?["pageInfo"] as? [String: Any])?["hasNextPage"] as? Bool ?? false
        return PagedAnimeResult(items: media.map(mapMedia), hasNextPage: hasNext)
    }

    func getLatest(page: Int) async throws -> PagedAnimeResult {
        let data = try await postGraphQL(listQuery, variables: ["page": page, "status": "RELEASING", "sort": ["UPDATED_AT_DESC"]])
        let pageObj = data["Page"] as? [String: Any]
        let media = pageObj?["media"] as? [[String: Any]] ?? []
        let hasNext = (pageObj?["pageInfo"] as? [String: Any])?["hasNextPage"] as? Bool ?? false
        return PagedAnimeResult(items: media.map(mapMedia), hasNextPage: hasNext)
    }

    func search(query: String, page: Int) async throws -> PagedAnimeResult {
        let data = try await postGraphQL(listQuery, variables: ["page": page, "search": query, "sort": ["SEARCH_MATCH"]])
        let pageObj = data["Page"] as? [String: Any]
        let media = pageObj?["media"] as? [[String: Any]] ?? []
        let hasNext = (pageObj?["pageInfo"] as? [String: Any])?["hasNextPage"] as? Bool ?? false
        return PagedAnimeResult(items: media.map(mapMedia), hasNextPage: hasNext)
    }

    func getDetails(animeId: String) async throws -> AnimeDetail {
        let data = try await postGraphQL(detailQuery, variables: ["id": Int(animeId) ?? 1])
        guard let m = data["Media"] as? [String: Any] else {
            return AnimeDetail(id: animeId, title: "Untitled", coverUrl: "")
        }
        let item = mapMedia(m)
        let epCount = max(1, min((m["episodes"] as? Int) ?? 12, 100))
        let dur = (m["duration"] as? Int).map { "\($0) min" } ?? "24 min"
        let rawDesc = (m["description"] as? String) ?? "No synopsis available."
        let cleanDesc = rawDesc.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let studios = ((m["studios"] as? [String: Any])?["nodes"] as? [[String: Any]])
        let studio = studios?.first?["name"] as? String
        return AnimeDetail(
            id: item.id,
            title: item.title,
            coverUrl: item.coverUrl,
            bannerUrl: item.bannerUrl,
            synopsis: cleanDesc.trimmingCharacters(in: .whitespacesAndNewlines),
            genres: (m["genres"] as? [String]) ?? [],
            studio: studio,
            rating: item.rating,
            year: item.year,
            status: item.status,
            episodes: (1...epCount).map { num in
                EpisodeItem(id: "\(animeId)-ep-\(num)", number: num, title: "\(epPrefix) \(num)", thumbnailUrl: item.bannerUrl ?? item.coverUrl, duration: dur)
            }
        )
    }

    func getVideoStreams(episodeId: String, animeId: String) async throws -> [VideoStream] {
        BuiltInOpenSources.openDemoStreams
    }
}

private final class JikanJpSource: UnifiedAnimeSource {
    let id = "builtin.ja.jikan"
    let name = "Jikan JP (日本語)"
    let lang = "ja"
    let version = "1.0.0"
    let description = "Japanese-title directory powered by Jikan v4 (MAL) API"
    let baseUrl = "https://api.jikan.moe/v4"
    let iconUrl: String? = nil
    let isInstalledExtension = false
    let runtime: ExtensionRuntime = .tachianimeJS

    private func fetchJSON(_ url: String) async throws -> [String: Any] {
        let res = try await NetworkClient.shared.fetchAsync(url: url)
        guard (200..<300).contains(res.statusCode),
              let data = res.body.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NSError(domain: "Jikan", code: res.statusCode, userInfo: [NSLocalizedDescriptionKey: "Jikan HTTP \(res.statusCode)"])
        }
        return obj
    }

    private func mapItem(_ d: [String: Any]) -> AnimeItem {
        let imgs = d["images"] as? [String: Any]
        let jpg = imgs?["jpg"] as? [String: Any]
        let cover = (jpg?["large_image_url"] as? String) ?? ""
        let score = d["score"] as? Double
        return AnimeItem(
            id: String(describing: d["mal_id"] ?? ""),
            title: (d["title_japanese"] as? String) ?? (d["title"] as? String) ?? "無題",
            coverUrl: cover,
            rating: score.map { String(format: "%.1f", $0) },
            year: (d["year"] as? Int).map(String.init),
            status: d["status"] as? String,
            episodeCount: d["episodes"] as? Int,
            subOrDub: "RAW"
        )
    }

    func getPopular(page: Int) async throws -> PagedAnimeResult {
        let root = try await fetchJSON("\(baseUrl)/top/anime?page=\(page)&limit=18&sfw=true")
        let data = root["data"] as? [[String: Any]] ?? []
        let hasNext = (root["pagination"] as? [String: Any])?["has_next_page"] as? Bool ?? false
        return PagedAnimeResult(items: data.map(mapItem), hasNextPage: hasNext)
    }

    func getLatest(page: Int) async throws -> PagedAnimeResult {
        let root = try await fetchJSON("\(baseUrl)/seasons/now?page=\(page)&limit=18&sfw=true")
        let data = root["data"] as? [[String: Any]] ?? []
        let hasNext = (root["pagination"] as? [String: Any])?["has_next_page"] as? Bool ?? false
        return PagedAnimeResult(items: data.map(mapItem), hasNextPage: hasNext)
    }

    func search(query: String, page: Int) async throws -> PagedAnimeResult {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
        let root = try await fetchJSON("\(baseUrl)/anime?q=\(encoded)&page=\(page)&limit=18&sfw=true")
        let data = root["data"] as? [[String: Any]] ?? []
        let hasNext = (root["pagination"] as? [String: Any])?["has_next_page"] as? Bool ?? false
        return PagedAnimeResult(items: data.map(mapItem), hasNextPage: hasNext)
    }

    func getDetails(animeId: String) async throws -> AnimeDetail {
        let root = try await fetchJSON("\(baseUrl)/anime/\(animeId)/full")
        guard let d = root["data"] as? [String: Any] else {
            return AnimeDetail(id: animeId, title: "無題", coverUrl: "")
        }
        let item = mapItem(d)
        let count = max(1, min((d["episodes"] as? Int) ?? 12, 60))
        let genres = (d["genres"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        let studio = (d["studios"] as? [[String: Any]])?.first?["name"] as? String
        return AnimeDetail(
            id: item.id,
            title: item.title,
            coverUrl: item.coverUrl,
            synopsis: (d["synopsis"] as? String) ?? "あらすじ情報がありません。",
            genres: genres,
            studio: studio,
            rating: item.rating,
            year: item.year,
            status: item.status,
            episodes: (1...count).map { num in
                EpisodeItem(id: "\(animeId)-jp-\(num)", number: num, title: "第\(num)話", thumbnailUrl: item.coverUrl, duration: "24分")
            }
        )
    }

    func getVideoStreams(episodeId: String, animeId: String) async throws -> [VideoStream] {
        BuiltInOpenSources.openDemoStreams
    }
}
