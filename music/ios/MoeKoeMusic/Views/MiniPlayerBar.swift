import SwiftUI

struct MiniPlayerBar: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        if let song = app.player.currentSong {
            HStack(spacing: 8) {
                Button {
                    app.player.showFullPlayer = true
                } label: {
                    HStack(spacing: 8) {
                        CoverImage(urlString: song.coverURL, cornerRadius: 8)
                            .frame(width: 40, height: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            Text(song.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                        }
                    }
                }
                .buttonStyle(.plain)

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
            .moeGlass(in: Capsule(), tint: Color.accentColor.opacity(0.18))
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            .foregroundColor(.primary)
        }
    }
}
