import Foundation

struct LoginAccount: Identifiable, Hashable {
    var userid: String
    var nickname: String
    var pic: String
    var grade: Int

    var id: String { userid }

    static func list(from json: [String: Any]) -> [LoginAccount] {
        let data = JSONValue.dictionary(json["data"])
        return JSONValue.array(data["info_list"]).compactMap { raw in
            let dict = JSONValue.dictionary(raw)
            let userid = JSONValue.firstString(dict, keys: ["userid", "userId", "uid"])
            guard !userid.isEmpty else { return nil }
            return LoginAccount(
                userid: userid,
                nickname: JSONValue.firstString(dict, keys: ["nickname", "username", "user_name"]),
                pic: CoverURL.make(JSONValue.firstString(dict, keys: ["pic", "avatar", "photo"])),
                grade: JSONValue.int(dict["p_grade"] ?? dict["grade"])
            )
        }
    }
}

enum APIError: LocalizedError {
    case invalidURL
    case badResponse
    case server(String)
    case unreachable
    case authRequired(String)
    case multipleAccounts([LoginAccount])

    var errorDescription: String? {
        switch self {
        case .invalidURL: return "接口地址无效"
        case .badResponse: return "服务器返回无法解析"
        case .server(let message): return message
        case .unreachable: return "无法连接音乐服务，请确认当前网络可访问 IPv6 后端"
        case .authRequired(let message): return message
        case .multipleAccounts: return "该手机绑定多个账号，请选择要登录的账号"
        }
    }

