import SwiftUI

struct MiniPlayerBar: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        if let song = app.player.currentSong {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button {
                        app.player.showFullPlayer = true
                    } label: {
                        HStack(spacing: 10) {
                            CoverImage(urlString: song.coverURL, cornerRadius: 8)
                                .frame(width: 42, height: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(song.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(song.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        app.player.playPrevious()
                    } label: {
                        Image(systemName: "backward.fill")
                    }
                    .buttonStyle(.plain)
                    Button {
                        app.player.togglePlayPause()
                    } label: {
                        Image(systemName: app.player.isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                    }
                    .buttonStyle(.plain)
                    Button {
                        app.player.playNextTrack()
                    } label: {
                        Image(systemName: "forward.fill")
                    }
                    .buttonStyle(.plain)
                }

                HStack(spacing: 10) {
                    QualityMenu(compact: true)
                    DownloadSongButton(song: song, compact: false)
                    Spacer()
                    if app.player.isSwitchingQuality {
                        Text("切换音质中").font(.caption).foregroundColor(.secondary)
                    } else if !app.player.resolvedQuality.isEmpty {
                        Text("当前 \(AudioQuality.label(for: app.player.resolvedQuality))")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .moeGlass(in: RoundedRectangle(cornerRadius: 22, style: .continuous), tint: Color.accentColor.opacity(0.18))
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            .foregroundColor(.primary)
        }
    }
}
