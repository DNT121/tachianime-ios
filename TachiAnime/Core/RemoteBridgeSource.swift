import Foundation

struct RemoteSourceDTO: Codable {
    let id: String
    let name: String
    let lang: String
    let version: String
    let description: String
    let baseUrl: String
    let isApkExtension: Bool
}

final class CompanionBridgeClient {
    static let shared = CompanionBridgeClient()
    private init() {}

    func normalizeBaseUrl(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if !s.isEmpty && !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "http://" + s
        }
        return s
    }

    func fetchSources(serverUrl: String) async throws -> [RemoteBridgeSource] {
        let base = normalizeBaseUrl(serverUrl)
        guard !base.isEmpty else { return [] }
        let res = try await NetworkClient.shared.fetchAsync(
            url: "\(base)/api/sources",
            headers: ["Accept": "application/json"]
        )
        guard (200..<300).contains(res.statusCode),
              let data = res.body.data(using: .utf8) else {
            throw NSError(
                domain: "CompanionBridge",
                code: res.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Bridge returned HTTP \(res.statusCode)"]
            )
        }
        let dtos = try JSONDecoder().decode([RemoteSourceDTO].self, from: data)
        return dtos.map { RemoteBridgeSource(serverBaseUrl: base, dto: $0) }
    }
}

final class RemoteBridgeSource: UnifiedAnimeSource {
    let serverBaseUrl: String
    let dto: RemoteSourceDTO

    var id: String { "bridge::\(dto.id)" }
    var name: String { dto.name }
    var lang: String { LanguageCatalog.normalize(dto.lang) }
    var version: String { dto.version }
    var description: String { dto.description.isEmpty ? "Via Android Companion Bridge" : dto.description }
    var baseUrl: String { dto.baseUrl }
    var iconUrl: String? { nil }
    var isInstalledExtension: Bool { true }
    var runtime: ExtensionRuntime { .companionBridge }

    init(serverBaseUrl: String, dto: RemoteSourceDTO) {
        self.serverBaseUrl = serverBaseUrl
        self.dto = dto
    }

    private func encodedSourceId() -> String {
        dto.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? dto.id
    }

