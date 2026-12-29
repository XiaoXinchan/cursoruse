import SwiftUI

struct LyricsScrollView: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        Group {
            if app.player.lyrics.isEmpty {
                EmptyState(title: app.player.lyricsMessage, subtitle: app.player.currentSong?.name ?? "")
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 16) {
                            ForEach(app.player.lyrics) { line in
                                Button {
                                    app.player.seek(to: Double(line.startMs) / 1000)
                                } label: {
                                    VStack(spacing: 4) {
                                        Text(line.text)
                                            .font(isActive(line) ? .title3.bold() : .body)
                                            .foregroundColor(isActive(line) ? Color.accentColor : .primary)
                                        if app.settings.lyricsTranslation, !line.translated.isEmpty {
                                            Text(line.translated)
                                                .font(.subheadline)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .opacity(isActive(line) ? 1 : 0.55)
                                }
                                .id(line.id)
                            }
                        }
                        .padding(.vertical, 36)
                        .padding(.horizontal, 16)
                    }
                    .onAppear {
                        scrollToActive(proxy)
                    }
                    .onChange(of: activeLineID) { _ in
                        scrollToActive(proxy)
                    }
                    .onChange(of: app.player.currentSong?.hash) { _ in
                        scrollToActive(proxy)
                    }
                }
            }
        }
    }

    private var activeLineID: Int? {
        let ms = Int(app.player.currentTime * 1000)
        return app.player.lyrics.last(where: { $0.startMs <= ms })?.id
    }

    private func isActive(_ line: LyricLine) -> Bool {
        line.id == activeLineID
    }

    private func scrollToActive(_ proxy: ScrollViewProxy) {
        guard let activeLineID else { return }
        withAnimation { proxy.scrollTo(activeLineID, anchor: .center) }
    }
}

struct QueueView: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationView {
            List {
                ForEach(Array(app.player.queue.enumerated()), id: \.element.id) { index, song in
                    Button {
                        app.player.playSong(at: index)
                    } label: {
                        HStack {
                            SongRow(song: song)
                            if index == app.player.currentIndex {
                                Image(systemName: "speaker.wave.2.fill").foregroundColor(.accentColor)
                            }
                        }
                    }
                }
                .onDelete { offsets in
                    offsets.sorted(by: >).forEach(app.player.remove)
                }
                .onMove(perform: app.player.move)
            }
            .navigationTitle("播放列表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    EditButton()
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("清空") { app.player.clearQueue() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }
}
