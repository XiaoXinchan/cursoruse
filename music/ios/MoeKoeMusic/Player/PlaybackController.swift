import AVFoundation
import Combine
import MediaPlayer
import SwiftUI
import UIKit

@MainActor
final class PlaybackController: ObservableObject {
    @Published var queue: [Song] = []
    @Published var currentIndex: Int = 0
    @Published var isPlaying = false
    @Published var currentTime: Double = 0
    @Published var duration: Double = 0
    @Published var mode: PlaybackMode = .listLoop
    @Published var errorMessage: String = ""
    @Published var lyrics: [LyricLine] = []
    @Published var lyricsMessage: String = "暂无歌词"
    @Published var showFullPlayer = false
    @Published var isSeeking = false
    @Published var qualityOptions: [QualityOption] = []
    @Published var resolvedQuality = ""
    @Published var isSwitchingQuality = false
    @Published var playingLocalFile = false
    @Published var coverCarouselImages: [String] = []

    private let player = AVPlayer()
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var artworkTask: URLSessionDataTask?
    private weak var session: SessionStore?
    private weak var downloads: DownloadLibrary?
    private weak var settings: SettingsStore?
    private weak var history: PlayHistoryStore?
    var onAuthRequired: (() -> Void)?
    private var seekBeforeScrub: Float = 1
    private var loadGeneration = 0
    private var lastSavedProgress: Double = -1
    private var didRestoreSession = false

    private var sessionURL: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent("HM&Music", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("PlaybackSession.json")
    }

    var currentSong: Song? {
        guard queue.indices.contains(currentIndex) else { return nil }
        return queue[currentIndex]
    }

    init() {
        configureAudioSession()
        configureRemoteCommands()
        observePlayer()
        observeRouteChanges()
        if let saved = UserDefaults.standard.string(forKey: "moe.native.mode"),
           let mode = PlaybackMode(rawValue: saved) {
            self.mode = mode
        }
    }

    func attach(session: SessionStore, downloads: DownloadLibrary, settings: SettingsStore, history: PlayHistoryStore) {
        self.session = session
        self.downloads = downloads
        self.settings = settings
        self.history = history
        restoreLastSession()
    }

    func restoreLastSession() {
        guard !didRestoreSession, queue.isEmpty else { return }
        didRestoreSession = true
        guard let data = try? Data(contentsOf: sessionURL),
              let snapshot = try? JSONDecoder().decode(PlaybackSnapshot.self, from: data),
              snapshot.songs.indices.contains(snapshot.currentIndex) else { return }
        queue = snapshot.songs
        currentIndex = snapshot.currentIndex
        currentTime = max(snapshot.currentTime, 0)
        duration = max(snapshot.duration, Double(snapshot.songs[snapshot.currentIndex].durationMs) / 1000)
        coverCarouselImages = snapshot.songs[snapshot.currentIndex].coverURL.isEmpty ? [] : [snapshot.songs[snapshot.currentIndex].coverURL]
        lyricsMessage = "正在获取歌词…"
        publishNowPlaying()
        Task { await loadCurrent(autoplay: false, preserveTime: currentTime, keepLyrics: false, recordHistory: false) }
    }

    func reloadRestoredSongIfNeeded() {
        guard currentSong != nil, player.currentItem == nil else { return }
        Task { await loadCurrent(autoplay: false, preserveTime: currentTime, keepLyrics: lyrics.isEmpty ? false : true, recordHistory: false) }
    }