    private func encodeQueryValue(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=?+#")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }

    private func requestJSON(_ urlString: String) async throws -> Any {
        let res = try await NetworkClient.shared.fetchAsync(
            url: urlString,
            headers: ["Accept": "application/json"]
        )
        guard let data = res.body.data(using: .utf8) else {
            throw NSError(domain: "CompanionBridge", code: res.statusCode, userInfo: [NSLocalizedDescriptionKey: "Empty response from bridge"])
        }
        let parsed = try JSONSerialization.jsonObject(with: data)
        if !(200..<300).contains(res.statusCode) {
            let msg = (parsed as? [String: Any])?["error"] as? String ?? "Bridge HTTP \(res.statusCode)"
            throw NSError(domain: "CompanionBridge", code: res.statusCode, userInfo: [NSLocalizedDescriptionKey: msg])
        }
        return parsed
    }

    private func parsePaged(_ raw: Any) -> PagedAnimeResult {
        guard let dict = raw as? [String: Any] else {
            return PagedAnimeResult(items: [], hasNextPage: false)
        }
        let itemsArr = dict["items"] as? [[String: Any]] ?? []
        let items = itemsArr.map { obj in
            AnimeItem(
                id: (obj["id"] as? String) ?? "",
                title: (obj["title"] as? String) ?? "Untitled",
                coverUrl: (obj["coverUrl"] as? String) ?? "",
                bannerUrl: obj["bannerUrl"] as? String,
                rating: obj["rating"] as? String,
                year: obj["year"] as? String,
                status: obj["status"] as? String,
                episodeCount: obj["episodeCount"] as? Int,
                subOrDub: obj["subOrDub"] as? String
            )
        }
        return PagedAnimeResult(items: items, hasNextPage: (dict["hasNextPage"] as? Bool) ?? false)
    }

    func getPopular(page: Int) async throws -> PagedAnimeResult {
        let raw = try await requestJSON("\(serverBaseUrl)/api/source/\(encodedSourceId())/popular?page=\(page)")
        return parsePaged(raw)
    }

    func getLatest(page: Int) async throws -> PagedAnimeResult {
        let raw = try await requestJSON("\(serverBaseUrl)/api/source/\(encodedSourceId())/latest?page=\(page)")
        return parsePaged(raw)
    }

    func search(query: String, page: Int) async throws -> PagedAnimeResult {
        let q = encodeQueryValue(query)
        let raw = try await requestJSON("\(serverBaseUrl)/api/source/\(encodedSourceId())/search?q=\(q)&page=\(page)")
        return parsePaged(raw)
    }

    func getDetails(animeId: String) async throws -> AnimeDetail {
        let enc = encodeQueryValue(animeId)
        let raw = try await requestJSON("\(serverBaseUrl)/api/source/\(encodedSourceId())/details?animeId=\(enc)")
        guard let dict = raw as? [String: Any] else {
            return AnimeDetail(id: animeId, title: "Untitled", coverUrl: "")
        }
        let epsRaw = dict["episodes"] as? [[String: Any]] ?? []
        let episodes = epsRaw.enumerated().map { idx, ep in
            EpisodeItem(
                id: (ep["id"] as? String) ?? "\(animeId)-ep-\(idx + 1)",
                number: (ep["number"] as? Int) ?? (idx + 1),
                title: (ep["title"] as? String) ?? "Episode \(idx + 1)",
                thumbnailUrl: ep["thumbnailUrl"] as? String,
                duration: ep["duration"] as? String,
                aired: ep["aired"] as? String
            )
        }
        return AnimeDetail(
            id: (dict["id"] as? String) ?? animeId,
            title: (dict["title"] as? String) ?? "Untitled",
            coverUrl: (dict["coverUrl"] as? String) ?? "",
            bannerUrl: dict["bannerUrl"] as? String,
            synopsis: (dict["synopsis"] as? String) ?? "",
            genres: (dict["genres"] as? [String]) ?? [],
            studio: dict["studio"] as? String,
            rating: dict["rating"] as? String,
            year: dict["year"] as? String,
            status: dict["status"] as? String,
            episodes: episodes
        )
    }

    func getVideoStreams(episodeId: String, animeId: String) async throws -> [VideoStream] {
        let epEnc = encodeQueryValue(episodeId)
        let anEnc = encodeQueryValue(animeId)
        let raw = try await requestJSON("\(serverBaseUrl)/api/source/\(encodedSourceId())/videos?episodeId=\(epEnc)&animeId=\(anEnc)")
        guard let arr = raw as? [[String: Any]] else { return [] }
        return arr.enumerated().compactMap { idx, obj in
            guard let url = obj["url"] as? String, !url.isEmpty else { return nil }
            var headers: [String: String] = [:]
            if let h = obj["headers"] as? [String: Any] {
                for (k, v) in h { headers[k] = String(describing: v) }
            }
            let subs = (obj["subtitles"] as? [[String: Any]] ?? []).compactMap { sub -> SubtitleItem? in
                guard let u = sub["url"] as? String, !u.isEmpty else { return nil }
                return SubtitleItem(url: u, lang: (sub["lang"] as? String) ?? "Sub")
            }
            let audios = (obj["audioTracks"] as? [[String: Any]] ?? []).compactMap { aud -> AudioTrackItem? in
                guard let u = aud["url"] as? String, !u.isEmpty else { return nil }
                return AudioTrackItem(url: u, lang: (aud["lang"] as? String) ?? "Audio")
            }
            return VideoStream(
                url: url,
                quality: (obj["quality"] as? String) ?? "Stream \(idx + 1)",
                server: (obj["server"] as? String) ?? "Server \(idx + 1)",
                isHls: (obj["isHls"] as? Bool) ?? url.lowercased().contains(".m3u8"),
                headers: headers,
                subtitles: subs,
                audioTracks: audios
            )
        }
    }
}
