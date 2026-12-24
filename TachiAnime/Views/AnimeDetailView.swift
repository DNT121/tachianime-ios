import SwiftUI

struct AnimeDetailView: View {
    let sourceBox: SourceBox
    let summary: AnimeItem
    @ObservedObject var vm: AppViewModel

    @State private var detail: AnimeDetail? = nil
    @State private var loading: Bool = true
    @State private var errorMessage: String? = nil
    @State private var sortAsc: Bool = true
    @State private var playingEpisode: EpisodeItem? = nil
    @State private var showWebView: Bool = false
    @State private var showChallengeAlert: Bool = false
    @State private var reloadNonce: Int = 0

    private var libKey: String {
        AppStorage.libraryKey(sourceId: sourceBox.id, animeId: summary.id)
    }
    private var libraryEntry: LibraryEntry? {
        vm.library[libKey]
    }
    private var webUrl: String {
        sourceBox.source.getAnimeWebUrl(animeId: summary.id)
    }
    private var sortedEpisodes: [EpisodeItem] {
        let eps = detail?.episodes ?? []
        return sortAsc ? eps.sorted { $0.number < $1.number } : eps.sorted { $0.number > $1.number }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                // Hero header
                HStack(alignment: .top, spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12).fill(TachiTheme.card)
                        let cover = (detail?.coverUrl.isEmpty == false ? detail!.coverUrl : summary.coverUrl)
                        if let url = URL(string: cover), !cover.isEmpty {
                            AsyncImage(url: url) { phase in
                                if case .success(let img) = phase {
                                    img.resizable().scaledToFill()
                                }
                            }
                        }
                    }
                    .frame(width: 116, height: 170)
                    .clipShape(RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 6) {
                        Text(detail?.title ?? summary.title)
                            .font(.title3.bold())
                            .foregroundColor(TachiTheme.textPrimary)

                        HStack(spacing: 6) {
                            if let rating = detail?.rating ?? summary.rating {
                                LangPill(text: "★ \(rating)", color: TachiTheme.amber)
                            }
                            if let year = detail?.year ?? summary.year {
                                LangPill(text: year, color: TachiTheme.textMuted)
                            }
                            if let status = detail?.status ?? summary.status {
                                LangPill(text: status, color: TachiTheme.cyan)
                            }
                        }

                        if let studio = detail?.studio, !studio.isEmpty {
                            Text("Studio: \(studio)")
                                .font(.caption)
                                .foregroundColor(TachiTheme.textMuted)
                        }

                        if let genres = detail?.genres, !genres.isEmpty {
                            Text(genres.prefix(4).joined(separator: " · "))
                                .font(.caption2)
                                .foregroundColor(TachiTheme.textMuted)
                        }
                    }
                }

                // CTA row
                if let d = detail {
                    HStack(spacing: 8) {
                        if let first = d.episodes.first {
                            Button {
                                playingEpisode = first
                            } label: {
                                Label("Watch Ep \(first.number)", systemImage: "play.fill")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(TachiTheme.accent)
                        }

                        Button {
                            vm.toggleLibrary(source: sourceBox.source, detail: d)
                        } label: {
                            Label(
                                libraryEntry != nil ? "In Library" : "Library",
                                systemImage: libraryEntry != nil ? "bookmark.fill" : "bookmark"
                            )
                            .font(.caption.bold())
                        }
                        .buttonStyle(.bordered)
                        .tint(libraryEntry != nil ? TachiTheme.cyan : TachiTheme.textPrimary)

                        if let entry = libraryEntry {
                            Menu {
                                ForEach(LibraryCategory.allCases) { cat in
                                    Button(cat.label) {
                                        vm.updateLibraryCategory(key: libKey, category: cat)
                                    }
                                }
                            } label: {
                                Text(entry.category.label)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(TachiTheme.card)
                                    .foregroundColor(TachiTheme.textPrimary)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                        }
                    }
                }

                if let syn = detail?.synopsis, !syn.isEmpty {
                    Text(syn)
                        .font(.footnote)
                        .foregroundColor(TachiTheme.textMuted)
                        .lineSpacing(4)
                }

                if let err = errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(err)
                            .font(.caption)
                            .foregroundColor(Color(red: 252 / 255, green: 165 / 255, blue: 165 / 255))
                        HStack(spacing: 8) {
                            if webUrl.lowercased().hasPrefix("http") {
                                Button("Open WebView") { showWebView = true }
                                    .buttonStyle(.borderedProminent)
                            }
                            Button("Retry") { reloadNonce += 1 }
                                .buttonStyle(.bordered)
                        }
                    }
                }

                // Episodes header
                HStack {
                    Text("Episodes (\(detail?.episodes.count ?? 0))")
                        .font(.headline)
                        .foregroundColor(TachiTheme.textPrimary)
                    Spacer()
                    Button {
                        sortAsc.toggle()
                    } label: {
                        Label(sortAsc ? "1 → End" : "Latest First", systemImage: "arrow.up.arrow.down")
                            .font(.caption.bold())
                            .foregroundColor(TachiTheme.cyan)
                    }
                }

                if loading {
                    ProgressView()
                        .tint(TachiTheme.cyan)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 24)
                } else if let d = detail {
                    LazyVStack(spacing: 8) {
                        ForEach(sortedEpisodes) { ep in
                            episodeRow(d, ep)
                        }
                    }
                }
            }
            .padding(16)
        }
        .background(TachiTheme.bg)
        .navigationTitle(sourceBox.source.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if webUrl.lowercased().hasPrefix("http") {
                    Button {
                        showWebView = true
                    } label: {
                        Image(systemName: "globe")
                            .foregroundColor(TachiTheme.cyan)
                    }
                }
            }
        }
        .task(id: reloadNonce) {
            await loadDetails()
        }
        .fullScreenCover(item: $playingEpisode) { ep in
            if let d = detail {
                VideoPlayerView(sourceBox: sourceBox, anime: d, episode: ep, vm: vm)
            }
        }
        .sheet(isPresented: $showWebView) {
            WebViewVerificationSheet(initialUrl: webUrl, title: "\(summary.title) · WebView") {
                reloadNonce += 1
            }
        }
        .alert("Verification Required", isPresented: $showChallengeAlert) {
            Button("Open WebView") { showWebView = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(sourceBox.source.name) requires a browser check / CAPTCHA. Complete it in WebView and tap Done.")
        }
    }

    private func episodeRow(_ d: AnimeDetail, _ ep: EpisodeItem) -> some View {
        let key = AppStorage.progressKey(sourceId: sourceBox.id, animeId: d.id, episodeId: ep.id)
        let prog = vm.history[key]
        let watched = prog?.completed == true
        let pct: Double = {
            if let prog, prog.durationSeconds > 0 {
                return min(1.0, max(0.0, prog.positionSeconds / prog.durationSeconds))
            }
            return 0.0
        }()

        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Button {
                    playingEpisode = ep
                } label: {
                    HStack(spacing: 10) {
                        LangPill(text: "EP \(ep.number)")
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ep.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(watched ? TachiTheme.textMuted : TachiTheme.textPrimary)
                                .lineLimit(1)
                            if let dur = ep.duration {
                                Text(dur)
                                    .font(.caption2)
                                    .foregroundColor(TachiTheme.textMuted)
                            }
                        }
                        Spacer()
                    }
                }
                .buttonStyle(.plain)

                Button {
                    vm.toggleEpisodeWatched(source: sourceBox.source, anime: d, episode: ep, currentlyWatched: watched)
                } label: {
                    Image(systemName: watched ? "checkmark.circle.fill" : "circle")
                        .foregroundColor(watched ? TachiTheme.green : TachiTheme.textMuted)
                }
            }
            .padding(12)

            if pct > 0 && !watched {
                ProgressView(value: pct)
                    .tint(TachiTheme.cyan)
                    .scaleEffect(x: 1, y: 0.5)
            }
        }
        .background(TachiTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func loadDetails() async {
        loading = true
        errorMessage = nil
        do {
            let loaded = try await sourceBox.source.getDetails(animeId: summary.id)
            let resolvedTitle = (!loaded.title.isEmpty && loaded.title != "Anime") ? loaded.title : summary.title
            let resolvedCover = loaded.coverUrl.isEmpty ? summary.coverUrl : loaded.coverUrl
            detail = AnimeDetail(
                id: loaded.id,
                title: resolvedTitle,
                coverUrl: resolvedCover,
                bannerUrl: loaded.bannerUrl,
                synopsis: loaded.synopsis,
                genres: loaded.genres,
                studio: loaded.studio,
                rating: loaded.rating ?? summary.rating,
                year: loaded.year ?? summary.year,
                status: loaded.status ?? summary.status,
                episodes: loaded.episodes
            )
        } catch {
            errorMessage = error.localizedDescription
            if isVerificationError(errorMessage) && webUrl.lowercased().hasPrefix("http") {
                showChallengeAlert = true
            }
        }
        loading = false
    }
}
