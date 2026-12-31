import Foundation
import Combine

@MainActor
final class DownloadLibrary: ObservableObject {
    @Published private(set) var tracks: [DownloadedTrack] = []
    @Published var activeHash: String = ""
    @Published var progress: Double = 0
    @Published var lastError: String = ""

    private let fileManager = FileManager.default

    var rootURL: URL {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("HM&Music", isDirectory: true)
    }

    var songsURL: URL { rootURL.appendingPathComponent("Songs", isDirectory: true) }
    var lyricsURL: URL { rootURL.appendingPathComponent("Lyrics", isDirectory: true) }
    var coversURL: URL { rootURL.appendingPathComponent("Covers", isDirectory: true) }
    var indexURL: URL { rootURL.appendingPathComponent("Library.json") }

    init() {
        createDirectories()
        loadIndex()
    }

    func isDownloaded(_ hash: String) -> Bool {
        tracks.contains(where: { $0.hash == hash })
    }

    func localAudioURL(for hash: String) -> URL? {
        guard let track = tracks.first(where: { $0.hash == hash }) else { return nil }
        let url = songsURL.appendingPathComponent(track.fileName)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func localLyrics(for hash: String) -> String? {
        guard let track = tracks.first(where: { $0.hash == hash }), !track.lyricFileName.isEmpty else { return nil }
        let url = lyricsURL.appendingPathComponent(track.lyricFileName)
        return try? String(contentsOf: url, encoding: .utf8)
    }

    func download(song: Song, authenticated: Bool, quality: String) async {
        if isDownloaded(song.hash) { return }
        activeHash = song.hash
        progress = 0
        lastError = ""
        do {
            let resolved = try await MusicAPI.resolvePlayback(
                hash: song.hash,
                preferredQuality: quality,
                authenticated: authenticated,
                albumId: song.albumId,
                albumAudioId: song.albumAudioId
            )
            let tempURL = try await fetchAudioFile(from: resolved.url)
            progress = 0.85
            let ext = resolved.ext.isEmpty ? "mp3" : resolved.ext
            let fileName = sanitized("\(song.artist) - \(song.name).\(song.hash).\(ext)")
            let destination = songsURL.appendingPathComponent(fileName)
            if fileManager.fileExists(atPath: destination.path) {
                try fileManager.removeItem(at: destination)
            }
            try fileManager.moveItem(at: tempURL, to: destination)

            var lyricFile = ""
            if let lyricText = try? await MusicAPI.lyrics(hash: song.hash) {
                let lines = LyricsParser.parse(lyricText)
                let lrc = lines.isEmpty ? lyricText : LyricsParser.lrc(from: lines)
                lyricFile = sanitized("\(song.artist) - \(song.name).\(song.hash).lrc")
                try lrc.write(to: lyricsURL.appendingPathComponent(lyricFile), atomically: true, encoding: .utf8)
            }

            if let coverURL = URL(string: song.coverURL), !song.coverURL.isEmpty,
               let (data, _) = try? await URLSession.shared.data(from: coverURL) {
                try? data.write(to: coversURL.appendingPathComponent("\(song.hash).jpg"))
            }

            let track = DownloadedTrack(
                hash: song.hash,
                name: song.name,
                artist: song.artist,
                album: song.album,
                coverURL: song.coverURL,
                durationMs: song.durationMs,
                fileName: fileName,
                lyricFileName: lyricFile,
                downloadedAt: Date()
            )
            tracks.removeAll { $0.hash == song.hash }
            tracks.insert(track, at: 0)
            saveIndex()
            progress = 1
        } catch {
            lastError = error.localizedDescription
        }
        activeHash = ""
    }

    func downloadLyrics(for song: Song) async throws -> URL {
        let lyricText = try await MusicAPI.lyrics(hash: song.hash)
        let lines = LyricsParser.parse(lyricText)
        let lrc = lines.isEmpty ? lyricText : LyricsParser.lrc(from: lines)
        let lyricFile = sanitized("\(song.artist) - \(song.name).\(song.hash).lrc")
        let url = lyricsURL.appendingPathComponent(lyricFile)
        try lrc.write(to: url, atomically: true, encoding: .utf8)
        if let index = tracks.firstIndex(where: { $0.hash == song.hash }) {
            tracks[index].lyricFileName = lyricFile
            saveIndex()
        }
        return url
    }

    func delete(hash: String) {
        guard let track = tracks.first(where: { $0.hash == hash }) else { return }
        try? fileManager.removeItem(at: songsURL.appendingPathComponent(track.fileName))
        if !track.lyricFileName.isEmpty {
            try? fileManager.removeItem(at: lyricsURL.appendingPathComponent(track.lyricFileName))
        }
        try? fileManager.removeItem(at: coversURL.appendingPathComponent("\(hash).jpg"))
        tracks.removeAll { $0.hash == hash }
        saveIndex()
    }

    private func createDirectories() {
        let legacyURL = rootURL.deletingLastPathComponent().appendingPathComponent("MoeKoeMusic", isDirectory: true)
        if fileManager.fileExists(atPath: legacyURL.path), !fileManager.fileExists(atPath: rootURL.path) {
            try? fileManager.moveItem(at: legacyURL, to: rootURL)
        }
        for url in [rootURL, songsURL, lyricsURL, coversURL] {
            try? fileManager.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DownloadedTrack].self, from: data) else { return }
        tracks = decoded.filter { fileManager.fileExists(atPath: songsURL.appendingPathComponent($0.fileName).path) }
    }

    private func saveIndex() {
        if let data = try? JSONEncoder().encode(tracks) {
            try? data.write(to: indexURL, options: .atomic)
        }
    }

    private func fetchAudioFile(from url: URL) async throws -> URL {
        var lastError: Error = APIError.server("下载失败")
        for candidate in downloadCandidates(for: url) {
            do {
                let (tempURL, response) = try await URLSession.shared.download(from: candidate)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    try? fileManager.removeItem(at: tempURL)
                    lastError = APIError.server("下载失败（\(http.statusCode)）")
                    continue
                }
                let size = (try? fileManager.attributesOfItem(atPath: tempURL.path)[.size] as? NSNumber)?.intValue ?? 0
                if size < 1024 {
                    try? fileManager.removeItem(at: tempURL)
                    lastError = APIError.server("下载内容无效")
                    continue
                }
                return tempURL
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func downloadCandidates(for url: URL) -> [URL] {
        guard url.scheme?.lowercased() == "http",
              var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return [url]
        }
        components.scheme = "https"
        guard let secureURL = components.url, secureURL != url else { return [url] }
        return [secureURL, url]
    }

    private func sanitized(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:?%*|\"<>")
        return name.components(separatedBy: invalid).joined(separator: "_")
    }
}
