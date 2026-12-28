import SwiftUI

struct QualityMenu: View {
    @EnvironmentObject private var app: AppModel
    var compact = false

    var body: some View {
        Menu {
            if app.player.playingLocalFile {
                Text("当前播放本地文件")
            } else if !app.session.isAuthenticated {
                Text("登录后可切换音质")
            } else {
                ForEach(options) { option in
                    Button {
                        app.player.switchQuality(option)
                    } label: {
                        if option.value == displayedQuality {
                            Label(detail(for: option), systemImage: "checkmark")
                        } else {
                            Text(detail(for: option))
                        }
                    }
                }
            }
        } label: {
            Text(labelText)
                .font(compact ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
                .foregroundColor(.primary)
                .padding(.horizontal, compact ? 8 : 12)
                .padding(.vertical, compact ? 5 : 7)
                .moeGlass(in: Capsule())
        }
        .disabled(app.player.isSwitchingQuality)
        .accessibilityLabel("音质")
    }

    private var options: [QualityOption] {
        if !app.player.qualityOptions.isEmpty {
            return app.player.qualityOptions
        }
        return AudioQuality.allCases.map {
            QualityOption(value: $0.rawValue, hash: app.player.currentSong?.hash ?? "", label: $0.label)
        }
    }

    private var displayedQuality: String {
        if !app.player.resolvedQuality.isEmpty {
            return app.player.resolvedQuality
        }
        return app.settings.quality.rawValue
    }

    private var labelText: String {
        if app.player.playingLocalFile { return "本地" }
        if !app.session.isAuthenticated { return "试听" }
        return AudioQuality.label(for: displayedQuality)
    }

    private func detail(for option: QualityOption) -> String {
        AudioQuality(rawValue: option.value)?.detail ?? option.label
    }
}

struct DownloadSongButton: View {
    @EnvironmentObject private var app: AppModel
    var song: Song?
    var compact = false

    var body: some View {
        Button {
            guard let song else { return }
            Task { await app.downloadSong(song) }
        } label: {
            if app.downloads.activeHash == song?.hash, song != nil {
                ProgressView()
                    .frame(width: compact ? 22 : 28, height: compact ? 22 : 28)
            } else if compact {
                Image(systemName: downloaded ? "arrow.down.circle.fill" : "arrow.down.circle")
                    .font(.title3)
            } else {
                Label(downloaded ? "已下载" : "下载", systemImage: downloaded ? "arrow.down.circle.fill" : "arrow.down.circle")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .moeGlass(in: Capsule())
            }
        }
        .buttonStyle(.plain)
        .disabled(song == nil || downloaded)
        .accessibilityLabel(downloaded ? "已下载" : "下载")
    }

    private var downloaded: Bool {
        guard let song else { return false }
        return app.downloads.isDownloaded(song.hash)
    }
}
