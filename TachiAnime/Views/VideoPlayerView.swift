import AVFoundation
import AVKit
import SwiftUI

struct VideoPlayerView: View {
    let sourceBox: SourceBox
    let anime: AnimeDetail
    @State var episode: EpisodeItem
    @ObservedObject var vm: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var streams: [VideoStream] = []
    @State private var selectedIndex: Int = 0
    @State private var loading: Bool = true
    @State private var errorMessage: String? = nil
    @State private var player: AVPlayer? = nil
    @State private var speed: Float = 1.0
    @State private var showServerSheet: Bool = false
    @State private var showWebView: Bool = false
    @State private var showChallengeAlert: Bool = false
    @State private var reloadNonce: Int = 0
    @State private var timeObserver: Any? = nil

    private var epIndex: Int {
        anime.episodes.firstIndex(where: { $0.id == episode.id }) ?? -1
    }
    private var prevEpisode: EpisodeItem? {
        epIndex > 0 ? anime.episodes[epIndex - 1] : nil
    }
    private var nextEpisode: EpisodeItem? {
        (epIndex >= 0 && epIndex < anime.episodes.count - 1) ? anime.episodes[epIndex + 1] : nil
    }
    private var activeStream: VideoStream? {
        streams.indices.contains(selectedIndex) ? streams[selectedIndex] : nil
    }
    private var webUrl: String {
        sourceBox.source.getEpisodeWebUrl(episodeId: episode.id, animeId: anime.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top HUD
            HStack(spacing: 10) {
                Button {
                    saveCurrentProgress()
                    cleanupPlayer()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 34, height: 34)
                        .background(TachiTheme.card)
                        .clipShape(Circle())
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(anime.title)
                        .font(.subheadline.bold())
                        .foregroundColor(TachiTheme.textPrimary)
                        .lineLimit(1)
                    Text("Ep \(episode.number) · \(episode.title)" + (activeStream.map { " · \($0.quality)" } ?? ""))
                        .font(.caption)
                        .foregroundColor(TachiTheme.textMuted)
                        .lineLimit(1)
                }

                Spacer()

                if !streams.isEmpty {
                    Button {
                        showServerSheet = true
                    } label: {
                        Label("Servers (\(streams.count))", systemImage: "server.rack")
                            .font(.caption.bold())
                            .foregroundColor(TachiTheme.cyan)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(TachiTheme.card)
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(TachiTheme.bg)

            // Native AVPlayer Surface
            ZStack {
                Color.black
                if loading {
                    ProgressView("Resolving streams...")
                        .tint(TachiTheme.cyan)
                        .foregroundColor(.white)
                } else if let err = errorMessage {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundColor(TachiTheme.red)
                        Text(err)
                            .font(.caption)
                            .foregroundColor(Color(red: 252 / 255, green: 165 / 255, blue: 165 / 255))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                        HStack(spacing: 10) {
                            if webUrl.lowercased().hasPrefix("http") {
                                Button("Open WebView") { showWebView = true }
                                    .buttonStyle(.borderedProminent)
                            }
                            Button("Retry") { reloadNonce += 1 }
                                .buttonStyle(.bordered)
                        }
                    }
                } else if let avPlayer = player {
                    VideoPlayer(player: avPlayer)
                        .ignoresSafeArea(.container, edges: .horizontal)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Bottom Anime Quick Controls
            HStack(spacing: 10) {
                Button {
                    seekBy(85)
                } label: {
                    Label("+85s OP", systemImage: "forward.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(TachiTheme.card)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }

                Button {
                    cycleSpeed()
                } label: {
                    Text(String(format: "%.2gx", speed))
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(TachiTheme.card)
                        .foregroundColor(TachiTheme.cyan)
                        .clipShape(Capsule())
                }

                Spacer()

                if let prev = prevEpisode {
                    Button("Prev") {
                        saveCurrentProgress()
                        episode = prev
                    }
                    .font(.caption.bold())
                    .buttonStyle(.bordered)
                }

                if let next = nextEpisode {
                    Button("Next Ep \(next.number)") {
                        saveCurrentProgress()
                        episode = next
                    }
                    .font(.caption.bold())
                    .buttonStyle(.borderedProminent)
                    .tint(TachiTheme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(TachiTheme.bg)
        }
        .background(Color.black)
        .task(id: "\(episode.id)-\(reloadNonce)") {
            await loadEpisodeStreams()
        }
        .onDisappear {
            saveCurrentProgress()
            cleanupPlayer()
        }
        .sheet(isPresented: $showServerSheet) {
            NavigationStack {
                List(streams.indices, id: \.self) { idx in
                    let track = streams[idx]
                    Button {
                        selectedIndex = idx
                        showServerSheet = false
                        mountPlayer(for: track)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(track.server)
                                    .font(.headline)
                                    .foregroundColor(TachiTheme.textPrimary)
                                Text("\(track.quality) · \(track.isHls ? "HLS" : "MP4")")
                                    .font(.caption)
                                    .foregroundColor(TachiTheme.textMuted)
                            }
                            Spacer()
                            if idx == selectedIndex {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(TachiTheme.cyan)
                            }
                        }
                    }
                    .listRowBackground(TachiTheme.card)
                }
                .scrollContentBackground(.hidden)
                .background(TachiTheme.bg)
                .navigationTitle("Video Servers & Quality")
                .navigationBarTitleDisplayMode(.inline)
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showWebView) {
            WebViewVerificationSheet(
                initialUrl: webUrl,
                title: "Ep \(episode.number) · WebView"
            ) {
                reloadNonce += 1
            }
        }
        .alert("Verification Required", isPresented: $showChallengeAlert) {
            Button("Open WebView") { showWebView = true }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("\(sourceBox.source.name) requires a browser check / CAPTCHA. Open WebView to complete it and tap Done.")
        }
    }

    private func loadEpisodeStreams() async {
        cleanupPlayer()
        loading = true
        errorMessage = nil
        selectedIndex = 0
        do {
            let list = try await sourceBox.source.getVideoStreams(episodeId: episode.id, animeId: anime.id)
            streams = list
            if let first = list.first {
                mountPlayer(for: first)
            } else {
                errorMessage = "No playable video streams returned by \(sourceBox.source.name)."
            }
        } catch {
            errorMessage = error.localizedDescription
            if isVerificationError(errorMessage) && webUrl.lowercased().hasPrefix("http") {
                showChallengeAlert = true
            }
        }
        loading = false
    }

    private func mountPlayer(for stream: VideoStream) {
        cleanupPlayer()
        guard let url = URL(string: stream.url) else {
            errorMessage = "Invalid video URL: \(stream.url)"
            return
        }

        // Configure audio session for media playback
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)

        var options: [String: Any] = [:]
        var mergedHeaders = stream.headers
        if mergedHeaders["User-Agent"] == nil {
            mergedHeaders["User-Agent"] = NetworkClient.shared.defaultUserAgent
        }
        if !mergedHeaders.isEmpty {
            options["AVURLAssetHTTPHeaderFieldsKey"] = mergedHeaders
        }

        let asset = AVURLAsset(url: url, options: options)
        let item = AVPlayerItem(asset: asset)
        let avPlayer = AVPlayer(playerItem: item)

        let progKey = AppStorage.progressKey(sourceId: sourceBox.id, animeId: anime.id, episodeId: episode.id)
        if let saved = vm.history[progKey], !saved.completed, saved.positionSeconds > 5 {
            avPlayer.seek(to: CMTime(seconds: saved.positionSeconds, preferredTimescale: 600))
        }

        let interval = CMTime(seconds: 5, preferredTimescale: 1)
        let currentSource = sourceBox.source
        let currentAnime = anime
        let currentEpisode = episode
        let viewModel = vm
        timeObserver = avPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak avPlayer] _ in
            guard let avPlayer, let item = avPlayer.currentItem else { return }
            let pos = CMTimeGetSeconds(avPlayer.currentTime())
            let dur = CMTimeGetSeconds(item.duration)
            if pos.isFinite && dur.isFinite && dur > 1 {
                Task { @MainActor in
                    viewModel.saveWatchProgress(
                        source: currentSource,
                        anime: currentAnime,
                        episode: currentEpisode,
                        positionSeconds: pos,
                        durationSeconds: dur
                    )
                }
            }
        }

        self.player = avPlayer
        avPlayer.play()
        avPlayer.rate = speed
    }

    private func seekBy(_ seconds: Double) {
        guard let avPlayer = player else { return }
        let curr = CMTimeGetSeconds(avPlayer.currentTime())
        let target = max(0, curr + seconds)
        avPlayer.seek(to: CMTime(seconds: target, preferredTimescale: 600))
    }

    private func cycleSpeed() {
        switch speed {
        case 1.0: speed = 1.25
        case 1.25: speed = 1.5
        case 1.5: speed = 2.0
        default: speed = 1.0
        }
        player?.rate = speed
    }

    private func saveCurrentProgress() {
        guard let avPlayer = player,
              let item = avPlayer.currentItem else { return }
        let pos = CMTimeGetSeconds(avPlayer.currentTime())
        let dur = CMTimeGetSeconds(item.duration)
        if pos.isFinite && dur.isFinite && dur > 1 {
            vm.saveWatchProgress(
                source: sourceBox.source,
                anime: anime,
                episode: episode,
                positionSeconds: pos,
                durationSeconds: dur
            )
        }
    }

    private func cleanupPlayer() {
        if let obs = timeObserver, let avPlayer = player {
            avPlayer.removeTimeObserver(obs)
        }
        timeObserver = nil
        player?.pause()
        player = nil
    }
}