    func saveSession() {
        guard let song = currentSong else {
            try? FileManager.default.removeItem(at: sessionURL)
            return
        }
        let snapshot = PlaybackSnapshot(
            songs: queue,
            currentIndex: currentIndex,
            currentTime: currentTime,
            duration: duration > 0 ? duration : Double(song.durationMs) / 1000
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: sessionURL, options: .atomic)
        }
        lastSavedProgress = currentTime
    }

    func retryCurrent() {
        guard currentSong != nil else { return }
        Task { await loadCurrent(autoplay: true, keepLyrics: true, recordHistory: true) }
    }

    func play(songs: [Song], startAt index: Int = 0) {
        guard !songs.isEmpty else { return }
        queue = songs
        currentIndex = min(max(index, 0), songs.count - 1)
        currentTime = 0
        duration = Double(songs[currentIndex].durationMs) / 1000
        saveSession()
        Task { await loadCurrent(autoplay: true) }
    }

    func playNext(_ song: Song) {
        if queue.isEmpty {
            play(songs: [song])
            return
        }
        queue.insert(song, at: min(currentIndex + 1, queue.count))
    }

    func append(_ songs: [Song]) {
        queue.append(contentsOf: songs)
        if currentSong == nil, !queue.isEmpty {
            currentIndex = 0
            Task { await loadCurrent(autoplay: true) }
        }
    }

    func togglePlayPause() {
        if isPlaying {
            player.pause()
            isPlaying = false
            saveSession()
        } else {
            if player.currentItem == nil {
                Task { await loadCurrent(autoplay: true) }
            } else {
                player.play()
                isPlaying = true
            }
        }
        publishNowPlaying()
    }

    func playPrevious() {
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        switch mode {
        case .shuffle:
            currentIndex = Int.random(in: 0..<queue.count)
        default:
            currentIndex = currentIndex == 0 ? queue.count - 1 : currentIndex - 1
        }
        currentTime = 0
        saveSession()
        Task { await loadCurrent(autoplay: true) }
    }

    private func handlePlaybackEnded() {
        let endedAt = currentTime
        let expected = max(duration, Double(currentSong?.durationMs ?? 0) / 1000)
        if !playingLocalFile, expected > 90, endedAt > 8, endedAt + 15 < expected {
            Task { await recoverEarlyEnding(resumeAt: endedAt) }
            return
        }
        playNextTrack()
    }

    private func recoverEarlyEnding(resumeAt: Double) async {
        guard let song = currentSong else {
            playNextTrack()
            return
        }
        do {
            let resolved = try await MusicAPI.resolvePlayback(
                hash: song.hash,
                preferredQuality: settings?.quality.rawValue ?? AudioQuality.standard.rawValue,
                authenticated: session?.isAuthenticated ?? false,
                cachedOptions: qualityOptions,
                albumId: song.albumId,
                albumAudioId: song.albumAudioId
            )
            let item = AVPlayerItem(url: resolved.url)
            player.replaceCurrentItem(with: item)
            qualityOptions = resolved.options
            resolvedQuality = resolved.quality
            isSeeking = true
            await seekWhenReady(resumeAt, generation: loadGeneration)
            isSeeking = false
            player.play()
            isPlaying = true
            publishNowPlaying()
        } catch {
            errorMessage = error.localizedDescription
            isPlaying = false
            if shouldRequestLogin(for: error) {
                if session?.isAuthenticated == true, case APIError.authRequired = error {
                    session?.logout()
                }
                onAuthRequired?()
                return
            }
            playNextTrack()
        }
    }

    func playNextTrack() {
        guard !queue.isEmpty else { return }
        if mode == .singleLoop {
            seek(to: 0)
            player.play()
            isPlaying = true
            return
        }
        if mode == .shuffle {
            currentIndex = Int.random(in: 0..<queue.count)
        } else if currentIndex + 1 < queue.count {
            currentIndex += 1
        } else if mode == .listLoop {
            currentIndex = 0
        } else {
            player.pause()
            isPlaying = false
            saveSession()
            publishNowPlaying()
            return
        }
        currentTime = 0
        saveSession()
        Task { await loadCurrent(autoplay: true) }
    }

    func playSong(at index: Int) {
        guard queue.indices.contains(index) else { return }
        currentIndex = index
        currentTime = 0
        duration = Double(queue[index].durationMs) / 1000
        saveSession()
        Task { await loadCurrent(autoplay: true) }
    }

    func remove(at index: Int) {
        guard queue.indices.contains(index) else { return }
        let removingCurrent = index == currentIndex
        queue.remove(at: index)
        if queue.isEmpty {
            player.replaceCurrentItem(with: nil)
            isPlaying = false
            currentIndex = 0
            lyrics = []
            resetQualityState()
            coverCarouselImages = []
            saveSession()
            publishNowPlaying()
            return
        }
        if index < currentIndex {
            currentIndex -= 1
        } else if removingCurrent {
            currentIndex = min(currentIndex, queue.count - 1)
            Task { await loadCurrent(autoplay: isPlaying) }
        }
    }

    func move(from source: IndexSet, to destination: Int) {
        let currentHash = currentSong?.hash
        queue.move(fromOffsets: source, toOffset: destination)
        if let currentHash, let index = queue.firstIndex(where: { $0.hash == currentHash }) {
            currentIndex = index
        }
    }

    func clearQueue() {
        queue = []
        currentIndex = 0
        player.replaceCurrentItem(with: nil)
        isPlaying = false
        lyrics = []
        currentTime = 0
        duration = 0
        resetQualityState()
        coverCarouselImages = []
        saveSession()
        publishNowPlaying()
    }

    func cycleMode() {
        mode = mode.next
        UserDefaults.standard.set(mode.rawValue, forKey: "moe.native.mode")
    }

    func switchQuality(_ option: QualityOption) {
        guard !playingLocalFile, session?.isAuthenticated == true else { return }
        if resolvedQuality == option.value { return }
        if let quality = AudioQuality(rawValue: option.value), settings?.quality != quality {
            settings?.quality = quality
            return
        }
        Task { await loadCurrent(autoplay: isPlaying, preserveTime: currentTime, qualityOverride: option.value, keepLyrics: true) }
    }

    func applyPreferredQuality(_ quality: String) {
        guard currentSong != nil, !playingLocalFile else { return }
        guard resolvedQuality != quality else { return }
        Task { await loadCurrent(autoplay: isPlaying, preserveTime: currentTime, qualityOverride: quality, keepLyrics: true) }
    }

    func seek(to time: Double) {
        let clamped = min(max(time, 0), max(duration, 0))
        player.seek(to: CMTime(seconds: clamped, preferredTimescale: 600))
        currentTime = clamped
        publishNowPlaying()
    }

    func beginScrub() {
        isSeeking = true
    }

    func endScrub() {
        isSeeking = false
        seek(to: currentTime)
        saveSession()
    }

    private func loadCurrent(
        autoplay: Bool,
        preserveTime: Double? = nil,
        qualityOverride: String? = nil,
        keepLyrics: Bool = false,
        recordHistory: Bool = true
    ) async {
        guard let song = currentSong else { return }
        loadGeneration += 1
        let generation = loadGeneration
        errorMessage = ""
        if !keepLyrics {
            lyrics = []
            lyricsMessage = "正在获取歌词…"
        }
        if preserveTime == nil {
            currentTime = 0
            duration = Double(song.durationMs) / 1000
            qualityOptions = []
            resolvedQuality = ""
            playingLocalFile = false
            coverCarouselImages = song.coverURL.isEmpty ? [] : [song.coverURL]
            Task { await loadCoverCarousel(for: song, generation: generation) }
        } else if qualityOverride != nil {
            isSwitchingQuality = true
        }

        do {
            let item: AVPlayerItem
            if qualityOverride == nil, let local = downloads?.localAudioURL(for: song.hash) {
                item = AVPlayerItem(url: local)
                playingLocalFile = true
                qualityOptions = []
                resolvedQuality = ""
            } else {
                let preferred = qualityOverride ?? settings?.quality.rawValue ?? AudioQuality.standard.rawValue
                let resolved = try await MusicAPI.resolvePlayback(
                    hash: song.hash,
                    preferredQuality: preferred,
                    authenticated: session?.isAuthenticated ?? false,
                    cachedOptions: qualityOptions,
                    albumId: song.albumId,
                    albumAudioId: song.albumAudioId
                )
                guard generation == loadGeneration else { return }
                item = AVPlayerItem(url: resolved.url)
                playingLocalFile = false
                qualityOptions = resolved.options
                resolvedQuality = resolved.quality
            }
            guard generation == loadGeneration else { return }
            player.replaceCurrentItem(with: item)
            if let preserveTime {
                isSeeking = true
                await seekWhenReady(preserveTime, generation: generation)
                isSeeking = false
            }
            guard generation == loadGeneration else { return }
            if autoplay {
                player.play()
                isPlaying = true
            } else {
                player.pause()
                isPlaying = false
            }
            publishNowPlaying()
            saveSession()
            if recordHistory {
                history?.record(song)
            }
            if !keepLyrics {
                await loadLyrics(for: song)
                loadArtwork(for: song)
            }
        } catch {
            guard generation == loadGeneration else { return }
            errorMessage = error.localizedDescription
            isPlaying = false
            saveSession()
            if !keepLyrics {
                lyricsMessage = "暂无歌词"
            }
            if shouldRequestLogin(for: error) {
                if session?.isAuthenticated == true, case APIError.authRequired = error {
                    session?.logout()
                }
                onAuthRequired?()
            }
        }
        if generation == loadGeneration {
            isSwitchingQuality = false
        }
    }

    private func seekWhenReady(_ time: Double, generation: Int) async {
        for _ in 0..<40 {
            guard generation == loadGeneration else { return }
            if player.currentItem?.status == .readyToPlay {
                seek(to: time)
                return
            }
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard generation == loadGeneration else { return }
        seek(to: time)
    }

    private func resetQualityState() {
        qualityOptions = []
        resolvedQuality = ""
        playingLocalFile = false
        isSwitchingQuality = false
    }

    func refreshCoverCarousel() {
        guard let song = currentSong else { return }
        Task { await loadCoverCarousel(for: song, generation: loadGeneration) }
    }

    private func loadCoverCarousel(for song: Song, generation: Int) async {
        let images = await MusicAPI.coverImages(hash: song.hash, albumId: song.albumId, albumAudioId: song.albumAudioId)
        guard generation == loadGeneration, currentSong?.hash == song.hash else { return }
        if images.isEmpty {
            if coverCarouselImages.isEmpty {
                coverCarouselImages = song.coverURL.isEmpty ? [] : [song.coverURL]
            }
        } else {
            coverCarouselImages = images
        }
    }

    private func loadLyrics(for song: Song) async {
        if let local = downloads?.localLyrics(for: song.hash) {
            let parsed = LyricsParser.parse(local)
            lyrics = parsed.isEmpty ? fallbackLRC(local) : parsed
            lyricsMessage = lyrics.isEmpty ? "暂无歌词" : ""
            return
        }
        do {
            let text = try await MusicAPI.lyrics(hash: song.hash)
            let parsed = LyricsParser.parse(text)
            lyrics = parsed.isEmpty ? fallbackLRC(text) : parsed
            lyricsMessage = lyrics.isEmpty ? "暂无歌词" : ""
        } catch {
            lyrics = []
            lyricsMessage = "暂无歌词"
        }
    }

    private func fallbackLRC(_ text: String) -> [LyricLine] {
        let regex = try? NSRegularExpression(pattern: #"\[(\d{1,2}):(\d{1,2})(?:\.(\d{1,3}))?\](.*)"#)
        var lines: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let range = NSRange(raw.startIndex..<raw.endIndex, in: raw)
            guard let match = regex?.firstMatch(in: raw, range: range),
                  let mRange = Range(match.range(at: 1), in: raw),
                  let sRange = Range(match.range(at: 2), in: raw),
                  let tRange = Range(match.range(at: 4), in: raw) else { continue }
            let minutes = Int(raw[mRange]) ?? 0
            let seconds = Int(raw[sRange]) ?? 0
            var fraction = 0
            if match.range(at: 3).location != NSNotFound, let fRange = Range(match.range(at: 3), in: raw) {
                fraction = Int(raw[fRange]) ?? 0
                if raw[fRange].count == 2 { fraction *= 10 }
            }
            let text = String(raw[tRange]).trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            lines.append(LyricLine(id: lines.count, startMs: (minutes * 60 + seconds) * 1000 + fraction, durationMs: 0, text: text, translated: "", romanized: ""))
        }
        return lines
    }

    private func observePlayer() {
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self, !self.isSeeking else { return }
                self.currentTime = time.seconds.isFinite ? time.seconds : 0
                if let itemDuration = self.player.currentItem?.duration.seconds, itemDuration.isFinite, itemDuration > 0 {
                    self.duration = itemDuration
                }
                self.publishNowPlaying()
                if abs(self.currentTime - self.lastSavedProgress) >= 2 {
                    self.saveSession()
                }
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.handlePlaybackEnded()
            }
        }
    }

    private func configureAudioSession() {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    private func configureRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            self?.player.pause()
            self?.isPlaying = false
            self?.publishNowPlaying()
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.togglePlayPause()
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            self?.playNextTrack()
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            self?.playPrevious()
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            self?.seek(to: event.positionTime)
            return .success
        }
        center.seekForwardCommand.addTarget { [weak self] event in
            guard let self, let event = event as? MPSeekCommandEvent else { return .commandFailed }
            if event.type == .beginSeeking {
                self.seekBeforeScrub = self.player.rate == 0 ? 1 : self.player.rate
                self.player.rate = 4
            } else {
                self.player.rate = self.isPlaying ? self.seekBeforeScrub : 0
            }
            return .success
        }
        center.seekBackwardCommand.addTarget { [weak self] event in
            guard let self, let event = event as? MPSeekCommandEvent else { return .commandFailed }
            if event.type == .beginSeeking {
                self.seekBeforeScrub = self.player.rate == 0 ? 1 : self.player.rate
                self.player.rate = -4
            } else {
                self.player.rate = self.isPlaying ? self.seekBeforeScrub : 0
                if self.player.currentTime().seconds < 0 { self.seek(to: 0) }
            }
            return .success
        }
        center.nextTrackCommand.isEnabled = true
        center.previousTrackCommand.isEnabled = true
        center.changePlaybackPositionCommand.isEnabled = true
        // iOS 锁屏同时打开 skip 时，上一首/下一首会被换成 ±15 秒。
        center.skipForwardCommand.isEnabled = false
        center.skipBackwardCommand.isEnabled = false
        center.seekForwardCommand.isEnabled = true
        center.seekBackwardCommand.isEnabled = true
    }

    private func publishNowPlaying() {
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: currentSong?.name ?? "HM&Music",
            MPMediaItemPropertyArtist: currentSong?.artist ?? "",
            MPMediaItemPropertyAlbumTitle: currentSong?.album ?? "",
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0
        ]
        if let image = nowPlayingArtwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private var nowPlayingArtwork: UIImage?

    private func loadArtwork(for song: Song) {
        nowPlayingArtwork = nil
        guard let url = URL(string: song.coverURL), !song.coverURL.isEmpty else { return }
        artworkTask?.cancel()
        artworkTask = URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            guard let data, let image = UIImage(data: data) else { return }
            DispatchQueue.main.async {
                self?.nowPlayingArtwork = image
                self?.publishNowPlaying()
            }
        }
        artworkTask?.resume()
    }

    private func observeRouteChanges() {
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            Task { @MainActor in
                self?.handleRouteChange(notification)
            }
        }
    }

    private func handleRouteChange(_ notification: Notification) {
        guard settings?.pauseOnRouteChange == true, isPlaying else { return }
        guard let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
              let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue) else { return }
        switch reason {
        case .oldDeviceUnavailable, .newDeviceAvailable, .routeConfigurationChange:
            player.pause()
            isPlaying = false
            publishNowPlaying()
        default:
            break
        }
    }

    private func shouldRequestLogin(for error: Error) -> Bool {
        if case APIError.authRequired = error { return true }
        guard session?.isAuthenticated != true else { return false }
        let message = error.localizedDescription
        return message.contains("登录")
            || message.contains("登陆")
            || message.contains("鉴权")
            || message.contains("会员")
            || message.contains("VIP")
            || message.contains("付费")
            || message.contains("权限")
    }
}
