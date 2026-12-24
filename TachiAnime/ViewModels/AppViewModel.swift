import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    private let storage = AppStorage.shared
    private let repoManager = ExtensionRepoManager.shared
    private let builtInSources: [UnifiedAnimeSource] = BuiltInOpenSources.createAll()

    @Published var repos: [StoredRepo] = []
    @Published var repoExtensions: [RepoExtensionItem] = []
    @Published var installedExtensions: [InstalledJSExtension] = []
    @Published var activeSources: [SourceBox] = []
    @Published var library: [String: LibraryEntry] = [:]
    @Published var history: [String: WatchHistoryEntry] = [:]
    @Published var pinnedIds: Set<String> = []
    @Published var enabledLangs: Set<String> = []
    @Published var showDemoSources: Bool = false

    @Published var companionServerUrl: String = ""
    @Published var companionConnected: Bool = false
    @Published var companionSourceCount: Int = 0
    @Published var syncingCompanion: Bool = false

    @Published var syncingRepos: Bool = false
    @Published var installingId: String? = nil
    @Published var toastMessage: String? = nil

    private var jsSourceInstances: [String: JSAnimeSource] = [:]
    private var remoteBridgeSources: [RemoteBridgeSource] = []

    init() {
        reloadAllFromStorage()
        if !companionServerUrl.isEmpty {
            Task { await connectCompanionServer(companionServerUrl, silent: true) }
        }
        if !repos.isEmpty {
            Task { await refreshAllRepos() }
        }
    }

    func reloadAllFromStorage() {
        repos = storage.loadRepos()
        installedExtensions = storage.loadInstalled()
        library = storage.loadLibrary()
        history = storage.loadHistory()
        pinnedIds = storage.loadPinned()
        enabledLangs = storage.loadEnabledLangs()
        showDemoSources = storage.loadShowDemo()
        companionServerUrl = storage.loadCompanionServerUrl()
        rebuildSourceList()
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    private func rebuildSourceList() {
        var loadedJS: [SourceBox] = []
        for ext in installedExtensions {
            let instance: JSAnimeSource
            if let cached = jsSourceInstances[ext.id], cached.ext.version == ext.version {
                instance = cached
            } else {
                instance = JSAnimeSource(ext: ext)
                jsSourceInstances[ext.id] = instance
            }
            loadedJS.append(SourceBox(source: instance))
        }

        let bridgeBoxes = remoteBridgeSources.map { SourceBox(source: $0) }
        let combinedReal = bridgeBoxes + loadedJS

        if combinedReal.isEmpty || showDemoSources {
            activeSources = combinedReal + builtInSources.map { SourceBox(source: $0) }
        } else {
            activeSources = combinedReal
        }
    }

    func connectCompanionServer(_ rawUrl: String, silent: Bool = false) async {
        let normalized = CompanionBridgeClient.shared.normalizeBaseUrl(rawUrl)
        companionServerUrl = normalized
        storage.saveCompanionServerUrl(normalized)

        guard !normalized.isEmpty else {
            remoteBridgeSources = []
            companionConnected = false
            companionSourceCount = 0
            rebuildSourceList()
            if !silent { showToast("Companion server disconnected") }
            return
        }

        syncingCompanion = true
        defer { syncingCompanion = false }
        do {
            let remote = try await CompanionBridgeClient.shared.fetchSources(serverUrl: normalized)
            remoteBridgeSources = remote
            companionConnected = true
            companionSourceCount = remote.count
            rebuildSourceList()
            if !silent {
                showToast("Connected! Loaded \(remote.count) sources from Android Bridge")
            }
        } catch {
            companionConnected = false
            companionSourceCount = 0
            if !silent {
                showToast("Bridge error: \(error.localizedDescription)")
            }
        }
    }

    func disconnectCompanionServer() {
        companionServerUrl = ""
        storage.saveCompanionServerUrl("")
        remoteBridgeSources = []
        companionConnected = false
        companionSourceCount = 0
        rebuildSourceList()
        showToast("Companion server disconnected")
    }

    func findSource(byId id: String) -> SourceBox? {
        if let found = activeSources.first(where: { $0.id == id }) { return found }
        if let builtIn = builtInSources.first(where: { $0.id == id }) {
            return SourceBox(source: builtIn)
        }
        return nil
    }

    func addRepo(_ rawUrl: String) async {
        let trimmed = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if repos.contains(where: { $0.url.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            showToast("Repository already added")
            return
        }
        syncingRepos = true
        defer { syncingRepos = false }
        do {
            let (stored, exts) = try await repoManager.fetchRepo(url: trimmed)
            repos.insert(stored, at: 0)
            storage.saveRepos(repos)
            let existing = Set(repoExtensions.map { $0.id })
            repoExtensions.append(contentsOf: exts.filter { !existing.contains($0.id) })
            showToast("Added \(stored.name) (\(exts.count) extensions)")
        } catch {
            showToast("Repo error: \(error.localizedDescription)")
        }
    }

    func removeRepo(_ url: String) {
        repos.removeAll { $0.url == url }
        storage.saveRepos(repos)
        repoExtensions.removeAll { $0.repoUrl == url }
        showToast("Repository removed")
    }

    func refreshAllRepos() async {
        syncingRepos = true
        defer { syncingRepos = false }
        var nextRepos: [StoredRepo] = []
        var allExts: [RepoExtensionItem] = []
        var seen = Set<String>()

        for var repo in repos {
            do {
                let (synced, exts) = try await repoManager.fetchRepo(url: repo.url)
                nextRepos.append(synced)
                for ext in exts where seen.insert(ext.id).inserted {
                    allExts.append(ext)
                }
            } catch {
                repo.error = error.localizedDescription
                nextRepos.append(repo)
            }
        }
        repos = nextRepos
        storage.saveRepos(repos)
        repoExtensions = allExts
    }

    func installExtension(_ item: RepoExtensionItem) async {
        installingId = item.id
        defer { installingId = nil }
        do {
            let installed = try await repoManager.downloadAndInstall(item)
            installedExtensions.removeAll { $0.id == installed.id }
            installedExtensions.append(installed)
            jsSourceInstances.removeValue(forKey: installed.id)
            storage.saveInstalled(installedExtensions)
            rebuildSourceList()
            showToast("Installed \(installed.name)")
        } catch {
            showToast("Install failed: \(error.localizedDescription)")
        }
    }

    func uninstallExtension(id: String) {
        installedExtensions.removeAll { $0.id == id }
        jsSourceInstances.removeValue(forKey: id)
        pinnedIds.remove(id)
        storage.saveInstalled(installedExtensions)
        storage.savePinned(pinnedIds)
        rebuildSourceList()
        showToast("Extension uninstalled")
    }

    func togglePin(_ sourceId: String) {
        if pinnedIds.contains(sourceId) {
            pinnedIds.remove(sourceId)
        } else {
            pinnedIds.insert(sourceId)
        }
        storage.savePinned(pinnedIds)
    }

    func toggleLanguageFilter(_ code: String) {
        if enabledLangs.contains(code) {
            enabledLangs.remove(code)
        } else {
            enabledLangs.insert(code)
        }
        storage.saveEnabledLangs(enabledLangs)
    }

    func clearLanguageFilters() {
        enabledLangs.removeAll()
        storage.saveEnabledLangs(enabledLangs)
    }

    func setShowDemoSources(_ show: Bool) {
        showDemoSources = show
        storage.saveShowDemo(show)
        rebuildSourceList()
    }

    func toggleLibrary(source: UnifiedAnimeSource, detail: AnimeDetail) {
        let key = AppStorage.libraryKey(sourceId: source.id, animeId: detail.id)
        if library[key] != nil {
            library.removeValue(forKey: key)
            showToast("Removed from Library")
        } else {
            let latest = detail.episodes.last
            library[key] = LibraryEntry(
                key: key,
                sourceId: source.id,
                sourceName: source.name,
                sourceLang: source.lang,
                animeId: detail.id,
                title: detail.title,
                coverUrl: detail.coverUrl,
                category: .watching,
                totalEpisodes: detail.episodes.count,
                latestEpisodeNumber: latest?.number ?? 0,
                latestEpisodeTitle: latest?.title ?? "",
                latestEpisodeId: latest?.id ?? "",
                updatedAt: Date().timeIntervalSince1970
            )
            showToast("Added to Library")
        }
        storage.saveLibrary(library)
    }

    func updateLibraryCategory(key: String, category: LibraryCategory) {
        guard var entry = library[key] else { return }
        entry.category = category
        library[key] = entry
        storage.saveLibrary(library)
    }

    func saveWatchProgress(
        source: UnifiedAnimeSource,
        anime: AnimeDetail,
        episode: EpisodeItem,
        positionSeconds: Double,
        durationSeconds: Double
    ) {
        guard durationSeconds > 1 else { return }
        let key = AppStorage.progressKey(sourceId: source.id, animeId: anime.id, episodeId: episode.id)
        let completed = (positionSeconds / durationSeconds) >= 0.88
        history[key] = WatchHistoryEntry(
            key: key,
            sourceId: source.id,
            sourceName: source.name,
            sourceLang: source.lang,
            animeId: anime.id,
            animeTitle: anime.title,
            animeCover: anime.coverUrl,
            episodeId: episode.id,
            episodeNumber: episode.number,
            episodeTitle: episode.title,
            positionSeconds: positionSeconds,
            durationSeconds: durationSeconds,
            completed: completed,
            updatedAt: Date().timeIntervalSince1970
        )
        storage.saveHistory(history)
    }

    func toggleEpisodeWatched(
        source: UnifiedAnimeSource,
        anime: AnimeDetail,
        episode: EpisodeItem,
        currentlyWatched: Bool
    ) {
        let key = AppStorage.progressKey(sourceId: source.id, animeId: anime.id, episodeId: episode.id)
        if currentlyWatched {
            history.removeValue(forKey: key)
        } else {
            history[key] = WatchHistoryEntry(
                key: key,
                sourceId: source.id,
                sourceName: source.name,
                sourceLang: source.lang,
                animeId: anime.id,
                animeTitle: anime.title,
                animeCover: anime.coverUrl,
                episodeId: episode.id,
                episodeNumber: episode.number,
                episodeTitle: episode.title,
                positionSeconds: 1440,
                durationSeconds: 1440,
                completed: true,
                updatedAt: Date().timeIntervalSince1970
            )
        }
        storage.saveHistory(history)
    }

    func removeHistoryItem(key: String) {
        history.removeValue(forKey: key)
        storage.saveHistory(history)
    }
}