    static func failureMessage(from json: [String: Any], httpStatus: Int) -> String {
        if JSONValue.int(json["error_code"] ?? json["errcode"]) == 20028 || !JSONValue.string(json["ssaCode"]).isEmpty {
            return "需要完成安全验证后再试"
        }
        if let data = json["data"] as? String, !data.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return data
        }
        let nested = JSONValue.dictionary(json["data"])
        for key in ["errmsg", "error", "msg", "message", "error_msg"] {
            let value = JSONValue.string(nested[key]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        for key in ["error", "error_msg", "msg", "message"] {
            let value = JSONValue.string(json[key]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { return value }
        }
        let code = JSONValue.int(json["error_code"] ?? json["errcode"])
        if code != 0 { return "请求失败（\(code)）" }
        return "请求失败（\(httpStatus)）"
    }

    static func requiresLogin(_ json: [String: Any]) -> Bool {
        let code = JSONValue.int(json["error_code"] ?? json["errcode"])
        if code == 20017 || code == 20018 { return true }
        let message = failureMessage(from: json, httpStatus: 0)
        return message.contains("登录") || message.contains("登陆") || message.contains("鉴权")
    }

    static func isPrivilegeDenied(_ json: [String: Any]) -> Bool {
        JSONValue.int(json["status"]) == 2
    }
}

final class APIClient {
    static let shared = APIClient()
    static let baseURL = URL(string: "http://www.chanbaihai.cn:18766/api")!

    private let session: URLSession
    private let registrationGate = DeviceRegistrationGate()
    weak var sessionStore: SessionStore?

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        config.httpCookieStorage = HTTPCookieStorage.shared
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    func get(_ path: String, query: [String: String] = [:]) async throws -> [String: Any] {
        try await getPayload(path, query: query).json
    }

    /// 业务失败也会带回 JSON，例如签到接口用 HTTP 502 返回 error_code。
    func getJSON(_ path: String, query: [String: String] = [:]) async throws -> [String: Any] {
        var cleaned = path
        if !cleaned.hasPrefix("/") { cleaned = "/" + cleaned }
        guard var components = URLComponents(string: Self.baseURL.absoluteString + cleaned) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        await applyCredentials(to: &request)

        do {
            let (data, response) = try await session.data(for: request)
            guard response is HTTPURLResponse else { throw APIError.badResponse }
            return Self.jsonObject(from: data)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.unreachable
        }
    }

    func getPayload(_ path: String, query: [String: String] = [:]) async throws -> (json: [String: Any], cookies: [String: String]) {
        var cleaned = path
        if !cleaned.hasPrefix("/") { cleaned = "/" + cleaned }
        guard var components = URLComponents(string: Self.baseURL.absoluteString + cleaned) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        await applyCredentials(to: &request)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
            let json = Self.jsonObject(from: data)
            let cookies = Self.cookieValues(from: http, url: url)
            if !(200...299).contains(http.statusCode) {
                let accounts = LoginAccount.list(from: json)
                if !accounts.isEmpty {
                    throw APIError.multipleAccounts(accounts)
                }
                let message = APIError.failureMessage(from: json, httpStatus: http.statusCode)
                if APIError.requiresLogin(json) {
                    throw APIError.authRequired(message)
                }
                throw APIError.server(message)
            }
            return (json, cookies)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.unreachable
        }
    }

    func registerDeviceIfNeeded() async {
        let usable = await MainActor.run { sessionStore?.device?.isUsable == true }
        if usable { return }

        await registrationGate.run { [weak self] in
            await self?.performDeviceRegistration()
        }
    }

    private func performDeviceRegistration() async {
        var lastMessage = "设备注册失败，请稍后重试"
        for attempt in 0..<3 {
            let usable = await MainActor.run { sessionStore?.device?.isUsable == true }
            if usable { return }
            do {
                let timestamp = String(Int(Date().timeIntervalSince1970 * 1000) + attempt)
                let result = try await request("/register/dev", query: ["timestamp": timestamp])
                let data = JSONValue.dictionary(result.json["data"])
                let dfid = Self.validDeviceValue(JSONValue.firstString(data, keys: ["dfid"]))
                    ?? Self.validDeviceValue(result.cookies["dfid"] ?? "")
                guard let dfid else {
                    throw APIError.server(lastMessage)
                }
                let device = DeviceProfile(
                    dfid: dfid,
                    mid: Self.validDeviceValue(JSONValue.firstString(data, keys: ["mid"]))
                        ?? Self.validDeviceValue(result.cookies["KUGOU_API_MID"] ?? "")
                        ?? "",
                    guid: Self.validDeviceValue(JSONValue.firstString(data, keys: ["guid"]))
                        ?? Self.validDeviceValue(result.cookies["KUGOU_API_GUID"] ?? "")
                        ?? "",
                    serverDev: Self.validDeviceValue(JSONValue.firstString(data, keys: ["serverDev", "dev"]))
                        ?? Self.validDeviceValue(result.cookies["KUGOU_API_DEV"] ?? "")
                        ?? "",
                    mac: Self.validDeviceValue(JSONValue.firstString(data, keys: ["mac"]))
                        ?? Self.validDeviceValue(result.cookies["KUGOU_API_MAC"] ?? "")
                        ?? ""
                )
                await MainActor.run {
                    sessionStore?.saveDevice(device)
                    sessionStore?.statusMessage = ""
                }
                return
            } catch {
                lastMessage = error.localizedDescription
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                }
            }
        }
        let message = lastMessage
        await MainActor.run { sessionStore?.statusMessage = message }
    }

    private func request(_ path: String, query: [String: String] = [:]) async throws -> (json: [String: Any], cookies: [String: String]) {
        var cleaned = path
        if !cleaned.hasPrefix("/") { cleaned = "/" + cleaned }
        guard var components = URLComponents(string: Self.baseURL.absoluteString + cleaned) else {
            throw APIError.invalidURL
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = components.url else { throw APIError.invalidURL }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        await applyCredentials(to: &request)

        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else { throw APIError.badResponse }
            let json = Self.jsonObject(from: data)
            if !(200...299).contains(http.statusCode) {
                let message = APIError.failureMessage(from: json, httpStatus: http.statusCode)
                throw APIError.server(message)
            }
            return (json, Self.cookieValues(from: http, url: url))
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.unreachable
        }
    }

