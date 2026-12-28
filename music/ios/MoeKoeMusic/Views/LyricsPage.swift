import SwiftUI

struct LyricsPage: View {
    @EnvironmentObject private var app: AppModel
    @State private var showTranslation = true
    @State private var message = ""

    var body: some View {
        VStack(spacing: 12) {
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
                                            .foregroundColor(isActive(line) ? MoeTheme.accent : .primary)
                                        if showTranslation, !line.translated.isEmpty {
                                            Text(line.translated)
                                                .font(.subheadline)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                                .id(line.id)
                            }
                        }
                        .padding(.vertical, 24)
                    }
                    .onChange(of: activeLineID) { newValue in
                        if let newValue {
                            withAnimation { proxy.scrollTo(newValue, anchor: .center) }
                        }
                    }
                }
            }

            HStack(spacing: 12) {
                Button(showTranslation ? "隐藏翻译" : "显示翻译") {
                    showTranslation.toggle()
                }
                Button("下载歌曲") {
                    guard let song = app.player.currentSong else { return }
                    Task { await app.downloads.download(song: song, authenticated: app.session.isAuthenticated) }
                }
                Button("下载歌词") {
                    guard let song = app.player.currentSong else { return }
                    Task {
                        do {
                            _ = try await app.downloads.downloadLyrics(for: song)
                            message = "歌词已保存到文件"
                        } catch {
                            message = error.localizedDescription
                        }
                    }
                }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .moeGlass(in: Capsule())

            if !message.isEmpty {
                Text(message).font(.caption).foregroundColor(.secondary)
            }
            if !app.downloads.lastError.isEmpty {
                Text(app.downloads.lastError).font(.caption).foregroundColor(.red)
            }
            ProgressBlock()
        }
        .padding(.bottom, 12)
    }

    private var activeLineID: Int? {
        let ms = Int(app.player.currentTime * 1000)
        return app.player.lyrics.last(where: { $0.startMs <= ms })?.id
    }

    private func isActive(_ line: LyricLine) -> Bool {
        line.id == activeLineID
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
                                Image(systemName: "speaker.wave.2.fill").foregroundColor(MoeTheme.accent)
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
