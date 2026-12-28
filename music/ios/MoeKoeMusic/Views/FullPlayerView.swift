import SwiftUI

struct FullPlayerView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var showQueue = false
    @State private var lyricMessage = ""

    var body: some View {
        NavigationView {
            ZStack {
                CoverCarouselBackground(images: carouselImages)
                LinearGradient(
                    colors: [
                        Color.black.opacity(0.18),
                        Color(uiColor: .systemBackground).opacity(0.72),
                        Color(uiColor: .systemBackground).opacity(0.92)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()

                VStack(spacing: 12) {
                    HStack(spacing: 12) {
                        CoverImage(urlString: app.player.currentSong?.coverURL ?? "", cornerRadius: 16)
                            .frame(width: 72, height: 72)
                            .shadow(radius: 8)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(app.player.currentSong?.name ?? "未在播放")
                                .font(.headline)
                                .lineLimit(2)
                            Text(app.player.currentSong?.artist ?? "")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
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
                        Text("正在切换音质…").font(.footnote).foregroundColor(.secondary)
                    }
                    if !app.player.errorMessage.isEmpty {
                        Text(app.player.errorMessage).font(.footnote).foregroundColor(.red).padding(.horizontal)
                    }
                    if !lyricMessage.isEmpty {
                        Text(lyricMessage).font(.caption).foregroundColor(.secondary)
                    }
                    if !app.downloads.lastError.isEmpty {
                        Text(app.downloads.lastError).font(.footnote).foregroundColor(.red).padding(.horizontal)
                    }
                }
                .padding(.bottom, 12)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showQueue = true
                    } label: {
                        Image(systemName: "list.bullet")
                    }
                }
            }
            .sheet(isPresented: $showQueue) {
                QueueView()
                    .environmentObject(app)
            }
        }
        .navigationViewStyle(.stack)
        .preferredColorScheme(app.settings.appearance.colorScheme)
        .tint(app.settings.themeColor.color)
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
                app.settings.lyricsTranslation.toggle()
            } label: {
                Image(systemName: app.settings.lyricsTranslation ? "captions.bubble.fill" : "captions.bubble")
                    .font(.title3)
            }
            .accessibilityLabel(app.settings.lyricsTranslation ? "隐藏翻译" : "显示翻译")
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
        .foregroundColor(.primary)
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
            Button { showQueue = true } label: {
                Image(systemName: "list.bullet")
            }
        }
        .foregroundColor(.primary)
    }
}

struct CoverCarouselBackground: View {
    let images: [String]
    @State private var index = 0
    private let timer = Timer.publish(every: 4, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color(uiColor: .systemBackground)
                if images.isEmpty {
                    Color.accentColor.opacity(0.18)
                } else {
                    ForEach(Array(images.enumerated()), id: \.offset) { offset, url in
                        CoverImage(urlString: url, cornerRadius: 0)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .clipped()
                            .opacity(offset == index ? 1 : 0)
                    }
                }
            }
        }
        .ignoresSafeArea()
        .onReceive(timer) { _ in
            guard images.count > 1 else { return }
            withAnimation(.easeInOut(duration: 0.6)) {
                index = (index + 1) % images.count
            }
        }
        .onChange(of: images) { _ in
            index = 0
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
            .foregroundColor(.secondary)
        }
        .padding(.horizontal, 24)
    }

    private func format(_ time: Double) -> String {
        let total = max(Int(time), 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
