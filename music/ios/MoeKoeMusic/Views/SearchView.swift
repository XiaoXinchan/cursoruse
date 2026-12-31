import SwiftUI

enum SearchCategory: String, CaseIterable, Identifiable {
    case complex, song, special, album, mv, author

    var id: String { rawValue }

    var title: String {
        switch self {
        case .complex: return "综合"
        case .song: return "单曲"
        case .special: return "歌单"
        case .album: return "专辑"
        case .mv: return "MV"
        case .author: return "歌手"
        }
    }
}

struct SearchArtist: Identifiable, Hashable {
    var id: String
    var name: String
    var avatar: String
    var albumCount: Int
    var songCount: Int

    static func parse(_ raw: Any) -> SearchArtist? {
        let dict = JSONValue.dictionary(raw)
        let id = JSONValue.firstString(dict, keys: ["AuthorId", "author_id", "id"])
        let name = JSONValue.firstString(dict, keys: ["AuthorName", "author_name", "name"])
        guard !id.isEmpty, !name.isEmpty else { return nil }
        return SearchArtist(
            id: id,
            name: name,
            avatar: CoverURL.make(JSONValue.firstString(dict, keys: ["Avatar", "avatar", "img"]), size: 240),
            albumCount: JSONValue.int(dict["AlbumCount"] ?? dict["albumcount"]),
            songCount: JSONValue.int(dict["AudioCount"] ?? dict["songcount"])
        )
    }
}

struct SearchAlbum: Identifiable, Hashable {
    var id: String
    var name: String
    var artist: String
    var coverURL: String
    var songCount: Int

    static func parse(_ raw: Any) -> SearchAlbum? {
        let dict = JSONValue.dictionary(raw)
        let id = JSONValue.firstString(dict, keys: ["albumid", "album_id", "id"])
        let name = JSONValue.firstString(dict, keys: ["albumname", "album_name", "name"])
        guard !id.isEmpty, !name.isEmpty else { return nil }
        let singers = JSONValue.array(dict["singers"]).compactMap { item -> String? in
            let name = JSONValue.firstString(JSONValue.dictionary(item), keys: ["name", "author_name"])
            return name.isEmpty ? nil : name
        }
        let artist = singers.isEmpty ? JSONValue.firstString(dict, keys: ["singername", "singer", "author_name"]) : singers.joined(separator: "、")
        return SearchAlbum(
            id: id,
            name: name,
            artist: artist,
            coverURL: CoverURL.make(JSONValue.firstString(dict, keys: ["img", "sizable_cover", "cover"]), size: 240),
            songCount: JSONValue.int(dict["songcount"] ?? dict["song_count"])
        )
    }
}

struct SearchMV: Identifiable, Hashable {
    var id: String
    var name: String
    var artist: String
    var coverURL: String

    static func parse(_ raw: Any) -> SearchMV? {
        let dict = JSONValue.dictionary(raw)
        let id = JSONValue.firstString(dict, keys: ["MvHash", "mvhash", "hash", "id"])
        let name = JSONValue.firstString(dict, keys: ["MvName", "filename", "FileName", "name"])
        guard !id.isEmpty || !name.isEmpty else { return nil }
        return SearchMV(
            id: id.isEmpty ? name : id,
            name: name.isEmpty ? "未命名 MV" : name,
            artist: JSONValue.firstString(dict, keys: ["SingerName", "singername", "author_name"]),
            coverURL: CoverURL.make(JSONValue.firstString(dict, keys: ["Pic", "img", "cover", "erect_pic"]), size: 240)
        )
    }
}

