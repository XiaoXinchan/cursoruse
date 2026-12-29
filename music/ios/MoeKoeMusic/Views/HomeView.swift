import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var app: AppModel
    @State private var songs: [Song] = []
    @State private var playlists: [PlaylistSummary] = []
    @State private var loading = true
    @State private var errorText = ""
    @State private var pendingReload = false

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if app.settings.greetings {
                        Text(app.settings.greetingText)
                            .font(.title3.weight(.semibold))
                            .padding(.horizontal)
                            .padding(.top, 8)
                    }
                    if !errorText.isEmpty {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundColor(.secondary)
                            .padding(.horizontal)
                    }
                    sectionTitle("每日推荐")
                    if loading {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    } else if songs.isEmpty {
                        Text("暂时没有推荐歌曲").foregroundColor(.secondary).padding(.horizontal)
                    } else {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            Button {
                                app.player.play(songs: songs, startAt: index)
                            } label: {
                                SongRow(song: song, trailing: song.durationText, downloaded: app.downloads.isDownloaded(song.hash))
                                    .padding(.horizontal)
                            }
                        }
                    }

                    sectionTitle("推荐歌单")
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 14) {
                        ForEach(playlists) { playlist in
                            NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                                VStack(alignment: .leading, spacing: 8) {
                                    CoverImage(urlString: playlist.coverURL, cornerRadius: 16)
                                        .aspectRatio(1, contentMode: .fill)
                                    Text(playlist.name)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(2)
                                }
                            }
                        }
                    }
                    .padding(.horizontal)
                }
                .padding(.bottom, app.player.currentSong == nil ? 24 : 88)
            }
            .background(Color(uiColor: .systemBackground).ignoresSafeArea())
            .overlay(alignment: .bottom) {
                MiniPlayerBar()
            }
            .navigationTitle("首页")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: SearchView()) {
                        Image(systemName: "magnifyingglass")
                    }
                }
            }
            .task { await load() }
            .refreshable { await load() }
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

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.title3.bold())
            .padding(.horizontal)
    }

    private var needsReload: Bool {
        !errorText.isEmpty || (songs.isEmpty && playlists.isEmpty)
    }

    private func load() async {
        loading = true
        errorText = ""
        do {
            async let recommend = APIClient.shared.get("/everyday/recommend")
            async let top = APIClient.shared.get("/top/playlist", query: ["category_id": "0"])
            let recommendJSON = try await recommend
            let topJSON = try await top
            songs = MusicAPI.songs(from: recommendJSON)
            playlists = MusicAPI.playlists(from: topJSON)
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
