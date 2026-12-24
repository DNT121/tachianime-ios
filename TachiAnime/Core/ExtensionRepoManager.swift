import Foundation

final class ExtensionRepoManager {
    static let shared = ExtensionRepoManager()
    private init() {}

    func resolveUrl(_ target: String, relativeTo base: String) -> String {
        if target.lowercased().hasPrefix("http://") || target.lowercased().hasPrefix("https://") {
            return target
        }
        guard let baseURL = URL(string: base),
              let resolved = URL(string: target, relativeTo: baseURL)?.absoluteString else {
            return target
        }
        return resolved
    }

    private func deriveRepoName(_ repoUrl: String) -> String {
        guard let url = URL(string: repoUrl) else { return "Extension Repo" }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        if url.host == "raw.githubusercontent.com", parts.count >= 2 {
            return "\(parts[0])/\(parts[1])"
        }
        return url.host ?? "Extension Repo"
    }

    func normalizeGitHubUrl(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let range = trimmed.range(of: "https://github.com/"), trimmed.contains("/blob/") {
            let after = trimmed[range.upperBound...]
            return "https://raw.githubusercontent.com/" + after.replacingOccurrences(of: "/blob/", with: "/")
        }
        return trimmed
    }

    func fetchRepo(url rawRepoUrl: String) async throws -> (StoredRepo, [RepoExtensionItem]) {
        let repoUrl = normalizeGitHubUrl(rawRepoUrl)
        let res = try await NetworkClient.shared.fetchAsync(
            url: repoUrl,
            headers: ["Accept": "application/json"]
        )
        guard (200..<300).contains(res.statusCode) else {
            throw NSError(domain: "RepoManager", code: res.statusCode, userInfo: [NSLocalizedDescriptionKey: "HTTP \(res.statusCode) fetching repository"])
        }
        guard let data = res.body.data(using: .utf8) else {
            throw NSError(domain: "RepoManager", code: 1, userInfo: [NSLocalizedDescriptionKey: "Empty repository body"])
        }

        let parsed = try JSONSerialization.jsonObject(with: data)
        let repoName = deriveRepoName(repoUrl)

        if let arr = parsed as? [[String: Any]] {
            guard let first = arr.first else {
                return (
                    StoredRepo(url: repoUrl, name: repoName, format: "mangayomi", extensionCount: 0, lastSyncedAt: Date().timeIntervalSince1970),
                    []
                )
            }

            // Aniyomi index.min.json (APK-only on Android, shown for inspection on iOS)
            if first["apk"] is String || first["pkg"] is String {
                let items: [RepoExtensionItem] = arr.compactMap { obj in
                    guard let pkg = obj["pkg"] as? String else { return nil }
                    let apk = (obj["apk"] as? String) ?? ""
                    let rawName = (obj["name"] as? String) ?? pkg
                    let cleanName = rawName.replacingOccurrences(of: "Aniyomi:", with: "").trimmingCharacters(in: .whitespaces)
                    let version = (obj["version"] as? String) ?? "1.0"
                    let lang = LanguageCatalog.normalize(obj["lang"] as? String)
                    let sources = obj["sources"] as? [[String: Any]]
                    let baseUrl = (sources?.first?["baseUrl"] as? String) ?? ""
                    let nsfw = ((obj["nsfw"] as? Int) ?? 0) == 1
                    return RepoExtensionItem(
                        id: pkg,
                        name: cleanName,
                        lang: lang,
                        version: version,
                        description: "Android APK extension (not runnable on iOS) · \(baseUrl)",
                        baseUrl: baseUrl,
                        apiUrl: nil,
                        scriptUrl: apk.isEmpty ? "" : resolveUrl("./apk/\(apk)", relativeTo: repoUrl),
                        iconUrl: resolveUrl("./icon/\(pkg).png", relativeTo: repoUrl),
                        runtime: .aniyomiApk,
                        repoUrl: repoUrl,
                        repoName: "\(repoName) (Aniyomi)",
                        nsfw: nsfw
                    )
                }
                let stored = StoredRepo(
                    url: repoUrl,
                    name: "\(repoName) (Aniyomi APK)",
                    format: "aniyomi",
                    extensionCount: items.count,
                    lastSyncedAt: Date().timeIntervalSince1970
                )
                return (stored, items)
            }

            // Mangayomi anime_index.json
            let items: [RepoExtensionItem] = arr.compactMap { obj in
                if let itemType = obj["itemType"] as? Int, itemType != 1 { return nil }
                let name = (obj["name"] as? String) ?? "Unnamed"
                let langRaw: String? = (obj["lang"] as? String) ?? (obj["langs"] as? [String])?.first
                let lang = LanguageCatalog.normalize(langRaw)
                let rawScript = (obj["sourceCodeUrl"] as? String) ?? (obj["pkgPath"] as? String) ?? ""
                let langCode = obj["sourceCodeLanguage"] as? Int
                let isJs = langCode == 1 || rawScript.lowercased().hasSuffix(".js")
                let id = (obj["id"].map { String(describing: $0) }) ?? "mangayomi.\(lang).\(name.lowercased())"
                let baseUrl = (obj["baseUrl"] as? String) ?? ""
                return RepoExtensionItem(
                    id: id,
                    name: name,
                    lang: lang,
                    version: (obj["version"] as? String) ?? "1.0.0",
                    description: isJs ? "Mangayomi JS · \(baseUrl)" : "Dart extension (Flutter only)",
                    baseUrl: baseUrl,
                    apiUrl: obj["apiUrl"] as? String,
                    scriptUrl: resolveUrl(rawScript, relativeTo: repoUrl),
                    iconUrl: obj["iconUrl"] as? String,
                    runtime: isJs ? .mangayomiJS : .mangayomiDart,
                    repoUrl: repoUrl,
                    repoName: "\(repoName) (Mangayomi)",
                    nsfw: (obj["isNsfw"] as? Bool) ?? false
                )
            }
            let stored = StoredRepo(
                url: repoUrl,
                name: "\(repoName) (Mangayomi)",
                format: "mangayomi",
                extensionCount: items.count,
                lastSyncedAt: Date().timeIntervalSince1970
            )
            return (stored, items)
        }

        // TachiAnime native repo.json
        if let dict = parsed as? [String: Any], let exts = dict["extensions"] as? [[String: Any]] {
            let name = (dict["name"] as? String) ?? repoName
            let items: [RepoExtensionItem] = exts.compactMap { obj in
                guard let id = obj["id"] as? String,
                      let extName = obj["name"] as? String,
                      let rawScript = obj["scriptUrl"] as? String else { return nil }
                return RepoExtensionItem(
                    id: id,
                    name: extName,
                    lang: LanguageCatalog.normalize(obj["lang"] as? String),
                    version: (obj["version"] as? String) ?? "1.0.0",
                    description: (obj["description"] as? String) ?? "",
                    baseUrl: (obj["baseUrl"] as? String) ?? "",
                    apiUrl: obj["apiUrl"] as? String,
                    scriptUrl: resolveUrl(rawScript, relativeTo: repoUrl),
                    iconUrl: obj["icon"] as? String,
                    runtime: .tachianimeJS,
                    repoUrl: repoUrl,
                    repoName: name,
                    nsfw: (obj["nsfw"] as? Bool) ?? false
                )
            }
            let stored = StoredRepo(
                url: repoUrl,
                name: name,
                format: "tachianime",
                extensionCount: items.count,
                lastSyncedAt: Date().timeIntervalSince1970
            )
            return (stored, items)
        }

        throw NSError(domain: "RepoManager", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unrecognized repository JSON schema"])
    }

    func downloadAndInstall(_ item: RepoExtensionItem) async throws -> InstalledJSExtension {
        guard item.runtime.isRunnableOnIOS else {
            throw NSError(domain: "RepoManager", code: 3, userInfo: [NSLocalizedDescriptionKey: "\(item.runtime.badgeLabel) extensions cannot execute on iOS."])
        }
        let res = try await NetworkClient.shared.fetchAsync(url: item.scriptUrl)
        guard (200..<300).contains(res.statusCode), !res.body.isEmpty else {
            throw NSError(domain: "RepoManager", code: res.statusCode, userInfo: [NSLocalizedDescriptionKey: "Failed to download JS script (HTTP \(res.statusCode))"])
        }
        return InstalledJSExtension(
            id: item.id,
            name: item.name,
            lang: item.lang,
            version: item.version,
            description: item.description,
            baseUrl: item.baseUrl,
            apiUrl: item.apiUrl,
            scriptUrl: item.scriptUrl,
            iconUrl: item.iconUrl,
            runtime: item.runtime,
            repoUrl: item.repoUrl,
            cachedScript: res.body,
            installedAt: Date().timeIntervalSince1970
        )
    }
}