    private static func jsonObject(from data: Data) -> [String: Any] {
        if let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
            return json
        }
        guard var text = String(data: data, encoding: .utf8) else { return [:] }
        if let start = text.range(of: "<!--KG_TAG_RES_START-->") {
            text = String(text[start.upperBound...])
        }
        if let end = text.range(of: "<!--KG_TAG_RES_END-->") {
            text = String(text[..<end.lowerBound])
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let payload = trimmed.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: payload)) as? [String: Any] else {
            return [:]
        }
        return json
    }

    private static func cookieValues(from response: HTTPURLResponse, url: URL) -> [String: String] {
        var fields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            fields[String(describing: key)] = String(describing: value)
        }
        var values: [String: String] = [:]
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: fields, for: url) {
            values[cookie.name] = cookie.value
        }
        let raw = fields.first { $0.key.lowercased() == "set-cookie" }?.value ?? ""
        for name in ["dfid", "KUGOU_API_MID", "KUGOU_API_GUID", "KUGOU_API_DEV", "KUGOU_API_MAC", "token", "userid", "t1", "vip_token", "vip_type"] where values[name] == nil {
            guard let range = raw.range(of: "\(name)=") else { continue }
            let rest = raw[range.upperBound...]
            let value = rest.prefix { $0 != ";" && $0 != "," && $0 != "\n" }
            if !value.isEmpty { values[name] = String(value) }
        }
        return values
    }

    private func applyCredentials(to request: inout URLRequest) async {
        let headers = await MainActor.run { sessionStore?.credentialHeaders() }
        if let authorization = headers?.authorization {
            request.setValue(authorization, forHTTPHeaderField: "Authorization")
        }
        if let cookie = headers?.cookie {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
    }

    private static func validDeviceValue(_ raw: String) -> String? {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty || value == "undefined" || value == "null" { return nil }
        return value
    }
}

private actor DeviceRegistrationGate {
    private var inFlight: Task<Void, Never>?

    func run(_ work: @escaping @Sendable () async -> Void) async {
        if let inFlight {
            await inFlight.value
            return
        }
        let task = Task { await work() }
        inFlight = task
        await task.value
        inFlight = nil
    }
}

private extension DeviceProfile {
    var isUsable: Bool {
        !dfid.isEmpty && dfid != "undefined"
    }
}

enum MusicAPI {
    static func songs(from json: [String: Any], keys: [String] = ["song_list", "songs", "info", "lists", "list"]) -> [Song] {
        let data = json["data"]
        if let array = data as? [Any] {
            return array.compactMap(Song.parse)
        }
        let dict = JSONValue.dictionary(data)
        for key in keys {
            let array = JSONValue.array(dict[key])
            if !array.isEmpty { return array.compactMap(Song.parse) }
        }
        return JSONValue.array(json["data"]).compactMap(Song.parse)
    }

    static func playlists(from json: [String: Any]) -> [PlaylistSummary] {
        let data = JSONValue.dictionary(json["data"])
        let keys = ["special_list", "info", "plist", "list"]
        for key in keys {
            let array = JSONValue.array(data[key])
            if !array.isEmpty { return array.compactMap(PlaylistSummary.parse) }
        }
        return JSONValue.array(json["data"]).compactMap(PlaylistSummary.parse)
    }

    static func qualityOptions(hash: String) async -> [QualityOption] {
        guard let json = try? await APIClient.shared.get("/privilege/lite", query: ["hash": hash]) else { return [] }
        var variants: [[String: Any]] = []
        for item in JSONValue.array(json["data"]) {
            let dict = JSONValue.dictionary(item)
            variants.append(dict)
            for related in JSONValue.array(dict["relate_goods"]) {
                variants.append(JSONValue.dictionary(related))
            }
        }
        var seen = Set<String>()
        var options: [QualityOption] = []
        for variant in variants {
            let hash = JSONValue.string(variant["hash"])
            let quality = JSONValue.string(variant["quality"])
            if variant["level"] != nil, JSONValue.int(variant["level"]) == 0 { continue }
            guard !hash.isEmpty, AudioQuality.levels.contains(quality), !seen.contains(quality) else { continue }
            seen.insert(quality)
            options.append(QualityOption(value: quality, hash: hash, label: AudioQuality.label(for: quality)))
        }
        return options.sorted {
            (AudioQuality.levels.firstIndex(of: $0.value) ?? 0) > (AudioQuality.levels.firstIndex(of: $1.value) ?? 0)
        }
    }

