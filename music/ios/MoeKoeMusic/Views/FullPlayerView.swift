import SwiftUI

struct FullPlayerView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var page = 0
    @State private var showQueue = false

    var body: some View {
        NavigationView {
            ZStack {
                LinearGradient(
                    colors: [app.settings.themeColor.color.opacity(0.28), Color(uiColor: .systemBackground)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .ignoresSafeArea()
                VStack(spacing: 16) {
                    Picker("", selection: $page) {
                        Text("播放").tag(0)
                        Text("歌词").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal)

                    if page == 0 {
                        playerPage
                    } else {
                        LyricsPage()
                    }
                }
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

    private var playerPage: some View {
        VStack(spacing: 18) {
            Spacer()
            CoverImage(urlString: app.player.currentSong?.coverURL ?? "", cornerRadius: 24)
                .frame(width: 260, height: 260)
                .shadow(radius: 16)
            VStack(spacing: 6) {
                Text(app.player.currentSong?.name ?? "未在播放")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                Text(app.player.currentSong?.artist ?? "")
                    .foregroundColor(.secondary)
            }
            .padding(.horizontal)

            actionRow
            ProgressBlock()
            transport
            if app.player.isSwitchingQuality {
                Text("正在切换音质…").font(.footnote).foregroundColor(.secondary)
            }
            if !app.player.errorMessage.isEmpty {
                Text(app.player.errorMessage).font(.footnote).foregroundColor(.red).padding(.horizontal)
            }
            if !app.downloads.lastError.isEmpty {
                Text(app.downloads.lastError).font(.footnote).foregroundColor(.red).padding(.horizontal)
            }
            Spacer()
        }
    }

    private var actionRow: some View {
        HStack(spacing: 12) {
            QualityMenu()
            DownloadSongButton(song: app.player.currentSong)
        }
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
