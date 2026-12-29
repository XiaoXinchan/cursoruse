import SwiftUI

struct MiniPlayerBar: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        if let song = app.player.currentSong {
            HStack(spacing: 8) {
                CoverImage(urlString: song.coverURL, cornerRadius: 8)
                    .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(song.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(song.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                }

                Spacer(minLength: 4)

                QualityMenu(compact: true)
                DownloadSongButton(song: song)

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
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                GeometryReader { proxy in
                    let progress = app.player.duration > 0 ? min(max(app.player.currentTime / app.player.duration, 0), 1) : 0
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: proxy.size.width * progress, height: 2)
                }
                .frame(height: 2)
                .padding(.horizontal, 16)
                .padding(.bottom, 4)
            }
            .moeGlass(in: Capsule(), tint: Color.accentColor.opacity(0.18))
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
            .foregroundColor(.primary)
            .contentShape(Rectangle())
            .onTapGesture {
                app.player.showFullPlayer = true
            }
        }
    }
}
