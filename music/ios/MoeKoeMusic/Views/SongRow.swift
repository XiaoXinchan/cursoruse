import SwiftUI

struct SongRow: View {
    let song: Song
    var trailing: String = ""
    var downloaded: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            CoverImage(urlString: song.coverURL)
                .frame(width: 48, height: 48)
            VStack(alignment: .leading, spacing: 4) {
                Text(song.name)
                    .font(.body.weight(.medium))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                Text(song.artist)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if downloaded {
                Image(systemName: "arrow.down.circle.fill")
                    .foregroundColor(MoeTheme.accent)
            }
            if !trailing.isEmpty {
                Text(trailing)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}

struct EmptyState: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "music.note.list")
                .font(.largeTitle)
                .foregroundColor(MoeTheme.accent)
            Text(title).font(.headline)
            Text(subtitle)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