struct SearchView: View {
    @EnvironmentObject private var app: AppModel
    @State private var keyword = ""
    @State private var category: SearchCategory = .complex
    @State private var songs: [Song] = []
    @State private var playlists: [PlaylistSummary] = []
    @State private var albums: [SearchAlbum] = []
    @State private var artists: [SearchArtist] = []
    @State private var mvs: [SearchMV] = []
    @State private var hotKeywords: [String] = []
    @State private var loading = false
    @State private var errorText = ""
    @State private var searched = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("搜索歌曲、歌手、专辑、歌单", text: $keyword, onCommit: { Task { await search() } })
                    .textFieldStyle(.roundedBorder)
                Button("搜索") { Task { await search() } }
            }
            .padding()

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(SearchCategory.allCases) { item in
                        Button(item.title) {
                            category = item
                            if searched { Task { await search() } }
                        }
                        .font(.subheadline.weight(category == item ? .semibold : .regular))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(category == item ? Color.accentColor.opacity(0.16) : Color.clear, in: Capsule())
                    }
                }
                .padding(.horizontal)
            }
            .padding(.bottom, 8)

            if app.settings.searchRecommend, !searched, !hotKeywords.isEmpty, keyword.isEmpty {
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
                Spacer()
            } else if !errorText.isEmpty {
                EmptyState(title: "搜索失败", subtitle: errorText)
            } else if !searched {
                EmptyState(
                    title: app.settings.searchRecommend ? "推荐搜索" : "搜索音乐",
                    subtitle: app.session.isAuthenticated
                        ? (app.settings.searchRecommend ? "输入关键词，或点选热门搜索" : "输入关键词开始搜索")
                        : "搜索通常需要先登录酷狗账号"
                )
            } else {
                results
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
            if searched {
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

    @ViewBuilder
    private var results: some View {
        switch category {
        case .complex:
            complexResults
        case .song:
            songList(songs)
        case .special:
            playlistList(playlists)
        case .album:
            albumList(albums)
        case .mv:
            mvList(mvs)
        case .author:
            artistList(artists)
        }
    }

    private var complexResults: some View {
        List {
            if !artists.isEmpty {
                Section("歌手") {
                    ForEach(artists.prefix(4)) { artist in
                        NavigationLink(destination: ArtistDetailView(artist: artist)) {
                            artistRow(artist)
                        }
                    }
                    Button("查看更多歌手") { switchCategory(.author) }
                }
            }
            if !songs.isEmpty {
                Section("单曲") {
                    ForEach(Array(songs.prefix(8).enumerated()), id: \.element.id) { index, song in
                        Button {
                            app.player.play(songs: Array(songs.prefix(8)), startAt: index)
                            app.player.showFullPlayer = true
                        } label: {
                            SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
                        }
                    }
                    Button("查看更多单曲") { switchCategory(.song) }
                }
            }
            if !albums.isEmpty {
                Section("专辑") {
                    ForEach(albums.prefix(4)) { album in
                        NavigationLink(destination: AlbumDetailView(album: album)) {
                            albumRow(album)
                        }
                    }
                    Button("查看更多专辑") { switchCategory(.album) }
                }
            }
            if !playlists.isEmpty {
                Section("歌单") {
                    ForEach(playlists.prefix(4)) { playlist in
                        NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                            playlistRow(playlist)
                        }
                    }
                    Button("查看更多歌单") { switchCategory(.special) }
                }
            }
            if !mvs.isEmpty {
                Section("MV") {
                    ForEach(mvs.prefix(4)) { mv in
                        mvRow(mv)
                    }
                    Button("查看更多 MV") { switchCategory(.mv) }
                }
            }
        }
        .listStyle(.plain)
        .overlay {
            if artists.isEmpty && songs.isEmpty && albums.isEmpty && playlists.isEmpty && mvs.isEmpty {
                EmptyState(title: "没有找到相关结果", subtitle: keyword)
            }
        }
    }

    private func songList(_ items: [Song]) -> some View {
        List(Array(items.enumerated()), id: \.element.id) { index, song in
            Button {
                app.player.play(songs: items, startAt: index)
                app.player.showFullPlayer = true
            } label: {
                SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
            }
        }
        .listStyle(.plain)
        .overlay { emptyOverlay(items.isEmpty) }
    }

    private func playlistList(_ items: [PlaylistSummary]) -> some View {
        List(items) { playlist in
            NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                playlistRow(playlist)
            }
        }
        .listStyle(.plain)
        .overlay { emptyOverlay(items.isEmpty) }
    }

    private func albumList(_ items: [SearchAlbum]) -> some View {
        List(items) { album in
            NavigationLink(destination: AlbumDetailView(album: album)) {
                albumRow(album)
            }
        }
        .listStyle(.plain)
        .overlay { emptyOverlay(items.isEmpty) }
    }

    private func artistList(_ items: [SearchArtist]) -> some View {
        List(items) { artist in
            NavigationLink(destination: ArtistDetailView(artist: artist)) {
                artistRow(artist)
            }
        }
        .listStyle(.plain)
        .overlay { emptyOverlay(items.isEmpty) }
    }

    private func mvList(_ items: [SearchMV]) -> some View {
        List(items) { mv in
            mvRow(mv)
        }
        .listStyle(.plain)
        .overlay { emptyOverlay(items.isEmpty) }
    }

    private func emptyOverlay(_ isEmpty: Bool) -> some View {
        Group {
            if isEmpty {
                EmptyState(title: "没有找到相关结果", subtitle: keyword)
            }
        }
    }

    private func artistRow(_ artist: SearchArtist) -> some View {
        HStack(spacing: 12) {
            CoverImage(urlString: artist.avatar, cornerRadius: 24)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(artist.name).foregroundColor(.primary)
                Text("专辑 \(artist.albumCount) · 单曲 \(artist.songCount)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func albumRow(_ album: SearchAlbum) -> some View {
        HStack(spacing: 12) {
            CoverImage(urlString: album.coverURL).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(album.name).foregroundColor(.primary).lineLimit(1)
                Text(album.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }
    }

    private func playlistRow(_ playlist: PlaylistSummary) -> some View {
        HStack(spacing: 12) {
            CoverImage(urlString: playlist.coverURL).frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.name).foregroundColor(.primary).lineLimit(2)
                if playlist.songCount > 0 {
                    Text("\(playlist.songCount) 首").font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }

    private func mvRow(_ mv: SearchMV) -> some View {
        HStack(spacing: 12) {
            CoverImage(urlString: mv.coverURL).frame(width: 64, height: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(mv.name).foregroundColor(.primary).lineLimit(2)
                Text(mv.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
            }
        }
    }

    private func switchCategory(_ next: SearchCategory) {
        category = next
        Task { await search() }
    }

    private func search() async {
        let text = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        loading = true
        errorText = ""
        searched = true
        songs = []
        playlists = []
        albums = []
        artists = []
        mvs = []
        do {
            if category == .complex {
                let json = try await APIClient.shared.get("/search/complex", query: ["keywords": text])
                applyComplex(json)
                if isCurrentEmpty {
                    try await loadComplexFallback(text)
                }
            } else {
                let json = try await APIClient.shared.get("/search", query: [
                    "keywords": text,
                    "page": "1",
                    "pagesize": "30",
                    "type": category.rawValue
                ])
                applyTyped(json)
            }
            if isCurrentEmpty {
                errorText = app.session.isAuthenticated ? "没有找到相关结果" : "没有结果，可先登录后再试"
            }
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }

    private var isCurrentEmpty: Bool {
        switch category {
        case .complex: return songs.isEmpty && playlists.isEmpty && albums.isEmpty && artists.isEmpty && mvs.isEmpty
        case .song: return songs.isEmpty
        case .special: return playlists.isEmpty
        case .album: return albums.isEmpty
        case .mv: return mvs.isEmpty
        case .author: return artists.isEmpty
        }
    }

    private func applyComplex(_ json: [String: Any]) {
        let data = JSONValue.dictionary(json["data"])
        for section in JSONValue.array(data["lists"]) {
            let dict = JSONValue.dictionary(section)
            let type = JSONValue.string(dict["type"])
            let lists = JSONValue.array(dict["lists"])
            switch type {
            case "song": songs = lists.compactMap(Song.parse)
            case "author": artists = lists.compactMap(SearchArtist.parse)
            case "album": albums = lists.compactMap(SearchAlbum.parse)
            case "collect", "special": playlists = lists.compactMap(PlaylistSummary.parse)
            case "mv": mvs = lists.compactMap(SearchMV.parse)
            default: break
            }
        }
    }

    private func loadComplexFallback(_ text: String) async throws {
        async let songJSON = APIClient.shared.get("/search", query: [
            "keywords": text, "page": "1", "pagesize": "30", "type": "song"
        ])
        async let playlistJSON = APIClient.shared.get("/search", query: [
            "keywords": text, "page": "1", "pagesize": "8", "type": "special"
        ])
        async let albumJSON = APIClient.shared.get("/search", query: [
            "keywords": text, "page": "1", "pagesize": "8", "type": "album"
        ])
        async let artistJSON = APIClient.shared.get("/search", query: [
            "keywords": text, "page": "1", "pagesize": "8", "type": "author"
        ])
        async let mvJSON = APIClient.shared.get("/search", query: [
            "keywords": text, "page": "1", "pagesize": "8", "type": "mv"
        ])
        let songData = JSONValue.dictionary(try await songJSON["data"])
        let playlistData = JSONValue.dictionary(try await playlistJSON["data"])
        let albumData = JSONValue.dictionary(try await albumJSON["data"])
        let artistData = JSONValue.dictionary(try await artistJSON["data"])
        let mvData = JSONValue.dictionary(try await mvJSON["data"])
        songs = JSONValue.array(songData["lists"]).compactMap(Song.parse)
        playlists = JSONValue.array(playlistData["lists"]).compactMap(PlaylistSummary.parse)
        albums = JSONValue.array(albumData["lists"]).compactMap(SearchAlbum.parse)
        artists = JSONValue.array(artistData["lists"]).compactMap(SearchArtist.parse)
        mvs = JSONValue.array(mvData["lists"]).compactMap(SearchMV.parse)
    }

    private func applyTyped(_ json: [String: Any]) {
        let data = JSONValue.dictionary(json["data"])
        let lists = JSONValue.array(data["lists"]).isEmpty ? JSONValue.array(json["data"]) : JSONValue.array(data["lists"])
        switch category {
        case .song: songs = lists.compactMap(Song.parse)
        case .special: playlists = lists.compactMap(PlaylistSummary.parse)
        case .album: albums = lists.compactMap(SearchAlbum.parse)
        case .author: artists = lists.compactMap(SearchArtist.parse)
        case .mv: mvs = lists.compactMap(SearchMV.parse)
        case .complex: break
        }
    }
}

struct AlbumDetailView: View {
    @EnvironmentObject private var app: AppModel
    let album: SearchAlbum
    @State private var songs: [Song] = []
    @State private var errorText = ""
    @State private var loading = true

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CoverImage(urlString: album.coverURL, cornerRadius: 16)
                        .frame(width: 88, height: 88)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(album.name).font(.headline)
                        Text(album.artist).font(.caption).foregroundColor(.secondary)
                        Button("播放全部") { app.player.play(songs: songs) }
                            .disabled(songs.isEmpty)
                    }
                }
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                Button {
                    app.player.play(songs: songs, startAt: index)
                } label: {
                    SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
                }
            }
        }
        .navigationTitle(album.name)
        .overlay {
            if loading { ProgressView() }
            else if songs.isEmpty {
                EmptyState(title: "暂无歌曲", subtitle: errorText.isEmpty ? "这个专辑还没有可播放歌曲" : errorText)
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        do {
            let json = try await APIClient.shared.get("/album/songs", query: [
                "id": album.id,
                "page": "1",
                "pagesize": "100"
            ])
            let data = JSONValue.dictionary(json["data"])
            songs = JSONValue.array(data["songs"]).compactMap(Song.parse)
            if songs.isEmpty {
                songs = MusicAPI.songs(from: json)
            }
            errorText = ""
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}

struct ArtistDetailView: View {
    @EnvironmentObject private var app: AppModel
    let artist: SearchArtist
    @State private var songs: [Song] = []
    @State private var errorText = ""
    @State private var loading = true

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    CoverImage(urlString: artist.avatar, cornerRadius: 36)
                        .frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 8) {
                        Text(artist.name).font(.headline)
                        Button("播放全部") { app.player.play(songs: songs) }
                            .disabled(songs.isEmpty)
                    }
                }
            }
            ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                Button {
                    app.player.play(songs: songs, startAt: index)
                } label: {
                    SongRow(song: song, downloaded: app.downloads.isDownloaded(song.hash))
                }
            }
        }
        .navigationTitle(artist.name)
        .overlay {
            if loading { ProgressView() }
            else if songs.isEmpty {
                EmptyState(title: "暂无歌曲", subtitle: errorText.isEmpty ? "这位歌手还没有可播放歌曲" : errorText)
            }
        }
        .task { await load() }
    }

    private func load() async {
        loading = true
        do {
            let json = try await APIClient.shared.get("/artist/audios", query: [
                "id": artist.id,
                "page": "1",
                "pagesize": "50",
                "sort": "hot"
            ])
            songs = JSONValue.array(json["data"]).compactMap(Song.parse)
            if songs.isEmpty {
                songs = MusicAPI.songs(from: json)
            }
            errorText = ""
        } catch {
            errorText = error.localizedDescription
        }
        loading = false
    }
}
