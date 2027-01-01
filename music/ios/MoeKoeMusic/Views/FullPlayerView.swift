import SwiftUI

struct FullPlayerView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showQueue = false
    @State private var lyricMessage = ""
    @State private var detailMessage = ""
    @State private var resolvingDetail = false
    @State private var artistChoices: [SearchArtist] = []
    @State private var showArtistChoices = false
    @State private var openedArtist: SearchArtist?
    @State private var openedAlbum: SearchAlbum?
    @State private var showArtistDetail = false
    @State private var showAlbumDetail = false

    var body: some View {
        NavigationView {
            playerBody
                .navigationBarHidden(true)
                .background(detailLinks)
        }
        .navigationViewStyle(.stack)
        .confirmationDialog("选择歌手", isPresented: $showArtistChoices, titleVisibility: .visible) {
            ForEach(artistChoices) { artist in
                Button(artist.name) { openArtist(artist) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var playerBody: some View {
        ZStack {
            CoverCarouselBackground(images: carouselImages)
            LinearGradient(
                colors: [
                    Color.black.opacity(0.08),
                    Color.black.opacity(0.28),
                    Color.black.opacity(0.55),
                    Color.black.opacity(0.78)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 12) {
                HStack {
                    Button("关闭") { dismiss() }
                        .foregroundColor(.white)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)

                HStack(spacing: 12) {
                    CoverImage(urlString: app.player.currentSong?.coverURL ?? "", cornerRadius: 16)
                        .frame(width: 72, height: 72)
                        .shadow(radius: 8)
                    VStack(alignment: .leading, spacing: 4) {
                        Button {
                            Task { await openAlbumDetail() }
                        } label: {
                            Text(app.player.currentSong?.name ?? "未在播放")
                                .font(.headline)
                                .foregroundColor(.white)
                                .lineLimit(2)
                                .multilineTextAlignment(.leading)
                        }
                        .buttonStyle(.plain)
                        .disabled(app.player.currentSong == nil || resolvingDetail)
                        .accessibilityHint("打开专辑详情")

                        Button {
                            Task { await openArtistDetail() }
                        } label: {
                            Text(app.player.currentSong?.artist ?? "")
                                .font(.subheadline)
                                .foregroundColor(.white.opacity(0.72))
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .disabled((app.player.currentSong?.artist ?? "").isEmpty || resolvingDetail)
                        .accessibilityHint("打开歌手详情")
                    }
                    Spacer()
                }
                .padding(.horizontal, 20)

                LyricsScrollView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                actionRow
                ProgressBlock()
                transport

                if app.player.isSwitchingQuality {
                    Text("正在切换音质…").font(.footnote).foregroundColor(.white.opacity(0.72))
                }
                if !app.player.errorMessage.isEmpty {
                    Text(app.player.errorMessage).font(.footnote).foregroundColor(.red).padding(.horizontal)
                }
                if !lyricMessage.isEmpty {
                    Text(lyricMessage).font(.caption).foregroundColor(.white.opacity(0.72))
                }
                if resolvingDetail {
                    Text("正在打开详情…").font(.caption).foregroundColor(.white.opacity(0.72))
                }
                if !detailMessage.isEmpty {
                    Text(detailMessage).font(.caption).foregroundColor(.white.opacity(0.72))
                }
                if !app.downloads.lastError.isEmpty {
                    Text(app.downloads.lastError).font(.footnote).foregroundColor(.red).padding(.horizontal)
                }
            }
            .padding(.bottom, 12)

            if showQueue {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { showQueue = false }
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showQueue {
                QueuePopupView {
                    showQueue = false
                }
                .padding(.trailing, 48)
                .padding(.bottom, 86)
            }
        }
        .preferredColorScheme(.dark)
        .tint(app.settings.themeColor.color)
        .fullScreenCover(isPresented: $app.showLogin) {
            NavigationView {
                LoginView(isModal: true)
            }
            .environmentObject(app)
        }
        .onAppear {
            app.player.refreshCoverCarousel()
        }
        .onChange(of: app.player.currentSong?.hash) { _ in
            app.player.refreshCoverCarousel()
            detailMessage = ""
        }
    }

    private var detailLinks: some View {
        Group {
            NavigationLink(isActive: $showArtistDetail) {
                if let openedArtist {
                    ArtistDetailView(artist: openedArtist)
                }
            } label: {
                EmptyView()
            }
            NavigationLink(isActive: $showAlbumDetail) {
                if let openedAlbum {
                    AlbumDetailView(album: openedAlbum)
                }
            } label: {
                EmptyView()
            }
        }
    }

    private func openArtist(_ artist: SearchArtist) {
        showQueue = false
        openedArtist = artist
        showArtistDetail = true
    }

    private func openAlbumDetail() async {
        guard let song = app.player.currentSong else { return }
        resolvingDetail = true
        detailMessage = ""
        defer { resolvingDetail = false }
        do {
            let links = try await MusicAPI.detailLinks(for: song)
            guard let album = links.album else {
                detailMessage = "这首歌暂时没有可打开的详情"
                return
            }
            showQueue = false
            openedAlbum = album
            showAlbumDetail = true
        } catch {
            detailMessage = error.localizedDescription
        }
    }

    private func openArtistDetail() async {
        guard let song = app.player.currentSong else { return }
        resolvingDetail = true
        detailMessage = ""
        defer { resolvingDetail = false }
        do {
            let links = try await MusicAPI.detailLinks(for: song)
            if links.artists.count == 1, let artist = links.artists.first {
                openArtist(artist)
            } else if links.artists.count > 1 {
                artistChoices = links.artists
                showArtistChoices = true
            } else {
                detailMessage = "暂时找不到这位歌手的详情"
            }
        } catch {
            detailMessage = error.localizedDescription
        }
    }

    private var carouselImages: [String] {
        if !app.player.coverCarouselImages.isEmpty {
            return app.player.coverCarouselImages
        }
        let cover = app.player.currentSong?.coverURL ?? ""
        return cover.isEmpty ? [] : [cover]
    }

    private var actionRow: some View {
        HStack(spacing: 18) {
            QualityMenu()
            DownloadSongButton(song: app.player.currentSong)
            Button {
                guard let song = app.player.currentSong else { return }
                Task {
                    do {
                        _ = try await app.downloads.downloadLyrics(for: song)
                        lyricMessage = "歌词已保存到文件"
                    } catch {
                        lyricMessage = error.localizedDescription
                    }
                }
            } label: {
                Image(systemName: "text.badge.arrow.down")
                    .font(.title3)
            }
            .accessibilityLabel("下载歌词")
        }
        .foregroundColor(.white)
    }

    private var transport: some View {
        HStack(spacing: 28) {
            Button { app.player.cycleMode() } label: {
                Image(systemName: app.player.mode.systemImage)
            }
            Button { app.player.playPrevious() } label: {
                Image(systemName: "backward.fill").font(.title)
            }
            Button { app.player.togglePlayPause() } label: {
                Image(systemName: app.player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 64))
            }
            Button { app.player.playNextTrack() } label: {
                Image(systemName: "forward.fill").font(.title)
            }
            Button { showQueue.toggle() } label: {
                Image(systemName: "list.bullet")
            }
            .accessibilityLabel("播放列表")
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
    }
}

struct CoverCarouselBackground: View {
    let images: [String]
    @State private var index = 0
    private let timer = Timer.publish(every: 4, on: .main, in: .common).autoconnect()

    var body: some View {
        ZStack {
            Color(red: 22 / 255, green: 22 / 255, blue: 22 / 255)
            if images.isEmpty {
                Color.accentColor.opacity(0.18)
            } else {
                ForEach(Array(images.enumerated()), id: \.offset) { offset, url in
                    PosterBackgroundImage(urlString: url)
                        .opacity(offset == index ? 1 : 0)
                }
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 1.2), value: index)
        .onReceive(timer) { _ in
            guard images.count > 1 else { return }
            index = (index + 1) % images.count
        }
        .onChange(of: images) { _ in
            index = 0
        }
        .task(id: images.joined(separator: "|")) {
            for url in images.prefix(3) {
                _ = await PosterImageCache.shared.image(for: url)
            }
        }
    }
}

struct ProgressBlock: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { app.player.currentTime },
                    set: { app.player.currentTime = $0 }
                ),
                in: 0...max(app.player.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        app.player.beginScrub()
                    } else {
                        app.player.endScrub()
                    }
                }
            )
            HStack {
                Text(format(app.player.currentTime))
                Spacer()
                Text(format(app.player.duration))
            }
            .font(.caption)
            .foregroundColor(.white.opacity(0.72))
        }
        .padding(.horizontal, 24)
    }

    private func format(_ time: Double) -> String {
        let total = max(Int(time), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
