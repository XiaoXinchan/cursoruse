import Combine
import Foundation

@MainActor
final class AppModel: ObservableObject {
    let session = SessionStore()
    let downloads = DownloadLibrary()
    let history = PlayHistoryStore()
    let player = PlaybackController()
    let settings = SettingsStore()
    let network = NetworkAccessMonitor()

    @Published var bootMessage = "正在准备音乐服务…"
    @Published var banner = ""
    @Published var contentReloadID = 0
    @Published var showLogin = false
    @Published var retryPlaybackAfterLogin = false
    @Published var claimingVIP = false
    @Published var vipMessage = ""
    private var vipClaimInFlight = false

    private var cancellables = Set<AnyCancellable>()

    init() {
        APIClient.shared.sessionStore = session
        player.attach(session: session, downloads: downloads, settings: settings, history: history)
        player.onAuthRequired = { [weak self] in
            self?.retryPlaybackAfterLogin = true
            self?.showLogin = true
        }
        session.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        downloads.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        history.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        player.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        network.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        settings.$quality
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] quality in
                self?.player.applyPreferredQuality(quality.rawValue)
            }
            .store(in: &cancellables)
        network.start { [weak self] in
            Task { await self?.handleNetworkReady() }
        }
    }

    func downloadSong(_ song: Song) async {
        await downloads.download(song: song, authenticated: session.isAuthenticated, quality: settings.quality.rawValue)
    }

    func finishLogin() {
        showLogin = false
        guard retryPlaybackAfterLogin else { return }
        retryPlaybackAfterLogin = false
        player.retryCurrent()
    }

    func claimVIP(manual: Bool) async {
        guard session.isAuthenticated else {
            if manual { vipMessage = "请先登录后再领取 VIP" }
            return
        }
        if vipClaimInFlight { return }
        vipClaimInFlight = true
        claimingVIP = true
        defer {
            vipClaimInFlight = false
            claimingVIP = false
        }

        await APIClient.shared.registerDeviceIfNeeded()
        let signed = await MusicAPI.claimDailyVIP()
        var message = signed.message
        if signed.canUpgrade, let userid = session.user?.userid, !userid.isEmpty {
            let upgraded = await MusicAPI.upgradeDailyVIP(userid: userid)
            if !upgraded.message.isEmpty, upgraded.message != signed.message {
                message = upgraded.alreadyDone && signed.alreadyDone ? signed.message : upgraded.message
            }
            if upgraded.message.contains("升级成功") {
                message = upgraded.message
            }
        }
        await refreshAccountProfile()
        if manual {
            vipMessage = message
        } else if message.contains("成功") {
            vipMessage = message
        }
    }

    func refreshAccountProfile() async {
        guard session.isAuthenticated else { return }
        guard let profile = await MusicAPI.refreshVIPStatus() else { return }
        session.updateProfile(
            nickname: profile.nickname,
            pic: profile.pic,
            isVip: profile.vip?.isVip,
            vipLabel: profile.vip?.label
        )
    }

    func bootstrap() async {
        await APIClient.shared.registerDeviceIfNeeded()
        bootMessage = ""
        if session.device != nil {
            session.statusMessage = ""
            banner = ""
        } else if !session.statusMessage.isEmpty {
            banner = session.statusMessage
        }
    }

    func handleBecameActive() async {
        await handleNetworkReady()
    }

    private func handleNetworkReady() async {
        await bootstrap()
        player.reloadRestoredSongIfNeeded()
        contentReloadID += 1
        await claimVIP(manual: false)
    }
}
