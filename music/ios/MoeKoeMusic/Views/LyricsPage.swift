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
                                            .foregroundColor(isActive(line) ? Color.accentColor : .white)
                                        if app.settings.lyricsTranslation, !line.translated.isEmpty {
                                            Text(line.translated)
                                                .font(.subheadline)
                                                .foregroundColor(.white.opacity(0.7))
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

struct QueuePopupView: View {
    @EnvironmentObject private var app: AppModel
    var onClose: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("播放列表 (\(app.player.queue.count))")
                    .font(.headline)
                Spacer()
                Button("清空") { app.player.clearQueue() }
                    .font(.subheadline)
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(app.player.queue.enumerated()), id: \.element.id) { index, song in
                            HStack(spacing: 0) {
                                Button {
                                    app.player.playSong(at: index)
                                    onClose()
                                } label: {
                                    HStack(spacing: 8) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(song.name)
                                                .font(.subheadline.weight(index == app.player.currentIndex ? .bold : .regular))
                                                .foregroundColor(index == app.player.currentIndex ? Color.accentColor : .primary)
                                                .lineLimit(1)
                                            Text(song.artist)
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 8)
                                        if index == app.player.currentIndex {
                                            Image(systemName: "speaker.wave.2.fill")
                                                .font(.caption)
                                                .foregroundColor(.accentColor)
                                        }
                                    }
                                    .padding(.leading, 12)
                                    .padding(.trailing, index == app.player.currentIndex ? 12 : 4)
                                    .padding(.vertical, 8)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("播放 \(song.name)")

                                if index != app.player.currentIndex {
                                    Button {
                                        app.player.remove(at: index)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .frame(width: 36, height: 36)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("移除")
                                }
                            }
                            .id(song.id)
                            Divider().padding(.leading, 12)
                        }
                    }
                }
                .onAppear {
                    if let current = app.player.currentSong {
                        proxy.scrollTo(current.id, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 300, height: 360)
        .moeGlassCard(cornerRadius: 16)
        .shadow(color: .black.opacity(0.28), radius: 18, y: 8)
    }
}
