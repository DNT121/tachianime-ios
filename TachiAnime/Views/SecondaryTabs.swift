import SwiftUI
import UIKit

struct LibraryTabView: View {
    @ObservedObject var vm: AppViewModel
    let onGoToBrowse: () -> Void
    @State private var selectedCategory: LibraryCategory? = nil

    private let columns = [
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
        GridItem(.flexible(), spacing: 10),
    ]

    private var entries: [LibraryEntry] {
        vm.library.values
            .filter { selectedCategory == nil || $0.category == selectedCategory }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        categoryChip(title: "All (\(vm.library.count))", active: selectedCategory == nil) {
                            selectedCategory = nil
                        }
                        ForEach(LibraryCategory.allCases) { cat in
                            let count = vm.library.values.filter { $0.category == cat }.count
                            categoryChip(title: "\(cat.label) (\(count))", active: selectedCategory == cat) {
                                selectedCategory = cat
                            }
                        }
                    }
                    .padding(.horizontal, 14)
                }
                .padding(.top, 8)

                if entries.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "bookmark")
                            .font(.largeTitle)
                            .foregroundColor(TachiTheme.cyan)
                        Text("Your library is empty")
                            .font(.headline)
                            .foregroundColor(TachiTheme.textPrimary)
                        Text("Browse sources and tap Library on any anime.")
                            .font(.caption)
                            .foregroundColor(TachiTheme.textMuted)
                        Button("Browse Sources", action: onGoToBrowse)
                            .buttonStyle(.borderedProminent)
                            .tint(TachiTheme.accent)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(entries) { entry in
                                let prefix = "\(entry.sourceId)::\(entry.animeId)::"
                                let watched = vm.history.filter { $0.key.hasPrefix(prefix) && $0.value.completed }.count
                                let unwatched = max(0, entry.totalEpisodes - watched)

                                if let box = vm.findSource(byId: entry.sourceId) {
                                    NavigationLink {
                                        AnimeDetailView(
                                            sourceBox: box,
                                            summary: AnimeItem(id: entry.animeId, title: entry.title, coverUrl: entry.coverUrl),
                                            vm: vm
                                        )
                                    } label: {
                                        AnimePosterCard(
                                            title: entry.title,
                                            coverUrl: entry.coverUrl,
                                            badgeTopRight: LanguageCatalog.get(entry.sourceLang).badge,
                                            subtitle: entry.sourceName,
                                            unwatchedCount: unwatched
                                        )
                                    }
                                    .buttonStyle(.plain)
                                } else {
                                    AnimePosterCard(
                                        title: entry.title,
                                        coverUrl: entry.coverUrl,
                                        badgeTopRight: LanguageCatalog.get(entry.sourceLang).badge,
                                        subtitle: "Source uninstalled",
                                        unwatchedCount: unwatched
                                    )
                                }
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .background(TachiTheme.bg)
            .navigationTitle("Library")
        }
    }

    private func categoryChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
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
}

struct UpdatesTabView: View {
    @ObservedObject var vm: AppViewModel