    static func resolvePlayback(
        hash: String,
        preferredQuality: String,
        authenticated: Bool,
        cachedOptions: [QualityOption] = [],
        albumId: String = "",
        albumAudioId: String = ""
    ) async throws -> (url: URL, ext: String, quality: String, options: [QualityOption]) {
        if !authenticated {
            let resolved = try await requestSongURL(hash: hash, quality: nil, authenticated: false, albumId: albumId, albumAudioId: albumAudioId)
            return (resolved.url, resolved.ext, "", [])
        }

        var options = cachedOptions
        if options.isEmpty {
            options = await qualityOptions(hash: hash)
        }

        var candidates: [(hash: String, quality: String)] = []
        if options.isEmpty {
            candidates = AudioQuality.fallbackChain(for: preferredQuality).map { (hash, $0) }
        } else {
            let byQuality = Dictionary(uniqueKeysWithValues: options.map { ($0.value, $0) })
            candidates = AudioQuality.fallbackChain(for: preferredQuality).compactMap { quality in
                guard let option = byQuality[quality] else { return nil }
                return (option.hash, option.value)
            }
            if candidates.isEmpty {
                candidates = AudioQuality.fallbackChain(for: preferredQuality).map { (hash, $0) }
            }
        }

        var lastError: Error = APIError.server("这首歌暂时无法播放")
        var sawAuthFailure = false
        for candidate in candidates {
            do {
                let resolved = try await requestSongURL(
                    hash: candidate.hash,
                    quality: candidate.quality,
                    authenticated: true,
                    albumId: albumId,
                    albumAudioId: albumAudioId
                )
                if resolved.ext.lowercased() == "mp4" { continue }
                if resolved.preview {
                    lastError = APIError.server("这首歌暂时无法播放完整音频")
                    continue
                }
                return (resolved.url, resolved.ext, candidate.quality, options)
            } catch {
                lastError = error
                if case APIError.authRequired = error {
                    sawAuthFailure = true
                }
            }
        }
        if sawAuthFailure {
            throw APIError.authRequired("登录失效，请重新登录")
        }
        throw lastError
    }

    private static func requestSongURL(
        hash: String,
        quality: String?,
        authenticated: Bool,
        albumId: String = "",
        albumAudioId: String = ""
    ) async throws -> (url: URL, ext: String, preview: Bool) {
        var query = ["hash": hash]
        if authenticated {
            query["quality"] = quality ?? "128"
            query["ppage_id"] = "356753938"
        } else {
            query["free_part"] = "1"
        }
        if !albumId.isEmpty { query["album_id"] = albumId }
        if !albumAudioId.isEmpty { query["album_audio_id"] = albumAudioId }
        let json = try await APIClient.shared.get("/song/url", query: query)
        if json["status"] != nil, JSONValue.int(json["status"]) != 1 {
            let message = APIError.failureMessage(from: json, httpStatus: 200)
            if APIError.requiresLogin(json) {
                throw APIError.authRequired(message.contains("请求失败") ? "登录失效，请重新登录" : message)
            }
            if APIError.isPrivilegeDenied(json) {
                throw APIError.server("这首歌暂时无法播放")
            }
            throw APIError.server(message.contains("请求失败") ? "这首歌暂时无法播放" : message)
        }
        let urlString: String
        if let urls = json["url"] as? [String], let first = urls.first, !first.isEmpty {
            urlString = first
        } else if let single = json["url"] as? String, !single.isEmpty {
            urlString = single
        } else {
            let data = JSONValue.dictionary(json["data"])
            if let urls = data["url"] as? [String], let first = urls.first {
                urlString = first
            } else {
                urlString = JSONValue.string(data["url"])
            }
        }
        guard let url = URL(string: urlString), !urlString.isEmpty else {
            throw APIError.server("这首歌暂时无法播放")
        }
        let ext = JSONValue.firstString(json, keys: ["extName", "extname"])
        return (url, ext.isEmpty ? (url.pathExtension.isEmpty ? "mp3" : url.pathExtension) : ext, isPreviewClip(json, url: url))
    }

