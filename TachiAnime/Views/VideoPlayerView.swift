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
    @State private var showTracksSheet: Bool = false
    @State private var showWebView: Bool = false
    @State private var showChallengeAlert: Bool = false
    @State private var reloadNonce: Int = 0
    @State private var timeObserver: Any? = nil
    @State private var cueObserver: Any? = nil
    @State private var statusObservation: NSKeyValueObservation? = nil

    // Embedded HLS/MP4 audio & subtitle tracks (AVMediaSelectionGroup)
    @State private var audioGroup: AVMediaSelectionGroup? = nil
    @State private var audioOptions: [AVMediaSelectionOption] = []
    @State private var selectedAudioIndex: Int = 0
    @State private var embeddedSubGroup: AVMediaSelectionGroup? = nil
    @State private var embeddedSubOptions: [AVMediaSelectionOption] = []
    @State private var selectedEmbeddedSubIndex: Int? = nil

    // External sidecar VTT/SRT subtitle tracks
    @State private var selectedExternalSubIndex: Int? = nil
    @State private var parsedCues: [SubtitleCue] = []
    @State private var activeCueText: String = ""

    // Separate sidecar audio track (synced AVPlayer when extension supplies separate audio URLs)
    @State private var externalAudioPlayer: AVPlayer? = nil
    @State private var selectedExternalAudioIndex: Int? = nil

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
            HStack(spacing: 8) {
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

                if activeStream != nil {
                    Button {
                        showTracksSheet = true
                    } label: {
                        Image(systemName: "captions.bubble.fill")
                            .font(.subheadline)
                            .foregroundColor(
                                (selectedExternalSubIndex != nil || selectedEmbeddedSubIndex != nil)
                                    ? TachiTheme.cyan
                                    : TachiTheme.textPrimary
                            )
                            .frame(width: 34, height: 34)
                            .background(TachiTheme.card)
                            .clipShape(Circle())
                    }
                }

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

            // Native AVPlayer Surface + Crisp Subtitle Overlay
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

                    if !activeCueText.isEmpty {
                        VStack {
                            Spacer()
                            Text(activeCueText)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(.white)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.black.opacity(0.68))
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                                .shadow(color: .black, radius: 3, x: 0, y: 1)
                                .padding(.horizontal, 20)
                                .padding(.bottom, 44)
                        }
                        .allowsHitTesting(false)
                    }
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

                Button {
                    showTracksSheet = true
                } label: {
                    Label("Audio / CC", systemImage: "waveform")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(TachiTheme.card)
                        .foregroundColor(TachiTheme.textPrimary)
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
        .sheet(isPresented: $showTracksSheet) {
            tracksPickerSheet
                .task {
                    if let avPlayer = player,
                       let item = avPlayer.currentItem,
                       let asset = item.asset as? AVURLAsset,
                       let stream = activeStream {
                        await discoverAndConfigureMediaTracks(
                            asset: asset,
                            item: item,
                            avPlayer: avPlayer,
                            stream: stream,
                            forceAutoSelect: false
                        )
                    }
                }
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

    private var tracksPickerSheet: some View {
        NavigationStack {
            List {
                // Embedded Audio Tracks (HLS/MP4 multi-audio)
                Section("Audio Tracks") {
                    if !audioOptions.isEmpty {
                        ForEach(audioOptions.indices, id: \.self) { idx in
                            let opt = audioOptions[idx]
                            Button {
                                selectEmbeddedAudio(index: idx)
                            } label: {
                                HStack {
                                    Text(opt.displayName)
                                        .foregroundColor(TachiTheme.textPrimary)
                                    Spacer()
                                    if selectedExternalAudioIndex == nil && selectedAudioIndex == idx {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(TachiTheme.cyan)
                                    }
                                }
                            }
                        }
                    }

                    if let extAudios = activeStream?.audioTracks, !extAudios.isEmpty {
                        ForEach(extAudios.indices, id: \.self) { idx in
                            let aud = extAudios[idx]
                            Button {
                                selectExternalAudio(index: idx, track: aud)
                            } label: {
                                HStack {
                                    Text("\(aud.lang) (External)")
                                        .foregroundColor(TachiTheme.textPrimary)
                                    Spacer()
                                    if selectedExternalAudioIndex == idx {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(TachiTheme.cyan)
                                    }
                                }
                            }
                        }
                    }

                    if audioOptions.isEmpty && (activeStream?.audioTracks.isEmpty ?? true) {
                        Text("Default audio track")
                            .font(.caption)
                            .foregroundColor(TachiTheme.textMuted)
                    }
                }
                .listRowBackground(TachiTheme.card)

                // Subtitles (External VTT/SRT + Embedded HLS)
                Section("Subtitles") {
                    Button {
                        disableSubtitles()
                    } label: {
                        HStack {
                            Text("Off")
                                .foregroundColor(TachiTheme.textPrimary)
                            Spacer()
                            if selectedExternalSubIndex == nil && selectedEmbeddedSubIndex == nil {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(TachiTheme.cyan)
                            }
                        }
                    }

                    if let extSubs = activeStream?.subtitles, !extSubs.isEmpty {
                        ForEach(extSubs.indices, id: \.self) { idx in
                            let sub = extSubs[idx]
                            Button {
                                selectExternalSubtitle(index: idx, sub: sub)
                            } label: {
                                HStack {
                                    Text(sub.lang)
                                        .foregroundColor(TachiTheme.textPrimary)
                                    Spacer()
                                    if selectedExternalSubIndex == idx {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(TachiTheme.cyan)
                                    }
                                }
                            }
                        }
                    }

                    if !embeddedSubOptions.isEmpty {
                        ForEach(embeddedSubOptions.indices, id: \.self) { idx in
                            let opt = embeddedSubOptions[idx]
                            Button {
                                selectEmbeddedSubtitle(index: idx)
                            } label: {
                                HStack {
                                    Text("\(opt.displayName) (Embedded)")
                                        .foregroundColor(TachiTheme.textPrimary)
                                    Spacer()
                                    if selectedEmbeddedSubIndex == idx {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundColor(TachiTheme.cyan)
                                    }
                                }
                            }
                        }
                    }
                }
                .listRowBackground(TachiTheme.card)
            }
            .scrollContentBackground(.hidden)
            .background(TachiTheme.bg)
            .navigationTitle("Audio & Subtitles")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showTracksSheet = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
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

        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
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
        avPlayer.isMuted = false
        avPlayer.volume = 1.0

        let progKey = AppStorage.progressKey(sourceId: sourceBox.id, animeId: anime.id, episodeId: episode.id)
        if let saved = vm.history[progKey], !saved.completed, saved.positionSeconds > 5 {
            avPlayer.seek(to: CMTime(seconds: saved.positionSeconds, preferredTimescale: 600))
        }

        // Load embedded multi-audio & subtitle groups immediately AND again once item is readyToPlay
        Task {
            await discoverAndConfigureMediaTracks(
                asset: asset,
                item: item,
                avPlayer: avPlayer,
                stream: stream,
                forceAutoSelect: true
            )
        }
        statusObservation = item.observe(\.status, options: [.new]) { observedItem, _ in
            if observedItem.status == .readyToPlay {
                Task { @MainActor in
                    await discoverAndConfigureMediaTracks(
                        asset: asset,
                        item: observedItem,
                        avPlayer: avPlayer,
                        stream: stream,
                        forceAutoSelect: true
                    )
                }
            }
        }

        // Auto-load the first external subtitle (prefer English if available)
        if !stream.subtitles.isEmpty {
            let preferredIdx = stream.subtitles.firstIndex(where: { $0.lang.localizedCaseInsensitiveContains("eng") }) ?? 0
            selectExternalSubtitle(index: preferredIdx, sub: stream.subtitles[preferredIdx], headersOverride: mergedHeaders)
        }

        // Periodic progress saver (every 5s)
        let progressInterval = CMTime(seconds: 5, preferredTimescale: 1)
        let currentSource = sourceBox.source
        let currentAnime = anime
        let currentEpisode = episode
        let viewModel = vm
        timeObserver = avPlayer.addPeriodicTimeObserver(forInterval: progressInterval, queue: .main) { [weak avPlayer] _ in
            guard let avPlayer, let currentItem = avPlayer.currentItem else { return }
            let pos = CMTimeGetSeconds(avPlayer.currentTime())
            let dur = CMTimeGetSeconds(currentItem.duration)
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

        // Fast subtitle cue sync observer (every 0.2s)
        let cueInterval = CMTime(seconds: 0.2, preferredTimescale: 600)
        cueObserver = avPlayer.addPeriodicTimeObserver(forInterval: cueInterval, queue: .main) { [weak avPlayer] _ in
            guard let avPlayer else { return }
            let now = CMTimeGetSeconds(avPlayer.currentTime())
            if now.isFinite {
                updateActiveCue(at: now)
                syncExternalAudio(to: now, mainRate: avPlayer.rate)
            }
        }

        self.player = avPlayer
        avPlayer.play()
        avPlayer.rate = speed
    }

    @MainActor
    private func discoverAndConfigureMediaTracks(
        asset: AVURLAsset,
        item: AVPlayerItem,
        avPlayer: AVPlayer,
        stream: VideoStream,
        forceAutoSelect: Bool
    ) async {
        // Discover audible (audio) group
        if let audibleGroup = try? await asset.loadMediaSelectionGroup(for: .audible) {
            let playable = audibleGroup.options.filter { $0.isPlayable }
            let opts = playable.isEmpty ? audibleGroup.options : playable
            self.audioGroup = audibleGroup
            self.audioOptions = opts

            if !opts.isEmpty {
                let currentSelected = item.currentMediaSelection.selectedMediaOption(in: audibleGroup)
                if let currentSelected, let idx = opts.firstIndex(of: currentSelected), currentSelected.isPlayable {
                    self.selectedAudioIndex = idx
                    if selectedExternalAudioIndex == nil {
                        avPlayer.isMuted = false
                        avPlayer.volume = 1.0
                    }
                } else if forceAutoSelect && selectedExternalAudioIndex == nil {
                    // Explicitly select a playable audio track (prefer Japanese/English or default) so AVPlayer never stays silent
                    let preferredIdx = opts.firstIndex(where: {
                        let name = $0.displayName.lowercased()
                        let locale = $0.locale?.identifier.lowercased() ?? ""
                        return name.contains("jap") || locale.hasPrefix("ja")
                    }) ?? opts.firstIndex(where: {
                        let name = $0.displayName.lowercased()
                        let locale = $0.locale?.identifier.lowercased() ?? ""
                        return name.contains("eng") || locale.hasPrefix("en")
                    }) ?? 0
                    item.select(opts[preferredIdx], in: audibleGroup)
                    self.selectedAudioIndex = preferredIdx
                    avPlayer.isMuted = false
                    avPlayer.volume = 1.0
                }
            }
        } else if forceAutoSelect && selectedExternalAudioIndex == nil && !stream.audioTracks.isEmpty {
            // Stream has separate external audio tracks and no embedded audio group
            selectExternalAudio(index: 0, track: stream.audioTracks[0])
        }

        // Discover legible (embedded subtitle) group
        if let legibleGroup = try? await asset.loadMediaSelectionGroup(for: .legible) {
            let opts = legibleGroup.options.filter { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
            self.embeddedSubGroup = legibleGroup
            self.embeddedSubOptions = opts
            // If no external subtitles exist, enable embedded English/first subtitle automatically
            if forceAutoSelect && stream.subtitles.isEmpty && selectedEmbeddedSubIndex == nil && !opts.isEmpty {
                let prefIdx = opts.firstIndex(where: {
                    $0.displayName.localizedCaseInsensitiveContains("eng")
                }) ?? 0
                item.select(opts[prefIdx], in: legibleGroup)
                self.selectedEmbeddedSubIndex = prefIdx
            }
        }
    }

    private func selectEmbeddedAudio(index: Int) {
        externalAudioPlayer?.pause()
        externalAudioPlayer = nil
        selectedExternalAudioIndex = nil
        guard let group = audioGroup, audioOptions.indices.contains(index),
              let item = player?.currentItem else { return }
        item.select(audioOptions[index], in: group)
        selectedAudioIndex = index
        player?.isMuted = false
        player?.volume = 1.0
    }

    private func selectExternalAudio(index: Int, track: AudioTrackItem) {
        guard let url = URL(string: track.url) else { return }
        externalAudioPlayer?.pause()
        var opts: [String: Any] = [:]
        if let headers = activeStream?.headers, !headers.isEmpty {
            opts["AVURLAssetHTTPHeaderFieldsKey"] = headers
        }
        let extAsset = AVURLAsset(url: url, options: opts)
        let extPlayer = AVPlayer(playerItem: AVPlayerItem(asset: extAsset))
        if let mainPlayer = player {
            mainPlayer.isMuted = true
            extPlayer.seek(to: mainPlayer.currentTime())
            if mainPlayer.rate > 0 {
                extPlayer.play()
                extPlayer.rate = mainPlayer.rate
            }
        }
        externalAudioPlayer = extPlayer
        selectedExternalAudioIndex = index
    }

    private func syncExternalAudio(to seconds: Double, mainRate: Float) {
        guard let ext = externalAudioPlayer else { return }
        if mainRate == 0 {
            if ext.rate != 0 { ext.pause() }
            return
        }
        let extNow = CMTimeGetSeconds(ext.currentTime())
        if extNow.isFinite && abs(extNow - seconds) > 0.45 {
            ext.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
        }
        if ext.rate != mainRate {
            ext.play()
            ext.rate = mainRate
        }
    }

    private func disableSubtitles() {
        selectedExternalSubIndex = nil
        selectedEmbeddedSubIndex = nil
        parsedCues = []
        activeCueText = ""
        if let group = embeddedSubGroup, let item = player?.currentItem {
            item.select(nil, in: group)
        }
    }

    private func selectEmbeddedSubtitle(index: Int) {
        selectedExternalSubIndex = nil
        parsedCues = []
        activeCueText = ""
        guard let group = embeddedSubGroup, embeddedSubOptions.indices.contains(index),
              let item = player?.currentItem else { return }
        item.select(embeddedSubOptions[index], in: group)
        selectedEmbeddedSubIndex = index
    }

    private func selectExternalSubtitle(index: Int, sub: SubtitleItem, headersOverride: [String: String]? = nil) {
        if let group = embeddedSubGroup, let item = player?.currentItem {
            item.select(nil, in: group)
        }
        selectedEmbeddedSubIndex = nil
        selectedExternalSubIndex = index
        parsedCues = []
        activeCueText = ""

        var headers = headersOverride ?? activeStream?.headers ?? [:]
        if headers["User-Agent"] == nil {
            headers["User-Agent"] = NetworkClient.shared.defaultUserAgent
        }
        Task {
            if let res = try? await NetworkClient.shared.fetchAsync(url: sub.url, headers: headers),
               (200..<300).contains(res.statusCode) {
                let cues = SubtitleParser.parse(res.body)
                await MainActor.run {
                    if self.selectedExternalSubIndex == index {
                        self.parsedCues = cues
                    }
                }
            }
        }
    }

    private func updateActiveCue(at seconds: Double) {
        guard !parsedCues.isEmpty else {
            if !activeCueText.isEmpty { activeCueText = "" }
            return
        }
        let matching = parsedCues.filter { seconds >= $0.start && seconds <= $0.end }
        let joined = matching.map(\.text).joined(separator: "\n")
        if activeCueText != joined {
            activeCueText = joined
        }
    }

    private func seekBy(_ seconds: Double) {
        guard let avPlayer = player else { return }
        let curr = CMTimeGetSeconds(avPlayer.currentTime())
        let target = max(0, curr + seconds)
        let targetTime = CMTime(seconds: target, preferredTimescale: 600)
        avPlayer.seek(to: targetTime)
        externalAudioPlayer?.seek(to: targetTime)
    }

    private func cycleSpeed() {
        switch speed {
        case 1.0: speed = 1.25
        case 1.25: speed = 1.5
        case 1.5: speed = 2.0
        default: speed = 1.0
        }
        player?.rate = speed
        if externalAudioPlayer?.rate ?? 0 > 0 {
            externalAudioPlayer?.rate = speed
        }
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
        if let obs = cueObserver, let avPlayer = player {
            avPlayer.removeTimeObserver(obs)
        }
        statusObservation?.invalidate()
        statusObservation = nil
        timeObserver = nil
        cueObserver = nil
        player?.pause()
        player = nil
        externalAudioPlayer?.pause()
        externalAudioPlayer = nil
        audioGroup = nil
        audioOptions = []
        embeddedSubGroup = nil
        embeddedSubOptions = []
        selectedExternalSubIndex = nil
        selectedEmbeddedSubIndex = nil
        selectedExternalAudioIndex = nil
        parsedCues = []
        activeCueText = ""
    }
}
