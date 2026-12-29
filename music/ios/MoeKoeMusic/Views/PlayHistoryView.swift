import SwiftUI

struct PlayHistoryView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        List {
            ForEach(Array(app.history.items.enumerated()), id: \.element.id) { index, item in
                Button {
                    app.player.play(songs: app.history.songs, startAt: index)
                    app.player.showFullPlayer = true
                } label: {
                    SongRow(song: item.song, trailing: item.song.durationText)
                }
                .buttonStyle(.plain)
            }
            .onDelete(perform: app.history.remove)
        }
        .navigationTitle("播放记录")
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("清空") { app.history.clear() }
                    .disabled(app.history.items.isEmpty)
            }
        }
        .overlay {
            if app.history.items.isEmpty {
                EmptyState(title: "还没有播放记录", subtitle: "播放过的歌曲会显示在这里")
            }
        }
    }
}