    private static func isPreviewClip(_ json: [String: Any], url: URL) -> Bool {
        if url.absoluteString.contains("/yp/p_") { return true }
        let offset = JSONValue.dictionary(json["hash_offset"])
        let endMs = JSONValue.int(offset["end_ms"])
        let songMs = JSONValue.int(json["timeLength"]) * 1000
        return endMs > 0 && (songMs == 0 || endMs + 1500 < songMs)
    }

    static func hotKeywords() async -> [String] {
        guard let json = try? await APIClient.shared.get("/search/hot") else { return [] }
        var keywords: [String] = []
        var seen = Set<String>()
        let data = JSONValue.dictionary(json["data"])
        let boards = JSONValue.array(data["list"]).isEmpty ? JSONValue.array(json["data"]) : JSONValue.array(data["list"])
        for board in boards {
            let dict = JSONValue.dictionary(board)
            let items = JSONValue.array(dict["keywords"]).isEmpty ? JSONValue.array(dict["list"]) : JSONValue.array(dict["keywords"])
            for item in items {
                let keyword: String
                if let text = item as? String {
                    keyword = text
                } else {
                    keyword = JSONValue.firstString(JSONValue.dictionary(item), keys: ["keyword", "Keyword", "name"])
                }
                let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, !seen.contains(trimmed) else { continue }
                seen.insert(trimmed)
                keywords.append(trimmed)
                if keywords.count >= 12 { return keywords }
            }
        }
        return keywords
    }

    static func coverImages(hash: String, albumId: String = "", albumAudioId: String = "") async -> [String] {
        var query = ["hash": hash, "count": "10"]
        if !albumId.isEmpty { query["album_id"] = albumId }
        if !albumAudioId.isEmpty { query["album_audio_id"] = albumAudioId }

        if let json = try? await APIClient.shared.get("/images", query: query) {
            let parsed = extractCoverImages(from: json)
            if !parsed.singers.isEmpty { return parsed.singers }
            if !parsed.albums.isEmpty { return parsed.albums }
        }

        var audioQuery = ["hash": hash, "count": "10"]
        if !albumAudioId.isEmpty { audioQuery["album_audio_id"] = albumAudioId }
        if let json = try? await APIClient.shared.get("/images/audio", query: audioQuery) {
            let parsed = extractCoverImages(from: json)
            if !parsed.singers.isEmpty { return parsed.singers }
            if !parsed.albums.isEmpty { return parsed.albums }
        }
        return []
    }

    private static func extractCoverImages(from json: [String: Any]) -> (singers: [String], albums: [String]) {
        var singerImages: [String] = []
        var albumImages: [String] = []
        var singerSeen = Set<String>()
        var albumSeen = Set<String>()
        collectCoverGroups(json["data"], singers: &singerImages, singerSeen: &singerSeen, albums: &albumImages, albumSeen: &albumSeen)
        if singerImages.isEmpty && albumImages.isEmpty {
            collectCoverGroups(json, singers: &singerImages, singerSeen: &singerSeen, albums: &albumImages, albumSeen: &albumSeen)
        }
        return (singerImages, albumImages)
    }