    private var entries: [LibraryEntry] {
        vm.library.values
            .filter { $0.latestEpisodeNumber > 0 }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationStack {
            Group {
                if entries.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "bell")
                            .font(.largeTitle)
                            .foregroundColor(TachiTheme.cyan)
                        Text("No updates yet")
                            .font(.headline)
                            .foregroundColor(TachiTheme.textPrimary)
                        Text("Add anime to your Library to track latest episodes here.")
                            .font(.caption)
                            .foregroundColor(TachiTheme.textMuted)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(entries) { entry in
                                if let box = vm.findSource(byId: entry.sourceId) {
                                    NavigationLink {
                                        AnimeDetailView(
                                            sourceBox: box,
                                            summary: AnimeItem(id: entry.animeId, title: entry.title, coverUrl: entry.coverUrl),
                                            vm: vm
                                        )
                                    } label: {
                                        HStack(spacing: 12) {
                                            AsyncImage(url: URL(string: entry.coverUrl)) { phase in
                                                if case .success(let img) = phase {
                                                    img.resizable().scaledToFill()
                                                } else {
                                                    TachiTheme.bg
                                                }
                                            }
                                            .frame(width: 46, height: 64)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))

                                            VStack(alignment: .leading, spacing: 4) {
                                                HStack(spacing: 6) {
                                                    Text(entry.title)
                                                        .font(.subheadline.bold())
                                                        .foregroundColor(TachiTheme.textPrimary)
                                                        .lineLimit(1)
                                                    LangPill(text: LanguageCatalog.get(entry.sourceLang).badge)
                                                }
                                                Text("Episode \(entry.latestEpisodeNumber) · \(entry.latestEpisodeTitle)")
                                                    .font(.caption)
                                                    .foregroundColor(TachiTheme.textMuted)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Image(systemName: "play.fill")
                                                .foregroundColor(TachiTheme.cyan)
                                        }
                                        .padding(12)
                                        .background(TachiTheme.card)
                                        .clipShape(RoundedRectangle(cornerRadius: 12))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .background(TachiTheme.bg)
            .navigationTitle("Updates")
        }
    }
}

struct HistoryTabView: View {
    @ObservedObject var vm: AppViewModel

    private var items: [WatchHistoryEntry] {
        vm.history.values.sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationStack {
            Group {
                if items.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.largeTitle)
                            .foregroundColor(TachiTheme.cyan)
                        Text("No watch history yet")
                            .font(.headline)
                            .foregroundColor(TachiTheme.textPrimary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 10) {
                            ForEach(items) { item in
                                let pct = item.durationSeconds > 0
                                    ? min(1.0, max(0.0, item.positionSeconds / item.durationSeconds))
                                    : 0.0
                                HStack(spacing: 12) {
                                    if let box = vm.findSource(byId: item.sourceId) {
                                        NavigationLink {
                                            AnimeDetailView(
                                                sourceBox: box,
                                                summary: AnimeItem(id: item.animeId, title: item.animeTitle, coverUrl: item.animeCover),
                                                vm: vm
                                            )
                                        } label: {
                                            historyRowBody(item, pct: pct)
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        historyRowBody(item, pct: pct)
                                    }
                                    Button(role: .destructive) {
                                        vm.removeHistoryItem(key: item.key)
                                    } label: {
                                        Image(systemName: "trash")
                                            .foregroundColor(TachiTheme.textMuted)
                                    }
                                }
                                .padding(12)
                                .background(TachiTheme.card)
                                .clipShape(RoundedRectangle(cornerRadius: 12))
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .background(TachiTheme.bg)
            .navigationTitle("History")
        }
    }

    private func historyRowBody(_ item: WatchHistoryEntry, pct: Double) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: item.animeCover)) { phase in
                if case .success(let img) = phase {
                    img.resizable().scaledToFill()
                } else {
                    TachiTheme.bg
                }
            }
            .frame(width: 46, height: 64)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(item.animeTitle)
                        .font(.subheadline.bold())
                        .foregroundColor(TachiTheme.textPrimary)
                        .lineLimit(1)
                    LangPill(text: LanguageCatalog.get(item.sourceLang).badge)
                }
                Text("Episode \(item.episodeNumber) · \(item.episodeTitle)")
                    .font(.caption)
                    .foregroundColor(TachiTheme.textMuted)
                    .lineLimit(1)
                ProgressView(value: pct)
                    .tint(item.completed ? TachiTheme.green : TachiTheme.cyan)
            }
            Spacer(minLength: 0)
        }
    }
}

struct SettingsTabView: View {
    @ObservedObject var vm: AppViewModel
    @State private var bridgeUrlDraft: String = ""
    @State private var backupSheetText: String = ""
    @State private var showBackupSheet: Bool = false
    @State private var isImportMode: Bool = false

