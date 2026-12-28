import SwiftUI

struct MiniPlayerBar: View {
    @EnvironmentObject private var app: AppModel

    var body: some View {
        if let song = app.player.currentSong {
            Button {
                app.player.showFullPlayer = true
            } label: {
                HStack(spacing: 12) {
                    CoverImage(urlString: song.coverURL, cornerRadius: 8)
                        .frame(width: 42, height: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(song.artist).font(.caption).foregroundColor(.secondary).lineLimit(1)
                    }
                    Spacer()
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
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .moeGlass(in: Capsule(), tint: MoeTheme.accent.opacity(0.18))
                .padding(.horizontal, 12)
            }
            .buttonStyle(.plain)
            .foregroundColor(.primary)
        }
    }
}
