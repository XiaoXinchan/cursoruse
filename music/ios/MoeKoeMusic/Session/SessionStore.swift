import Foundation
import Combine

@MainActor
final class SessionStore: ObservableObject {
    @Published var user: UserProfile?
    @Published var device: DeviceProfile?
    @Published var statusMessage: String = ""

    private let defaults = UserDefaults.standard
    private let userKey = "moe.native.user"
    private let deviceKey = "moe.native.device"
    private let webglKey = "moe.native.webgl"

    var isAuthenticated: Bool {
        !(user?.token.isEmpty ?? true) && !(user?.userid.isEmpty ?? true)
    }

    init() {
        if let data = defaults.data(forKey: userKey) {
            user = try? JSONDecoder().decode(UserProfile.self, from: data)
        }
        if let data = defaults.data(forKey: deviceKey) {
            device = try? JSONDecoder().decode(DeviceProfile.self, from: data)
        }
    }

    func saveUser(_ profile: UserProfile) {
        user = profile
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: userKey)
        }
    }

    func updateProfile(nickname: String? = nil, pic: String? = nil, isVip: Bool? = nil, vipLabel: String? = nil) {
        guard var current = user else { return }
        if let nickname, !nickname.isEmpty { current.nickname = nickname }
        if let pic, !pic.isEmpty { current.pic = pic }
        if let isVip { current.isVip = isVip }
        if let vipLabel { current.vipLabel = vipLabel }
        saveUser(current)
    }

    func saveDevice(_ profile: DeviceProfile) {
        device = profile
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: deviceKey)
        }
    }

    func logout() {
        user = nil
        defaults.removeObject(forKey: userKey)
        clearLoginCookies()
    }

    func authorizationHeader() -> String? {
        let parts = credentialParts()
        return parts.isEmpty ? nil : parts.joined(separator: ";")
    }

    func credentialHeaders() -> (authorization: String?, cookie: String?) {
        let parts = credentialParts()
        guard !parts.isEmpty else { return (nil, nil) }
        return (parts.joined(separator: ";"), parts.joined(separator: "; "))
    }

    func credentialCookie() -> String {
        credentialParts().joined(separator: "; ")
    }

    func mergeDeviceCookies(_ cookies: [String: String]) {
        let current = device ?? DeviceProfile(dfid: "", mid: "", guid: "", serverDev: "", mac: "")
        let next = DeviceProfile(
            dfid: Self.kept(cookies["dfid"], fallback: current.dfid),
            mid: Self.kept(cookies["KUGOU_API_MID"] ?? cookies["mid"], fallback: current.mid),
            guid: Self.kept(cookies["KUGOU_API_GUID"], fallback: current.guid),
            serverDev: Self.kept(cookies["KUGOU_API_DEV"], fallback: current.serverDev),
            mac: Self.kept(cookies["KUGOU_API_MAC"], fallback: current.mac)
        )
        if let webgl = cookies["KUGOU_API_WEBGL"], !webgl.isEmpty, webgl != "undefined" {
            defaults.set(webgl, forKey: webglKey)
        }
        if next != current {
            saveDevice(next)
        }
    }

    private func credentialParts() -> [String] {
        var parts: [String] = []
        if let user {
            if !user.token.isEmpty { parts.append("token=\(user.token)") }
            if !user.userid.isEmpty { parts.append("userid=\(user.userid)") }
            if !user.t1.isEmpty { parts.append("t1=\(user.t1)") }
            if !user.vipToken.isEmpty { parts.append("vip_token=\(user.vipToken)") }
            if !user.vipType.isEmpty { parts.append("vip_type=\(user.vipType)") }
        }
        if let device {
            if !device.dfid.isEmpty { parts.append("dfid=\(device.dfid)") }
            if !device.mid.isEmpty { parts.append("KUGOU_API_MID=\(device.mid)") }
            if !device.guid.isEmpty { parts.append("KUGOU_API_GUID=\(device.guid)") }
            if !device.serverDev.isEmpty { parts.append("KUGOU_API_DEV=\(device.serverDev)") }
            if !device.mac.isEmpty { parts.append("KUGOU_API_MAC=\(device.mac)") }
        }
        if let webgl = defaults.string(forKey: webglKey), !webgl.isEmpty {
            parts.append("KUGOU_API_WEBGL=\(webgl)")
        }
        return parts
    }

    private static func kept(_ raw: String?, fallback: String) -> String {
        let value = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value == "undefined" || value == "null" { return fallback }
        return value
    }

    private func clearLoginCookies() {
        let names: Set<String> = ["token", "userid", "t1", "vip_token", "vip_type"]
        for cookie in HTTPCookieStorage.shared.cookies ?? [] where names.contains(cookie.name) {
            HTTPCookieStorage.shared.deleteCookie(cookie)
        }
    }
}
