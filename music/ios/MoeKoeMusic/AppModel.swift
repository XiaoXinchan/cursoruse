import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    let session = SessionStore()
    let downloads = DownloadLibrary()
    let player = PlaybackController()
    let settings = SettingsStore()

    @Published var bootMessage = "正在准备音乐服务…"
    @Published var banner = ""

    private var cancellables = Set<AnyCancellable>()

    init() {
        APIClient.shared.sessionStore = session
        player.attach(session: session, downloads: downloads, settings: settings)
        session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        downloads.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        player.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.$quality
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] quality in
                self?.player.applyPreferredQuality(quality.rawValue)
            }
            .store(in: &cancellables)
    }

    func downloadSong(_ song: Song) async {
        await downloads.download(song: song, authenticated: session.isAuthenticated, quality: settings.quality.rawValue)
    }

    func bootstrap() async {
        await APIClient.shared.registerDeviceIfNeeded()
        bootMessage = ""
        if !session.statusMessage.isEmpty {
            banner = session.statusMessage
        }
    }
}
