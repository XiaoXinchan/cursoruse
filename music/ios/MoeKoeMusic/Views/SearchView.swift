import SwiftUI

struct SearchView: View {
    @EnvironmentObject private var app: AppModel
    @State private var keyword = ""
    @State private var songs: [Song] = []
    @State private var hotKeywords: [String] = []
    @State private var loading = false
    @State private var errorText = ""

    var body: some View {
        VStack {
            HStack {
                TextField("搜索歌曲、歌手", text: $keyword, onCommit: { Task { await search() } })
                    .textFieldStyle(.roundedBorder)
                Button("搜索") { Task { await search() } }
            }
            .padding()

            if app.settings.searchRecommend, songs.isEmpty, !hotKeywords.isEmpty, keyword.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(hotKeywords, id: \.self) { item in
                            Button(item) {
                                keyword = item
                                Task { await search() }
                            }
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .moeGlass(in: Capsule())
                        }
                    }
                    .padding(.horizontal)
                }
            }

            if loading {
                ProgressView().padding()
            } else if !errorText.isEmpty {
                EmptyState(title: "搜索失败", subtitle: errorText)
            } else if songs.isEmpty {
                EmptyState(
                    title: app.settings.searchRecommend ? "推荐搜索" : "搜索音乐",
                    subtitle: app.session.isAuthenticated
                        ? (app.settings.searchRecommend ? "输入关键词，或点选热门搜索" : "输入关键词开始搜索")
                        : "搜索通常需要先登录酷狗账号"
                )
            } else {
                List(Array(songs.enumerated()), id: \.element.id) { index, song in
                    Button {
                        app.player.play(songs: songs, startAt: index)
                    } label: {
                        SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
                    }
                }
                .listStyle(.plain)
            }
        }
        .navigationTitle("搜索")
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        .task {
            if app.settings.searchRecommend {
                hotKeywords = await MusicAPI.hotKeywords()
            }
        }
        .onChange(of: app.contentReloadID) { _ in
            if app.settings.searchRecommend, hotKeywords.isEmpty {
                Task { hotKeywords = await MusicAPI.hotKeywords() }
            }
            if !keyword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, songs.isEmpty || !errorText.isEmpty {
                Task { await search() }
            }
        }
        .onChange(of: app.settings.searchRecommend) { enabled in
            if enabled {
                Task { hotKeywords = await MusicAPI.hotKeywords() }
            } else {
                hotKeywords = []
            }
        }
    }

    private func search() async {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        loading = true
        errorText = ""
        do {
            let json = try await APIClient.shared.get("/search", query: [
                "keywords": text,
                "page": "1",
                "pagesize": "30",
                "type": "song"
            ])
            songs = MusicAPI.songs(from: json, keys: ["lists", "info", "songs"])
            if songs.isEmpty {
                errorText = app.session.isAuthenticated ? "没有找到相关歌曲" : "没有结果，可先登录后再试"
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
