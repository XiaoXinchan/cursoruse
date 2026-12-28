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

    func saveDevice(_ profile: DeviceProfile) {
        device = profile
        if let data = try? JSONEncoder().encode(profile) {
            defaults.set(data, forKey: deviceKey)
        }
    }

    func logout() {
        user = nil
        defaults.removeObject(forKey: userKey)
    }

    func authorizationHeader() -> String? {
        var parts: [String] = []
        if let user {
            if !user.token.isEmpty { parts.append("token=\(user.token)") }
            if !user.userid.isEmpty { parts.append("userid=\(user.userid)") }
            if !user.t1.isEmpty { parts.append("t1=\(user.t1)") }
        }
        if let device {
            if !device.dfid.isEmpty { parts.append("dfid=\(device.dfid)") }
            if !device.mid.isEmpty { parts.append("KUGOU_API_MID=\(device.mid)") }
            if !device.guid.isEmpty { parts.append("KUGOU_API_GUID=\(device.guid)") }
            if !device.serverDev.isEmpty { parts.append("KUGOU_API_DEV=\(device.serverDev)") }
            if !device.mac.isEmpty { parts.append("KUGOU_API_MAC=\(device.mac)") }
        }
        return parts.isEmpty ? nil : parts.joined(separator: ";")
    }
}
