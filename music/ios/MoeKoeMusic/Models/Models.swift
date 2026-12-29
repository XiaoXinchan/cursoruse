import Foundation

struct Song: Identifiable, Codable, Hashable {
    var hash: String
    var name: String
    var artist: String
    var album: String
    var coverURL: String
    var durationMs: Int

    var id: String { hash }

    var durationText: String {
        let total = max(durationMs / 1000, 0)
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    static func parse(_ raw: Any) -> Song? {
        let dict = JSONValue.dictionary(raw)
        let hash = JSONValue.firstString(dict, keys: ["hash", "FileHash", "audio_hash", "Hash"])
        guard !hash.isEmpty else { return nil }

        let filename = JSONValue.firstString(dict, keys: ["filename", "fileName", "SongName", "ori_audio_name", "name", "audio_name"])
        var name = JSONValue.firstString(dict, keys: ["ori_audio_name", "songname", "SongName", "audio_name", "name"])
        var artist = JSONValue.firstString(dict, keys: ["author_name", "singername", "SingerName", "author", "singer"])
        if name.isEmpty || artist.isEmpty, filename.contains(" - ") {
            let parts = filename.components(separatedBy: " - ")
            if artist.isEmpty { artist = parts.first ?? "" }
            if name.isEmpty { name = parts.dropFirst().joined(separator: " - ") }
        }
        if name.isEmpty { name = filename.isEmpty ? "未知歌曲" : filename }
        if artist.isEmpty { artist = "未知歌手" }

        let album = JSONValue.firstString(dict, keys: ["album_name", "AlbumName", "album"])
        var cover = JSONValue.firstString(dict, keys: ["sizable_cover", "cover", "Image", "img", "album_sizable_cover", "union_cover"])
        if cover.isEmpty {
            let trans = JSONValue.dictionary(dict["trans_param"])
            cover = JSONValue.firstString(trans, keys: ["union_cover"])
        }
        if cover.isEmpty {
            let albumInfo = JSONValue.dictionary(dict["album_info"])
            cover = JSONValue.firstString(albumInfo, keys: ["sizable_cover", "cover"])
        }
        let duration = JSONValue.int(dict["time_length"] ?? dict["timelen"] ?? dict["duration"] ?? dict["Duration"] ?? dict["timeLength"])
        let durationMs = duration > 0 && duration < 10000 ? duration * 1000 : duration

        return Song(
            hash: hash,
            name: name,
            artist: artist,
            album: album,
            coverURL: CoverURL.make(cover),
            durationMs: durationMs
        )
    }
}

struct PlaylistSummary: Identifiable, Hashable {
    var id: String
    var name: String
    var coverURL: String
    var intro: String
    var songCount: Int
    var listId: String

    static func parse(_ raw: Any) -> PlaylistSummary? {
        let dict = JSONValue.dictionary(raw)
        let id = JSONValue.firstString(dict, keys: ["global_collection_id", "gid", "specialid", "listid", "id"])
        guard !id.isEmpty else { return nil }
        let name = JSONValue.firstString(dict, keys: ["specialname", "name", "listname"])
        let cover = JSONValue.firstString(dict, keys: ["flexible_cover", "img", "pic", "sizable_cover", "imgurl"])
        return PlaylistSummary(
            id: id,
            name: name.isEmpty ? "未命名歌单" : name,
            coverURL: CoverURL.make(cover, size: 240),
            intro: JSONValue.firstString(dict, keys: ["intro", "desc"]),
            songCount: JSONValue.int(dict["songcount"] ?? dict["count"] ?? dict["song_count"]),
            listId: JSONValue.firstString(dict, keys: ["listid", "specialid"])
        )
    }
}

struct UserProfile: Codable, Hashable {
    var userid: String
    var token: String
    var t1: String
    var nickname: String
    var pic: String
}

struct DeviceProfile: Codable, Hashable {
    var dfid: String
    var mid: String
    var guid: String
    var serverDev: String
    var mac: String
}

enum PlaybackMode: String, CaseIterable, Codable {
    case sequential
    case listLoop
    case singleLoop
    case shuffle

    var title: String {
        switch self {
        case .sequential: return "顺序播放"
        case .listLoop: return "列表循环"
        case .singleLoop: return "单曲循环"
        case .shuffle: return "随机播放"
        }
    }

    var systemImage: String {
        switch self {
        case .sequential: return "list.bullet"
        case .listLoop: return "repeat"
        case .singleLoop: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }

    var next: PlaybackMode {
        let all = PlaybackMode.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }
}

struct LyricLine: Identifiable, Hashable {
    var id: Int
    var startMs: Int
    var durationMs: Int
    var text: String
    var translated: String
    var romanized: String
}

struct DownloadedTrack: Codable, Identifiable, Hashable {
    var hash: String
    var name: String
    var artist: String
    var album: String
    var coverURL: String
    var durationMs: Int
    var fileName: String
    var lyricFileName: String
    var downloadedAt: Date

    var id: String { hash }

    var song: Song {
        Song(hash: hash, name: name, artist: artist, album: album, coverURL: coverURL, durationMs: durationMs)
    }
}
