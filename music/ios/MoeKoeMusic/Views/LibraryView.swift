import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var app: AppModel
    @State private var playlists: [PlaylistSummary] = []
    @State private var errorText = ""

    var body: some View {
        NavigationView {
            List {
                if !app.session.isAuthenticated {
                    Section {
                        NavigationLink("登录后查看云端歌单", destination: LoginView())
                    }
                }
                Section("已下载") {
                    NavigationLink(destination: DownloadsView()) {
                        Label("本地文件 \(app.downloads.tracks.count) 首", systemImage: "folder")
                    }
                }
                Section("我的歌单") {
                    if playlists.isEmpty {
                        Text(errorText.isEmpty ? "暂无歌单" : errorText)
                            .foregroundColor(.secondary)
                    }
                    ForEach(playlists) { playlist in
                        NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                            HStack {
                                CoverImage(urlString: playlist.coverURL).frame(width: 44, height: 44)
                                VStack(alignment: .leading) {
                                    Text(playlist.name)
                                    if playlist.songCount > 0 {
                                        Text("\(playlist.songCount) 首").font(.caption).foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("资料库")
            .task { await load() }
            .refreshable { await load() }
            .onChange(of: app.contentReloadID) { _ in
                if playlists.isEmpty || !errorText.isEmpty {
                    Task { await load() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func load() async {
        guard app.session.isAuthenticated else {
            playlists = []
            return
        }
        do {
            let json = try await APIClient.shared.get("/user/playlist", query: ["page": "1", "pagesize": "50"])
            playlists = MusicAPI.playlists(from: json)
            errorText = ""
        } catch {
            errorText = error.localizedDescription
        }
    }
}

struct DownloadsView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        List {
            Section {
                Text("文件保存在“文件 → 我的 iPhone → HM&Music → HM&Music”。")
                    .font(.footnote)
                    .foregroundColor(.secondary)
            }
            ForEach(Array(app.downloads.tracks.enumerated()), id: \.element.id) { index, track in
                Button {
                    app.player.play(songs: app.downloads.tracks.map(\.song), startAt: index)
                } label: {
                    SongRow(song: track.song, downloaded: true)
                }
            }
            .onDelete { offsets in
                offsets.map { app.downloads.tracks[$0].hash }.forEach(app.downloads.delete)
            }
        }
        .navigationTitle("已下载")
        .overlay {
            if app.downloads.tracks.isEmpty {
                EmptyState(title: "还没有下载", subtitle: "在播放页或歌词页可以把歌曲保存成真实音频文件")
            }
        }
    }
}