    private static func collectCoverGroups(
        _ raw: Any?,
        singers: inout [String],
        singerSeen: inout Set<String>,
        albums: inout [String],
        albumSeen: inout Set<String>
    ) {
        if let array = jsonArray(raw) {
            for item in array {
                if let nested = jsonArray(item) {
                    for author in nested {
                        appendPortraitImages(JSONValue.dictionary(author)["imgs"], into: &singers, seen: &singerSeen)
                    }
                } else {
                    collectCoverGroups(item, singers: &singers, singerSeen: &singerSeen, albums: &albums, albumSeen: &albumSeen)
                }
            }
            return
        }

        let dict = JSONValue.dictionary(raw)
        guard !dict.isEmpty else { return }
        if dict["data"] != nil, dict["author"] == nil, dict["album"] == nil, dict["imgs"] == nil {
            collectCoverGroups(dict["data"], singers: &singers, singerSeen: &singerSeen, albums: &albums, albumSeen: &albumSeen)
        }

        let authors = jsonArray(dict["author"]) ?? jsonArray(dict["authors"]) ?? []
        for author in authors {
            appendPortraitImages(JSONValue.dictionary(author)["imgs"], into: &singers, seen: &singerSeen)
        }
        let albumItems = jsonArray(dict["album"]) ?? jsonArray(dict["albums"]) ?? []
        for album in albumItems {
            let albumDict = JSONValue.dictionary(album)
            appendCoverURLs(albumDict["imgs"], into: &albums, seen: &albumSeen)
            if albums.isEmpty {
                appendCoverURLs(albumDict["sizable_cover"], into: &albums, seen: &albumSeen)
            }
        }
        if authors.isEmpty, dict["imgs"] != nil, dict["author_id"] != nil || dict["author_name"] != nil {
            appendPortraitImages(dict["imgs"], into: &singers, seen: &singerSeen)
        }
    }

    private static func appendPortraitImages(_ raw: Any?, into images: inout [String], seen: inout Set<String>) {
        let dict = JSONValue.dictionary(raw)
        if !dict.isEmpty, dict["sizable_portrait"] == nil, dict["sizable_cover"] == nil {
            var keys = ["4", "5", "3", "2"]
            for key in dict.keys where !keys.contains(key) {
                keys.append(key)
            }
            var visitedGroup = false
            for key in keys {
                guard let value = dict[key] else { continue }
                visitedGroup = true
                appendCoverURLs(value, into: &images, seen: &seen)
            }
            if visitedGroup { return }
        }
        appendCoverURLs(raw, into: &images, seen: &seen)
    }

    private static func appendCoverURLs(_ raw: Any?, into images: inout [String], seen: inout Set<String>) {
        if let array = jsonArray(raw) {
            for item in array { appendCoverURLs(item, into: &images, seen: &seen) }
            return
        }
        if let text = raw as? String {
            let url = normalizeCoverImageURL(text)
            if !url.isEmpty, !seen.contains(url) {
                seen.insert(url)
                images.append(url)
            }
            return
        }
        let dict = JSONValue.dictionary(raw)
        guard !dict.isEmpty else { return }
        let candidate = JSONValue.firstString(dict, keys: ["sizable_portrait", "sizable_cover", "url", "img", "cover", "portrait"])
        let url = normalizeCoverImageURL(candidate)
        if !url.isEmpty {
            if !seen.contains(url) {
                seen.insert(url)
                images.append(url)
            }
            return
        }
        for value in dict.values {
            appendCoverURLs(value, into: &images, seen: &seen)
        }
    }

    private static func jsonArray(_ raw: Any?) -> [Any]? {
        if let array = raw as? [Any] { return array }
        if let array = raw as? NSArray { return array.map { $0 } }
        return nil
    }

    private static func normalizeCoverImageURL(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("//") { value = "https:" + value }
        if value.hasPrefix("http://") {
            value = "https://" + value.dropFirst("http://".count)
        }
        guard value.hasPrefix("https://") else { return "" }
        return value.replacingOccurrences(of: "{size}", with: "1080")
    }

    static func lyrics(hash: String) async throws -> String {
        let search = try await APIClient.shared.get("/search/lyric", query: ["hash": hash])
        let candidates = JSONValue.array(search["candidates"])
        guard let first = candidates.first else { throw APIError.server("暂无歌词") }
        let candidate = JSONValue.dictionary(first)
        let id = JSONValue.string(candidate["id"])
        let accesskey = JSONValue.string(candidate["accesskey"])
        let lyric = try await APIClient.shared.get("/lyric", query: [
            "id": id,
            "accesskey": accesskey,
            "fmt": "krc",
            "decode": "true"
        ])
        let content = JSONValue.firstString(lyric, keys: ["decodeContent", "content"])
        if content.isEmpty { throw APIError.server("暂无歌词") }
        return content
    }