    var body: some View {
        NavigationStack {
            List {
                Section("Visible Source Languages") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(LanguageCatalog.allKnown) { lang in
                                let active = vm.enabledLangs.contains(lang.code)
                                Button("\(lang.badge) · \(lang.name)") {
                                    vm.toggleLanguageFilter(lang.code)
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(active ? TachiTheme.accent : TachiTheme.bg)
                                .foregroundColor(active ? .white : TachiTheme.textMuted)
                                .clipShape(Capsule())
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    if !vm.enabledLangs.isEmpty {
                        Button("Show All Languages") { vm.clearLanguageFilters() }
                            .foregroundColor(TachiTheme.cyan)
                    }
                }
                .listRowBackground(TachiTheme.card)

                Section("Android Companion Bridge") {
                    TextField("http://192.168.x.x:8787", text: $bridgeUrlDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    HStack {
                        Button(vm.companionConnected ? "Reconnect & Sync" : "Connect Bridge") {
                            Task { await vm.connectCompanionServer(bridgeUrlDraft) }
                        }
                        .foregroundColor(TachiTheme.cyan)
                        Spacer()
                        if vm.companionConnected {
                            Text("\(vm.companionSourceCount) sources")
                                .font(.caption)
                                .foregroundColor(TachiTheme.green)
                        }
                    }
                    if vm.companionConnected {
                        Button("Disconnect Bridge", role: .destructive) {
                            vm.disconnectCompanionServer()
                            bridgeUrlDraft = ""
                        }
                    }
                }
                .listRowBackground(TachiTheme.card)
                .onAppear {
                    if bridgeUrlDraft.isEmpty {
                        bridgeUrlDraft = vm.companionServerUrl
                    }
                }

                Section("Sources & Runtime") {
                    Toggle(isOn: Binding(
                        get: { vm.showDemoSources },
                        set: { vm.setShowDemoSources($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Show Built-in Demo Sources")
                                .foregroundColor(TachiTheme.textPrimary)
                            Text("Built-in demo sources only play 10-min Creative Commons test clips.")
                                .font(.caption2)
                                .foregroundColor(TachiTheme.textMuted)
                        }
                    }
                    .tint(TachiTheme.accent)

                    HStack {
                        Text("Installed JS Extensions")
                        Spacer()
                        Text("\(vm.installedExtensions.count)")
                            .foregroundColor(TachiTheme.cyan)
                    }
                }
                .listRowBackground(TachiTheme.card)

                Section("Backup & Restore") {
                    Button {
                        backupSheetText = (try? AppStorage.shared.exportBackupJSON()) ?? "{}"
                        isImportMode = false
                        showBackupSheet = true
                    } label: {
                        Label("Export Backup JSON", systemImage: "square.and.arrow.up")
                    }
                    Button {
                        backupSheetText = ""
                        isImportMode = true
                        showBackupSheet = true
                    } label: {
                        Label("Import Backup JSON", systemImage: "square.and.arrow.down")
                    }
                }
                .listRowBackground(TachiTheme.card)
            }
            .scrollContentBackground(.hidden)
            .background(TachiTheme.bg)
            .navigationTitle("Settings")
            .sheet(isPresented: $showBackupSheet) {
                NavigationStack {
                    VStack(spacing: 12) {
                        TextEditor(text: $backupSheetText)
                            .font(.system(.caption, design: .monospaced))
                            .padding(8)
                            .background(TachiTheme.card)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .padding()
                    }
                    .background(TachiTheme.bg)
                    .navigationTitle(isImportMode ? "Paste Backup JSON" : "Export Backup JSON")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close") { showBackupSheet = false }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            if isImportMode {
                                Button("Restore") {
                                    do {
                                        try AppStorage.shared.importBackupJSON(backupSheetText)
                                        vm.reloadAllFromStorage()
                                        vm.showToast("Backup restored")
                                        showBackupSheet = false
                                    } catch {
                                        vm.showToast("Invalid backup JSON")
                                    }
                                }
                            } else {
                                Button("Copy") {
                                    UIPasteboard.general.string = backupSheetText
                                    vm.showToast("Copied backup JSON")
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
