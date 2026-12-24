import SwiftUI

struct SourceCatalogView: View {
    let sourceBox: SourceBox
    let initialLatest: Bool
    @ObservedObject var vm: AppViewModel

    @State private var mode: String = "popular"
    @State private var searchInput: String = ""
    @State private var activeQuery: String = ""
    @State private var items: [AnimeItem] = []
    @State private var page: Int = 1
    @State private var hasNextPage: Bool = false
    @State private var loading: Bool = true
    @State private var errorMessage: String? = nil
    @State private var showWebView: Bool = false
    @State private var showChallengeAlert: Bool = false

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button("Popular") {
                    mode = "popular"
                    activeQuery = ""
                }
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(mode == "popular" ? TachiTheme.accent : TachiTheme.card)
                .foregroundColor(mode == "popular" ? .white : TachiTheme.textMuted)
                .clipShape(Capsule())

                Button("Latest") {
                    mode = "latest"
                    activeQuery = ""
                }
                .font(.caption.bold())
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(mode == "latest" ? TachiTheme.accent : TachiTheme.card)
                .foregroundColor(mode == "latest" ? .white : TachiTheme.textMuted)
                .clipShape(Capsule())

                HStack(spacing: 6) {
                    TextField("Search...", text: $searchInput)
                        .font(.caption)
                        .foregroundColor(TachiTheme.textPrimary)
                        .onSubmit {
                            if !searchInput.trimmingCharacters(in: .whitespaces).isEmpty {
                                activeQuery = searchInput.trimmingCharacters(in: .whitespaces)
                                mode = "search"
                            }
                        }
                    Button {
                        if !searchInput.trimmingCharacters(in: .whitespaces).isEmpty {
                            activeQuery = searchInput.trimmingCharacters(in: .whitespaces)
                            mode = "search"
                        }
                    } label: {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundColor(TachiTheme.textMuted)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(TachiTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            if let err = errorMessage {
                VStack(alignment: .leading, spacing: 8) {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(Color(red: 252 / 255, green: 165 / 255, blue: 165 / 255))
                    HStack(spacing: 8) {
                        if sourceBox.source.baseUrl.lowercased().hasPrefix("http") {
                            Button("Open WebView") { showWebView = true }
                                .buttonStyle(.borderedProminent)
                        }
                        Button("Retry") { Task { await load(pageNum: 1, append: false) } }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(14)
            }

            if loading {
                Spacer()
                ProgressView()
                    .tint(TachiTheme.cyan)
                Spacer()
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(items) { anime in
                            NavigationLink {
                                AnimeDetailView(sourceBox: sourceBox, summary: anime, vm: vm)
                            } label: {
                                AnimePosterCard(
                                    title: anime.title,
                                    coverUrl: anime.coverUrl,
                                    badgeTopLeft: anime.rating,
                                    badgeTopRight: anime.subOrDub,
                                    subtitle: anime.year
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(14)

                    if hasNextPage {
                        Button("Load More") {
                            Task { await load(pageNum: page + 1, append: true) }
                        }
                        .buttonStyle(.bordered)
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        .background(TachiTheme.bg)
        .navigationTitle(sourceBox.source.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if sourceBox.source.baseUrl.lowercased().hasPrefix("http") {
                    Button {
                        showWebView = true
                    } label: {
                        Image(systemName: "globe")
                            .foregroundColor(TachiTheme.cyan)
                    }
                }
            }
        }
        .onAppear {
            if initialLatest { mode = "latest" }
        }
        .task(id: "\(mode)-\(activeQuery)") {
            await load(pageNum: 1, append: false)
        }
        .sheet(isPresented: $showWebView) {
            WebViewVerificationSheet(
                initialUrl: sourceBox.source.baseUrl,
                title: "\(sourceBox.source.name) · WebView"
            ) {
                Task { await load(pageNum: 1, append: false) }
            }
        }
        .alert("Verification Required", isPresented: $showChallengeAlert) {
            Button("Open WebView") { showWebView = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(sourceBox.source.name) requires a browser check / CAPTCHA. Open WebView to complete it and tap Done.")
        }
    }

    private func load(pageNum: Int, append: Bool) async {
        if !append { loading = true }
        errorMessage = nil
        do {
            let result: PagedAnimeResult
            switch mode {
            case "latest": result = try await sourceBox.source.getLatest(page: pageNum)
            case "search": result = try await sourceBox.source.search(query: activeQuery, page: pageNum)
            default: result = try await sourceBox.source.getPopular(page: pageNum)
            }
            items = append ? (items + result.items) : result.items
            hasNextPage = result.hasNextPage
            page = pageNum
        } catch {
            errorMessage = error.localizedDescription
            if isVerificationError(errorMessage) && sourceBox.source.baseUrl.lowercased().hasPrefix("http") {
                showChallengeAlert = true
            }
        }
        loading = false
    }
}