    static func claimDailyVIP() async -> VIPClaimResult {
        let day = todayKey()
        do {
            let json = try await APIClient.shared.getJSON("/youth/day/vip", query: ["receive_day": day])
            let code = JSONValue.int(json["error_code"] ?? json["errcode"])
            if JSONValue.int(json["status"]) == 1 {
                return VIPClaimResult(message: "签到成功，获得 1 天畅听 VIP", alreadyDone: false, canUpgrade: true)
            }
            if code == 131001 {
                return VIPClaimResult(message: "你今天已经签到过了", alreadyDone: true, canUpgrade: true)
            }
            if code == 20028 {
                return VIPClaimResult(message: "当前账号存在风控，请前往手机酷狗领取", alreadyDone: true, canUpgrade: false)
            }
            if code == 20017 || code == 20018 || code == 51002 {
                return VIPClaimResult(message: "登录失效，请重新登录后再领取", alreadyDone: false, canUpgrade: false)
            }
            let message = JSONValue.firstString(json, keys: ["error_msg", "errmsg", "msg", "message"])
            if !message.isEmpty {
                return VIPClaimResult(message: message, alreadyDone: false, canUpgrade: false)
            }
            return VIPClaimResult(message: code == 0 ? "签到失败，请稍后重试" : "签到失败（\(code)）", alreadyDone: false, canUpgrade: false)
        } catch {
            return VIPClaimResult(message: error.localizedDescription, alreadyDone: false, canUpgrade: false)
        }
    }

    static func upgradeDailyVIP(userid: String) async -> VIPClaimResult {
        do {
            let json = try await APIClient.shared.getJSON("/youth/day/vip/upgrade", query: ["userid": userid])
            let code = JSONValue.int(json["error_code"] ?? json["errcode"])
            if JSONValue.int(json["status"]) == 1 {
                return VIPClaimResult(message: "升级成功，获得 1 天概念版 VIP", alreadyDone: false, canUpgrade: false)
            }
            if code == 131001 {
                return VIPClaimResult(message: "你今天已经签到过了", alreadyDone: true, canUpgrade: false)
            }
            if code == 20028 {
                return VIPClaimResult(message: "当前账号存在风控，请前往手机酷狗领取", alreadyDone: true, canUpgrade: false)
            }
            let message = JSONValue.firstString(json, keys: ["error_msg", "errmsg", "msg", "message"])
            return VIPClaimResult(message: message.isEmpty ? "升级失败，一天仅限一次" : message, alreadyDone: true, canUpgrade: false)
        } catch {
            return VIPClaimResult(message: error.localizedDescription, alreadyDone: false, canUpgrade: false)
        }
    }

    static func refreshVIPStatus() async -> (nickname: String, pic: String, vip: (isVip: Bool, label: String)?)? {
        async let detailTask = APIClient.shared.getJSON("/user/detail")
        async let vipTask = APIClient.shared.getJSON("/user/vip/detail")
        let detail = try? await detailTask
        let vip = try? await vipTask
        guard detail != nil || vip != nil else { return nil }

        let data = JSONValue.dictionary(detail?["data"])
        let nickname = JSONValue.firstString(data, keys: ["nickname", "username"])
        let pic = CoverURL.make(JSONValue.firstString(data, keys: ["pic", "avatar"]))

        var vipState: (isVip: Bool, label: String)?
        if let vip, JSONValue.int(vip["status"]) == 1 {
            var isVip = false
            var vipLabel = ""
            let records = JSONValue.array(JSONValue.dictionary(vip["data"])["busi_vip"])
            for item in records {
                let record = JSONValue.dictionary(item)
                if JSONValue.int(record["is_vip"]) == 1 {
                    isVip = true
                    vipLabel = JSONValue.string(record["product_type"]).lowercased() == "svip" ? "SVIP" : "VIP"
                    break
                }
            }
            vipState = (isVip, isVip ? (vipLabel.isEmpty ? "VIP" : vipLabel) : "")
        }
        return (nickname, pic, vipState)
    }

    private static func todayKey() -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: Date())
    }
}

struct VIPClaimResult {
    var message: String
    var alreadyDone: Bool
    var canUpgrade: Bool
}
