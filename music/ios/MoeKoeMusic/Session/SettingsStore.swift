import Combine
import SwiftUI

enum AudioQuality: String, CaseIterable, Identifiable {
    case standard = "128"
    case high = "320"
    case flac
    case hiRes = "high"
    case atmos = "viper_atmos"
    case clear = "viper_clear"
    case tape = "viper_tape"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .standard: return "标准"
        case .high: return "高品"
        case .flac: return "FLAC"
        case .hiRes: return "Hi-Res"
        case .atmos: return "全景声"
        case .clear: return "超清"
        case .tape: return "母带"
        }
    }

    var detail: String {
        switch self {
        case .standard: return "标准音质 · 128Kbps"
        case .high: return "高品音质 · 320Kbps"
        case .flac: return "FLAC 无损"
        case .hiRes: return "Hi-Res 无损"
        case .atmos: return "蝰蛇全景"
        case .clear: return "蝰蛇超清"
        case .tape: return "蝰蛇母带"
        }
    }

    static let levels = AudioQuality.allCases.map(\.rawValue)

    static func label(for value: String) -> String {
        AudioQuality(rawValue: value)?.label ?? value
    }

    static func fallbackChain(for quality: String) -> [String] {
        let normalized = levels.contains(quality) ? quality : AudioQuality.standard.rawValue
        let index = levels.firstIndex(of: normalized) ?? 0
        return Array(levels.prefix(index + 1).reversed())
    }
}

struct QualityOption: Identifiable, Hashable {
    var value: String
    var hash: String
    var label: String
    var id: String { value }
}

enum AppAppearance: String, CaseIterable, Identifiable {
    case auto, light, dark
    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

enum ThemeColor: String, CaseIterable, Identifiable {
    case pink, blue, green, orange
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pink: return "少女粉"
        case .blue: return "蓝"
        case .green: return "绿"
        case .orange: return "橙"
        }
    }
    var color: Color {
        switch self {
        case .pink: return Color(red: 0.93, green: 0.38, blue: 0.55)
        case .blue: return Color(red: 0.23, green: 0.51, blue: 0.96)
        case .green: return Color(red: 0.20, green: 0.68, blue: 0.45)
        case .orange: return Color(red: 0.96, green: 0.55, blue: 0.20)
        }
    }
}

enum StartupPage: String, CaseIterable, Identifiable {
    case home, discover, library
    var id: String { rawValue }
    var title: String {
        switch self {
        case .home: return "首页"
        case .discover: return "发现"
        case .library: return "资料库"
        }
    }
    var tabIndex: Int {
        switch self {
        case .home: return 0
        case .discover: return 1
        case .library: return 2
        }
    }
}

@MainActor
final class SettingsStore: ObservableObject {
    @Published var appearance: AppAppearance { didSet { save("appearance", appearance.rawValue) } }
    @Published var themeColor: ThemeColor { didSet { save("themeColor", themeColor.rawValue) } }
    @Published var quality: AudioQuality { didSet { save("quality", quality.rawValue) } }
    @Published var lyricsTranslation: Bool { didSet { save("lyricsTranslation", lyricsTranslation) } }
    @Published var startupPage: StartupPage { didSet { save("startupPage", startupPage.rawValue) } }
    @Published var searchRecommend: Bool { didSet { save("searchRecommend", searchRecommend) } }
    @Published var greetings: Bool { didSet { save("greetings", greetings) } }
    @Published var pauseOnRouteChange: Bool { didSet { save("pauseOnRouteChange", pauseOnRouteChange) } }

    private let defaults = UserDefaults.standard
    private let prefix = "hm.settings."

    init() {
        appearance = AppAppearance(rawValue: defaults.string(forKey: prefix + "appearance") ?? "") ?? .auto
        themeColor = ThemeColor(rawValue: defaults.string(forKey: prefix + "themeColor") ?? "") ?? .pink
        quality = AudioQuality(rawValue: defaults.string(forKey: prefix + "quality") ?? "") ?? .standard
        lyricsTranslation = defaults.object(forKey: prefix + "lyricsTranslation") as? Bool ?? true
        startupPage = StartupPage(rawValue: defaults.string(forKey: prefix + "startupPage") ?? "") ?? .home
        searchRecommend = defaults.object(forKey: prefix + "searchRecommend") as? Bool ?? false
        greetings = defaults.object(forKey: prefix + "greetings") as? Bool ?? true
        pauseOnRouteChange = defaults.object(forKey: prefix + "pauseOnRouteChange") as? Bool ?? false
    }

    var greetingText: String {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<11: return "早上好，来听首歌吧"
        case 11..<14: return "中午好，休息一下听首歌"
        case 14..<18: return "下午好，继续听歌"
        case 18..<23: return "晚上好，今晚想听什么"
        default: return "夜深了，轻声听一会儿"
        }
    }

    private func save(_ key: String, _ value: String) {
        defaults.set(value, forKey: prefix + key)
    }

    private func save(_ key: String, _ value: Bool) {
        defaults.set(value, forKey: prefix + key)
    }
}
