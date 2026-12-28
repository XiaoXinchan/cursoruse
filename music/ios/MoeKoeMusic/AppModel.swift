import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    let session = SessionStore()
    let downloads = DownloadLibrary()
    let player = PlaybackController()

    @Published var bootMessage = "正在准备音乐服务…"
    @Published var banner = ""

    private var cancellables = Set<AnyCancellable>()

    init() {
        APIClient.shared.sessionStore = session
        player.attach(session: session, downloads: downloads)
        session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        downloads.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        player.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
    }

    func bootstrap() async {
        await APIClient.shared.registerDeviceIfNeeded()
        bootMessage = ""
        if !session.statusMessage.isEmpty {
            banner = session.statusMessage
        }
    }
}
