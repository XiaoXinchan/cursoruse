import Combine
import Foundation

struct PlayHistoryItem: Codable, Identifiable, Hashable {
    var song: Song
    var playedAt: Date

    var id: String { song.hash }
}

@MainActor
final class PlayHistoryStore: ObservableObject {
    @Published private(set) var items: [PlayHistoryItem] = []

    private let fileManager = FileManager.default
    private let limit = 300

    private var fileURL: URL {
        let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let root = documents.appendingPathComponent("HM&Music", isDirectory: true)
        try? fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("PlayHistory.json")
    }

    var songs: [Song] {
        items.map(\.song)
    }

    init() {
        load()
    }

    func record(_ song: Song) {
        guard !song.hash.isEmpty else { return }
        items.removeAll { $0.song.hash == song.hash }
        items.insert(PlayHistoryItem(song: song, playedAt: Date()), at: 0)
        if items.count > limit {
            items = Array(items.prefix(limit))
        }
        save()
    }

    func remove(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([PlayHistoryItem].self, from: data) else { return }
        items = deduplicated(decoded)
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func deduplicated(_ source: [PlayHistoryItem]) -> [PlayHistoryItem] {
        var seen = Set<String>()
        var result: [PlayHistoryItem] = []
        for item in source.sorted(by: { $0.playedAt > $1.playedAt }) {
            guard !item.song.hash.isEmpty, seen.insert(item.song.hash).inserted else { continue }
            result.append(item)
            if result.count >= limit { break }
        }
        return result
    }
}
