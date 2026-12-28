import SwiftUI

struct DiscoverView: View {
    @EnvironmentObject private var app: AppModel
    @State private var tab = 0
    @State private var playlists: [PlaylistSummary] = []
    @State private var ranks: [(id: String, name: String)] = []
    @State private var newSongs: [Song] = []
    @State private var errorText = ""
    @State private var loading = false
    @State private var pendingReload = false

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                Picker("发现", selection: $tab) {
                    Text("歌单").tag(0)
                    Text("榜单").tag(1)
                    Text("新歌").tag(2)
                }
                .pickerStyle(.segmented)
                .padding()

                if !errorText.isEmpty {
                    Text(errorText).font(.footnote).foregroundColor(.secondary).padding(.horizontal)
                }

                Group {
                    if tab == 0 {
                        List(playlists) { playlist in
                            NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                                HStack {
                                    CoverImage(urlString: playlist.coverURL).frame(width: 52, height: 52)
                                    Text(playlist.name).lineLimit(2)
                                }
                            }
                        }
                        .listStyle(.plain)
                    } else if tab == 1 {
                        List(ranks, id: \.id) { rank in
                            NavigationLink(destination: RankDetailView(rankId: rank.id, title: rank.name)) {
                                Text(rank.name)
                            }
                        }
                        .listStyle(.plain)
                    } else {
                        List(Array(newSongs.enumerated()), id: \.element.id) { index, song in
                            Button {
                                app.player.play(songs: newSongs, startAt: index)
                            } label: {
                                SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .navigationTitle("发现")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: SearchView()) {
                        Image(systemName: "magnifyingglass")
                    }
                }
            }
            .task { await load() }
            .onChange(of: app.contentReloadID) { _ in
                if loading {
                    pendingReload = true
                } else if needsReload {
                    Task { await load() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private var needsReload: Bool {
        !errorText.isEmpty || (playlists.isEmpty && ranks.isEmpty && newSongs.isEmpty)
    }

    private func load() async {
        loading = true
        errorText = ""
        do {
            async let playlistJSON = APIClient.shared.get("/top/playlist", query: ["category_id": "0"])
            async let rankJSON = APIClient.shared.get("/rank/list")
            async let songJSON = APIClient.shared.get("/top/song")
            playlists = MusicAPI.playlists(from: try await playlistJSON)
            let rankData = JSONValue.dictionary((try await rankJSON)["data"])
            let rankList = JSONValue.array(rankData["info"]).isEmpty ? JSONValue.array(rankData["list"]) : JSONValue.array(rankData["info"])
            ranks = rankList.compactMap { item in
                let dict = JSONValue.dictionary(item)
                let id = JSONValue.firstString(dict, keys: ["rankid", "id"])
                let name = JSONValue.firstString(dict, keys: ["rankname", "name"])
                return id.isEmpty ? nil : (id, name.isEmpty ? "榜单" : name)
            }
            newSongs = MusicAPI.songs(from: try await songJSON)
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
        if pendingReload {
            pendingReload = false
            if needsReload {
                await load()
            }
        }
    }
}

struct RankDetailView: View {
    @EnvironmentObject private var app: AppModel
    let rankId: String
    let title: String
    @State private var songs: [Song] = []
    @State private var errorText = ""

    var body: some View {
        List(Array(songs.enumerated()), id: \.element.id) { index, song in
            Button {
                app.player.play(songs: songs, startAt: index)
            } label: {
                SongRow(song: song, trailing: "\(index + 1)")
            }
        }
        .navigationTitle(title)
        .overlay {
            if songs.isEmpty && !errorText.isEmpty {
                EmptyState(title: "加载失败", subtitle: errorText)
            }
        }
        .task { await load() }
        .onChange(of: app.contentReloadID) { _ in
            if songs.isEmpty || !errorText.isEmpty {
                Task { await load() }
            }
        }
    }

    private func load() async {
        do {
            let json = try await APIClient.shared.get("/rank/audio", query: [
                "rankid": rankId,
                "page": "1",
                "pagesize": "50"
            ])
            songs = MusicAPI.songs(from: json)
            errorText = ""
        } catch {
            errorText = error.localizedDescription
        }
    }
}
