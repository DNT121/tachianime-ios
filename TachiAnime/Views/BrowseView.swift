import SwiftUI

enum BrowseSegment: String, CaseIterable, Identifiable {
    case sources = "Sources"
    case extensions = "Extensions"
    case search = "Search"

    var id: String { rawValue }
}

struct BrowseView: View {
    @ObservedObject var vm: AppViewModel
    @State private var segment: BrowseSegment = .sources

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Browse Section", selection: $segment) {
                    Text("Sources (\(vm.activeSources.count))").tag(BrowseSegment.sources)
                    Text("Extensions").tag(BrowseSegment.extensions)
                    Text("Search").tag(BrowseSegment.search)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(TachiTheme.surface)

                switch segment {
                case .sources:
                    SourcesTabContent(vm: vm, onOpenExtensions: { segment = .extensions })
                case .extensions:
                    ExtensionsTabContent(vm: vm)
                case .search:
                    GlobalSearchTabContent(vm: vm)
                }
            }
            .background(TachiTheme.bg)
            .navigationTitle("Browse")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct SourcesTabContent: View {
    @ObservedObject var vm: AppViewModel
    let onOpenExtensions: () -> Void

    @State private var filterText: String = ""
    @State private var showLanguageSheet: Bool = false

    private static let popularLangOrder = ["en", "ar", "fr", "it"]

    private var availableLangs: [LanguageMeta] {
        var codes = Set(vm.activeSources.map { $0.source.lang })
        // Always pin English, Arabic, French, Italian at the front of the filter
        for pop in Self.popularLangOrder { codes.insert(pop) }
        return codes.map { LanguageCatalog.get($0) }.sorted {
            if $0.sortOrder != $1.sortOrder { return $0.sortOrder < $1.sortOrder }
            return $0.name < $1.name
        }
    }

    private func countForLang(_ code: String) -> Int {
        vm.activeSources.filter { $0.source.lang == code }.count
    }

    private var filtered: [SourceBox] {
        vm.activeSources.filter { box in
            let matchesLang = vm.enabledLangs.isEmpty || vm.enabledLangs.contains(box.source.lang)
            let matchesText = filterText.trimmingCharacters(in: .whitespaces).isEmpty
                || box.source.name.localizedCaseInsensitiveContains(filterText)
                || box.source.description.localizedCaseInsensitiveContains(filterText)
            return matchesLang && matchesText
        }
    }

    private var pinned: [SourceBox] {
        filtered.filter { vm.pinnedIds.contains($0.id) }
    }

    private var grouped: [(LanguageMeta, [SourceBox])] {
        let dict = Dictionary(grouping: filtered, by: { $0.source.lang })
        return dict.map { (code, list) in
            (LanguageCatalog.get(code), list.sorted { $0.source.name < $1.source.name })
        }.sorted {
            if $0.0.sortOrder != $1.0.sortOrder { return $0.0.sortOrder < $1.0.sortOrder }
            return $0.0.name < $1.0.name
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Anime Sources")
                            .font(.title2.bold())
                            .foregroundColor(TachiTheme.textPrimary)
                        Text(
                            vm.enabledLangs.isEmpty
                                ? "Showing all languages · Tap languages to filter"
                                : "Filtered to \(vm.enabledLangs.count) language(s)"
                        )
                        .font(.caption)
                        .foregroundColor(TachiTheme.textMuted)
                    }
                    Spacer()
                    Button {
                        showLanguageSheet = true
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.title3)
                            .foregroundColor(vm.enabledLangs.isEmpty ? TachiTheme.cyan : TachiTheme.amber)
                    }
                    .padding(.trailing, 4)

                    Button {
                        onOpenExtensions()
                    } label: {
                        Label("Add Repo", systemImage: "plus")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TachiTheme.accent)
                }

                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .foregroundColor(TachiTheme.textMuted)
                    TextField("Filter installed sources...", text: $filterText)
                        .foregroundColor(TachiTheme.textPrimary)
                }
                .padding(10)
                .background(TachiTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 11))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        langChip(
                            title: "All (\(vm.activeSources.count))",
                            active: vm.enabledLangs.isEmpty
                        ) {
                            vm.clearLanguageFilters()
                        }
                        ForEach(availableLangs) { lang in
                            let cnt = countForLang(lang.code)
                            let label = "\(lang.name) (\(cnt))"
                            langChip(
                                title: label,
                                active: vm.enabledLangs.contains(lang.code)
                            ) {
                                vm.toggleLanguageFilter(lang.code)
                            }
                        }
                    }
                }

                if filtered.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "globe")
                            .font(.largeTitle)
                            .foregroundColor(TachiTheme.cyan)
                        Text("No sources match selected languages")
                            .font(.subheadline.bold())
                            .foregroundColor(TachiTheme.textPrimary)
                        Button("Show All Languages") {
                            vm.clearLanguageFilters()
                        }
                        .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                } else {
                    if !pinned.isEmpty {
                        sectionHeader(title: "Pinned Sources", subtitle: "", count: pinned.count)
                        ForEach(pinned) { box in
                            sourceRow(box)
                        }
                    }

                    ForEach(grouped, id: \.0.code) { (lang, items) in
                        sectionHeader(
                            title: lang.name,
                            subtitle: (lang.nativeName != lang.name && lang.code != "multi") ? lang.nativeName : "",
                            count: items.count
                        )
                        ForEach(items) { box in
                            sourceRow(box)
                        }
                    }
                }
            }
            .padding(16)
        }
        .sheet(isPresented: $showLanguageSheet) {
            NavigationStack {
                List {
                    Section("Popular Languages") {
                        ForEach(Self.popularLangOrder, id: \.self) { code in
                            languageChecklistRow(LanguageCatalog.get(code))
                        }
                    }
                    .listRowBackground(TachiTheme.card)

                    let others = availableLangs.filter { !Self.popularLangOrder.contains($0.code) }
                    if !others.isEmpty {
                        Section("Other Languages") {
                            ForEach(others) { lang in
                                languageChecklistRow(lang)
                            }
                        }
                        .listRowBackground(TachiTheme.card)
                    }
                }
                .scrollContentBackground(.hidden)
                .background(TachiTheme.bg)
                .navigationTitle("Filter Source Languages")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if !vm.enabledLangs.isEmpty {
                            Button("Show All") { vm.clearLanguageFilters() }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showLanguageSheet = false }
                            .fontWeight(.bold)
                    }
                }
            }
            .presentationDetents([.medium, .large])
        }
    }

    private func languageChecklistRow(_ lang: LanguageMeta) -> some View {
        let selected = vm.enabledLangs.contains(lang.code)
        let cnt = countForLang(lang.code)
        return Button {
            vm.toggleLanguageFilter(lang.code)
        } label: {
            HStack(spacing: 10) {
                LangPill(text: lang.badge)
                VStack(alignment: .leading, spacing: 1) {
                    Text(lang.name)
                        .foregroundColor(TachiTheme.textPrimary)
                        .font(.subheadline.weight(.semibold))
                    if lang.nativeName != lang.name && lang.code != "multi" {
                        Text(lang.nativeName)
                            .foregroundColor(TachiTheme.textMuted)
                            .font(.caption2)
                    }
                }
                Spacer()
                Text("\(cnt)")
                    .font(.caption)
                    .foregroundColor(TachiTheme.textMuted)
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(selected ? TachiTheme.cyan : TachiTheme.textMuted)
            }
        }
    }

    private func langChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundColor(active ? .white : TachiTheme.textMuted)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(active ? TachiTheme.accent : TachiTheme.card)
                .clipShape(Capsule())
        }
    }

    private func sectionHeader(title: String, subtitle: String, count: Int) -> some View {
        HStack(spacing: 7) {
            Circle()
                .fill(TachiTheme.cyan)
                .frame(width: 8, height: 8)
            Text(title)
                .font(.subheadline.bold())
                .foregroundColor(TachiTheme.textPrimary)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(TachiTheme.textMuted)
            }
            Text("\(count)")
                .font(.caption2.bold())
                .foregroundColor(TachiTheme.textMuted)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(TachiTheme.card)
                .clipShape(Capsule())
        }
        .padding(.top, 6)
    }

    private func sourceRow(_ box: SourceBox) -> some View {
        let src = box.source
        let langMeta = LanguageCatalog.get(src.lang)
        let isPinned = vm.pinnedIds.contains(box.id)

        return HStack(spacing: 12) {
            NavigationLink {
                SourceCatalogView(sourceBox: box, initialLatest: false, vm: vm)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(TachiTheme.avatarColor(for: src.id))
                        Text(String(src.name.prefix(2)).uppercased())
                            .font(.subheadline.weight(.heavy))
                            .foregroundColor(.white)
                    }
                    .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(src.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(TachiTheme.textPrimary)
                                .lineLimit(1)
                            LangPill(text: langMeta.badge)
                            if src.runtime == .companionBridge {
                                LangPill(text: "BRIDGE", color: Color(red: 168 / 255, green: 85 / 255, blue: 247 / 255))
                            } else if src.isInstalledExtension {
                                LangPill(text: "JS", color: TachiTheme.green)
                            } else {
                                LangPill(text: "DEMO", color: TachiTheme.amber)
                            }
                        }
                        Text(src.description)
                            .font(.caption)
                            .foregroundColor(TachiTheme.textMuted)
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            NavigationLink {
                SourceCatalogView(sourceBox: box, initialLatest: true, vm: vm)
            } label: {
                Image(systemName: "clock")
                    .foregroundColor(TachiTheme.textMuted)
                    .padding(6)
            }

            Button {
                vm.togglePin(box.id)
            } label: {
                Image(systemName: isPinned ? "pin.fill" : "pin")
                    .foregroundColor(isPinned ? TachiTheme.amber : TachiTheme.textMuted)
                    .padding(6)
            }
        }
        .padding(12)
        .background(TachiTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct ExtensionsTabContent: View {
    @ObservedObject var vm: AppViewModel
    @State private var bridgeInput: String = ""
    @State private var repoInput: String = ""
    @State private var searchText: String = ""
    @State private var selectedLang: String = "all"
    @State private var onlyRunnable: Bool = false

    private var installedIds: Set<String> {
        Set(vm.installedExtensions.map { $0.id })
    }

    private var availableLangs: [LanguageMeta] {
        Set(vm.repoExtensions.map { $0.lang })
            .map { LanguageCatalog.get($0) }
            .sorted { $0.sortOrder < $1.sortOrder }
    }

    private var filtered: [RepoExtensionItem] {
        vm.repoExtensions.filter { ext in
            if onlyRunnable && !ext.runtime.isRunnableOnIOS { return false }
            if selectedLang != "all" && ext.lang != selectedLang { return false }
            if !searchText.trimmingCharacters(in: .whitespaces).isEmpty {
                return ext.name.localizedCaseInsensitiveContains(searchText)
                    || ext.lang.localizedCaseInsensitiveContains(searchText)
                    || ext.description.localizedCaseInsensitiveContains(searchText)
            }
            return true
        }
    }

    private var grouped: [(LanguageMeta, [RepoExtensionItem])] {
        Dictionary(grouping: filtered, by: { $0.lang })
            .map { (LanguageCatalog.get($0.key), $0.value.sorted { $0.name < $1.name }) }
            .sorted { $0.0.sortOrder < $1.0.sortOrder }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                // Companion Bridge Server Card (connects to TachiAnime Android to use APK extensions on iOS)
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Android Companion Bridge")
                            .font(.headline)
                            .foregroundColor(TachiTheme.textPrimary)
                        Spacer()
                        if vm.companionConnected {
                            LangPill(text: "\(vm.companionSourceCount) LIVE", color: TachiTheme.green)
                        }
                    }

                    Text("Connect to TachiAnime Android on your PC emulator or Android device to stream all installed .apk extensions right on your iPhone.")
                        .font(.caption)
                        .foregroundColor(TachiTheme.textMuted)

                    HStack(spacing: 8) {
                        TextField("http://192.168.x.x:8787", text: $bridgeInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(10)
                            .background(TachiTheme.bg)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .foregroundColor(TachiTheme.textPrimary)

                        Button(vm.companionConnected ? "Sync" : "Connect") {
                            Task { await vm.connectCompanionServer(bridgeInput) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(red: 139 / 255, green: 92 / 255, blue: 246 / 255))
                        .disabled(bridgeInput.trimmingCharacters(in: .whitespaces).isEmpty || vm.syncingCompanion)
                    }

                    if vm.syncingCompanion {
                        ProgressView().tint(TachiTheme.cyan)
                    }

                    if vm.companionConnected {
                        HStack {
                            Text("Connected: \(vm.companionServerUrl)")
                                .font(.caption2)
                                .foregroundColor(TachiTheme.cyan)
                                .lineLimit(1)
                            Spacer()
                            Button("Disconnect", role: .destructive) {
                                vm.disconnectCompanionServer()
                                bridgeInput = ""
                            }
                            .font(.caption2.bold())
                        }
                    }
                }
                .padding(14)
                .background(TachiTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .onAppear {
                    if bridgeInput.isEmpty && !vm.companionServerUrl.isEmpty {
                        bridgeInput = vm.companionServerUrl
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("JS Extension Repositories (\(vm.repos.count))")
                            .font(.headline)
                            .foregroundColor(TachiTheme.textPrimary)
                        Spacer()
                        Button {
                            Task { await vm.refreshAllRepos() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .foregroundColor(TachiTheme.cyan)
                        }
                        .disabled(vm.syncingRepos)
                    }

                    Text("Paste any TachiAnime repo.json or Mangayomi JS anime_index.json URL to install native JavaScriptCore anime sources.")
                        .font(.caption)
                        .foregroundColor(TachiTheme.textMuted)

                    HStack(spacing: 8) {
                        TextField("https://.../anime_index.json", text: $repoInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(10)
                            .background(TachiTheme.bg)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .foregroundColor(TachiTheme.textPrimary)

                        Button("Add") {
                            let url = repoInput
                            repoInput = ""
                            Task { await vm.addRepo(url) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(TachiTheme.accent)
                        .disabled(repoInput.trimmingCharacters(in: .whitespaces).isEmpty || vm.syncingRepos)
                    }

                    if vm.syncingRepos {
                        ProgressView()
                            .tint(TachiTheme.cyan)
                    }

                    ForEach(vm.repos) { repo in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(repo.name)
                                        .font(.subheadline.bold())
                                        .foregroundColor(TachiTheme.textPrimary)
                                    LangPill(text: repo.format.uppercased())
                                }
                                Text("\(repo.extensionCount) extensions · \(repo.url)")
                                    .font(.caption2)
                                    .foregroundColor(TachiTheme.textMuted)
                                    .lineLimit(1)
                                if let err = repo.error {
                                    Text(err)
                                        .font(.caption2)
                                        .foregroundColor(TachiTheme.red)
                                }
                            }
                            Spacer()
                            Button(role: .destructive) {
                                vm.removeRepo(repo.url)
                            } label: {
                                Image(systemName: "trash")
                                    .foregroundColor(TachiTheme.red)
                            }
                        }
                        .padding(10)
                        .background(TachiTheme.bg)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                }
                .padding(14)
                .background(TachiTheme.card)
                .clipShape(RoundedRectangle(cornerRadius: 14))

                if !vm.repoExtensions.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(TachiTheme.textMuted)
                        TextField("Search extensions...", text: $searchText)
                            .foregroundColor(TachiTheme.textPrimary)
                    }
                    .padding(10)
                    .background(TachiTheme.card)
                    .clipShape(RoundedRectangle(cornerRadius: 11))

                    Toggle("iOS-Runnable JS Only", isOn: $onlyRunnable)
                        .font(.caption.bold())
                        .foregroundColor(TachiTheme.textPrimary)
                        .tint(TachiTheme.accent)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Button("All (\(vm.repoExtensions.count))") { selectedLang = "all" }
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selectedLang == "all" ? TachiTheme.accent : TachiTheme.card)
                                .foregroundColor(selectedLang == "all" ? .white : TachiTheme.textMuted)
                                .clipShape(Capsule())
                            ForEach(availableLangs) { lang in
                                Button(lang.name) { selectedLang = lang.code }
                                    .font(.caption.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selectedLang == lang.code ? TachiTheme.accent : TachiTheme.card)
                                    .foregroundColor(selectedLang == lang.code ? .white : TachiTheme.textMuted)
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    ForEach(grouped, id: \.0.code) { (lang, list) in
                        HStack(spacing: 6) {
                            Circle().fill(TachiTheme.cyan).frame(width: 8, height: 8)
                            Text(lang.name).font(.subheadline.bold()).foregroundColor(TachiTheme.textPrimary)
                            Text("\(list.count)").font(.caption2).foregroundColor(TachiTheme.textMuted)
                        }
                        .padding(.top, 6)

                        ForEach(list) { ext in
                            extensionRow(ext, lang: lang)
                        }
                    }
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "puzzlepiece.extension")
                            .font(.largeTitle)
                            .foregroundColor(TachiTheme.cyan)
                        Text("No External JS Repos Added")
                            .font(.headline)
                            .foregroundColor(TachiTheme.textPrimary)
                        Text("Paste a TachiAnime repo.json or Mangayomi JS anime_index.json URL above.")
                            .font(.caption)
                            .foregroundColor(TachiTheme.textMuted)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
                }
            }
            .padding(16)
        }
    }

    private func extensionRow(_ ext: RepoExtensionItem, lang: LanguageMeta) -> some View {
        let isInstalled = installedIds.contains(ext.id)
        let isBusy = vm.installingId == ext.id

        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(TachiTheme.avatarColor(for: ext.id))
                Text(String(ext.name.prefix(2)).uppercased())
                    .font(.caption.bold())
                    .foregroundColor(.white)
                if let iconStr = ext.iconUrl, let url = URL(string: iconStr) {
                    AsyncImage(url: url) { phase in
                        if case .success(let img) = phase {
                            img.resizable().scaledToFill()
                        }
                    }
                }
            }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(ext.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(TachiTheme.textPrimary)
                        .lineLimit(1)
                    LangPill(text: lang.badge)
                    LangPill(
                        text: ext.runtime.badgeLabel,
                        color: ext.runtime.isRunnableOnIOS ? TachiTheme.green : TachiTheme.amber
                    )
                }
                Text(ext.description.isEmpty ? ext.baseUrl : ext.description)
                    .font(.caption2)
                    .foregroundColor(TachiTheme.textMuted)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if !ext.runtime.isRunnableOnIOS {
                Image(systemName: "lock.fill")
                    .foregroundColor(TachiTheme.textMuted)
            } else if isInstalled {
                HStack(spacing: 6) {
                    if let box = vm.findSource(byId: ext.id) {
                        NavigationLink("Open") {
                            SourceCatalogView(sourceBox: box, initialLatest: false, vm: vm)
                        }
                        .font(.caption.bold())
                        .buttonStyle(.bordered)
                    }
                    Button(role: .destructive) {
                        vm.uninstallExtension(id: ext.id)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundColor(TachiTheme.red)
                    }
                }
            } else {
                Button {
                    Task { await vm.installExtension(ext) }
                } label: {
                    if isBusy {
                        ProgressView().tint(.white)
                    } else {
                        Text("Install").font(.caption.bold())
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(TachiTheme.accent)
                .disabled(isBusy)
            }
        }
        .padding(12)
        .background(TachiTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }
}

private struct GlobalSearchTabContent: View {
    @ObservedObject var vm: AppViewModel
    @State private var query: String = ""
    @State private var searching: Bool = false
    @State private var results: [(SourceBox, [AnimeItem])] = []

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    TextField("Search across \(vm.activeSources.count) sources...", text: $query)
                        .padding(10)
                        .background(TachiTheme.card)
                        .clipShape(RoundedRectangle(cornerRadius: 11))
                        .foregroundColor(TachiTheme.textPrimary)
                        .onSubmit { Task { await runSearch() } }

                    Button("Search") {
                        Task { await runSearch() }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(TachiTheme.accent)
                    .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || searching)
                }

                if searching {
                    ProgressView("Searching sources...")
                        .tint(TachiTheme.cyan)
                        .frame(maxWidth: .infinity)
                        .padding()
                }

                ForEach(results, id: \.0.id) { (box, items) in
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            Text(box.source.name)
                                .font(.subheadline.bold())
                                .foregroundColor(TachiTheme.textPrimary)
                            LangPill(text: LanguageCatalog.get(box.source.lang).badge)
                        }
                        if items.isEmpty {
                            Text("No matches")
                                .font(.caption)
                                .foregroundColor(TachiTheme.textMuted)
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 10) {
                                    ForEach(items) { anime in
                                        NavigationLink {
                                            AnimeDetailView(sourceBox: box, summary: anime, vm: vm)
                                        } label: {
                                            AnimePosterCard(
                                                title: anime.title,
                                                coverUrl: anime.coverUrl,
                                                badgeTopLeft: anime.rating,
                                                badgeTopRight: anime.subOrDub
                                            )
                                            .frame(width: 114)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func runSearch() async {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        searching = true
        defer { searching = false }
        var out: [(SourceBox, [AnimeItem])] = []
        for box in vm.activeSources {
            let fetched = (try? await box.source.search(query: q, page: 1).items) ?? []
            out.append((box, Array(fetched.prefix(10))))
        }
        results = out
    }
}
