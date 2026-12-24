import Foundation

struct TachiAnimeBackup: Codable {
    let version: Int
    let exportedAt: TimeInterval
    let repos: [StoredRepo]
    let installed: [InstalledJSExtension]
    let pinned: [String]
    let library: [String: LibraryEntry]
    let history: [String: WatchHistoryEntry]
    let enabledLangs: [String]
}

final class AppStorage {
    static let shared = AppStorage()

    private let defaults = UserDefaults.standard
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private enum Key {
        static let repos = "tachianime.ios.repos.v1"
        static let installed = "tachianime.ios.installed.v1"
        static let library = "tachianime.ios.library.v1"
        static let history = "tachianime.ios.history.v1"
        static let pinned = "tachianime.ios.pinned.v1"
        static let enabledLangs = "tachianime.ios.langs.v1"
        static let showDemo = "tachianime.ios.showdemo.v1"
        static let companionUrl = "tachianime.ios.companion_url.v1"
    }

    private init() {}

    func loadRepos() -> [StoredRepo] { decode(Key.repos, default: []) }
    func saveRepos(_ v: [StoredRepo]) { encode(Key.repos, value: v) }

    func loadInstalled() -> [InstalledJSExtension] { decode(Key.installed, default: []) }
    func saveInstalled(_ v: [InstalledJSExtension]) { encode(Key.installed, value: v) }

    func loadLibrary() -> [String: LibraryEntry] { decode(Key.library, default: [:]) }
    func saveLibrary(_ v: [String: LibraryEntry]) { encode(Key.library, value: v) }

    func loadHistory() -> [String: WatchHistoryEntry] { decode(Key.history, default: [:]) }
    func saveHistory(_ v: [String: WatchHistoryEntry]) { encode(Key.history, value: v) }

    func loadPinned() -> Set<String> { Set(decode(Key.pinned, default: [String]())) }
    func savePinned(_ v: Set<String>) { encode(Key.pinned, value: Array(v)) }

    func loadEnabledLangs() -> Set<String> { Set(decode(Key.enabledLangs, default: [String]())) }
    func saveEnabledLangs(_ v: Set<String>) { encode(Key.enabledLangs, value: Array(v)) }

    func loadShowDemo() -> Bool { defaults.bool(forKey: Key.showDemo) }
    func saveShowDemo(_ v: Bool) { defaults.set(v, forKey: Key.showDemo) }

    func loadCompanionServerUrl() -> String { defaults.string(forKey: Key.companionUrl) ?? "" }
    func saveCompanionServerUrl(_ v: String) { defaults.set(v, forKey: Key.companionUrl) }

    func exportBackupJSON() throws -> String {
        let backup = TachiAnimeBackup(
            version: 1,
            exportedAt: Date().timeIntervalSince1970,
            repos: loadRepos(),
            installed: loadInstalled(),
            pinned: Array(loadPinned()),
            library: loadLibrary(),
            history: loadHistory(),
            enabledLangs: Array(loadEnabledLangs())
        )
        let prettyEncoder = JSONEncoder()
        prettyEncoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try prettyEncoder.encode(backup)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    func importBackupJSON(_ jsonText: String) throws {
        guard let data = jsonText.data(using: .utf8) else {
            throw NSError(domain: "AppStorage", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid UTF-8 text"])
        }
        let backup = try decoder.decode(TachiAnimeBackup.self, from: data)
        saveRepos(backup.repos)
        saveInstalled(backup.installed)
        savePinned(Set(backup.pinned))
        saveLibrary(backup.library)
        saveHistory(backup.history)
        saveEnabledLangs(Set(backup.enabledLangs))
    }

    static func libraryKey(sourceId: String, animeId: String) -> String {
        "\(sourceId)::\(animeId)"
    }

    static func progressKey(sourceId: String, animeId: String, episodeId: String) -> String {
        "\(sourceId)::\(animeId)::\(episodeId)"
    }

    private func decode<T: Decodable>(_ key: String, default fallback: T) -> T {
        guard let data = defaults.data(forKey: key) else { return fallback }
        return (try? decoder.decode(T.self, from: data)) ?? fallback
    }

    private func encode<T: Encodable>(_ key: String, value: T) {
        if let data = try? encoder.encode(value) {
            defaults.set(data, forKey: key)
        }
    }
}
