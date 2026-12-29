import SwiftUI

struct PlaylistDetailView: View {
    @EnvironmentObject private var app: AppModel
    let playlist: PlaylistSummary
    @State private var songs: [Song] = []
    @State private var errorText = ""
    @State private var loading = true
    @State private var pendingReload = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CoverImage(urlString: playlist.coverURL, cornerRadius: 16)
                        .frame(width: 88, height: 88)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(playlist.name).font(.headline)
                        Text(playlist.intro.isEmpty ? "共 \(songs.count) 首" : playlist.intro)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(3)
                        Button("播放全部") {
                            app.player.play(songs: songs)
                        }
                        .disabled(songs.isEmpty)
                    }
                }
                .padding(.vertical, 6)
            }
            Section {
                ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                    Button {
                        app.player.play(songs: songs, startAt: index)
                    } label: {
                        SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
                    }
                    .swipeActions {
                        Button("下载") {
                            Task { await app.downloadSong(song) }
                        }
                        Button("下一首") {
                            app.player.playNext(song)
                        }
                    }
                }
            }
        }
        .navigationTitle(playlist.name)
        .overlay {
            if loading { ProgressView() }
            else if songs.isEmpty {
                EmptyState(title: "暂无歌曲", subtitle: errorText.isEmpty ? "这个歌单还没有可播放歌曲" : errorText)
            }
        }
        .task { await load() }
        .onChange(of: app.contentReloadID) { _ in
            if loading {
                pendingReload = true
            } else if songs.isEmpty || !errorText.isEmpty {
                Task { await load() }
            }
        }
    }

    private func load() async {
        loading = true
        errorText = ""
        do {
            let json = try await APIClient.shared.get("/playlist/track/all", query: [
                "id": playlist.id,
                "page": "1",
                "pagesize": "100"
            ])
            songs = MusicAPI.songs(from: json)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
        if pendingReload {
            pendingReload = false
            if songs.isEmpty || !errorText.isEmpty {
                await load()
            }
        }
    }
}
