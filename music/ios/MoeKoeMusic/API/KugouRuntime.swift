import Foundation
import JavaScriptCore
import Security

final class KugouRuntime {
    static let shared = KugouRuntime()

    struct Result {
        var status: Int
        var json: [String: Any]
        var cookies: [String: String]
    }

    private let queue = DispatchQueue(label: "cn.chanbaihai.kugou-js")
    private let session: URLSession
    private var context: JSContext?

    private init() {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        config.waitsForConnectivity = true
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)
    }

    func ensureDevice(cookie: String) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let context = try KugouRuntime.shared.preparedContext()
                    guard let fn = context.objectForKeyedSubscript("__kugouEnsureDevice"), !fn.isUndefined else {
                        throw APIError.server("音乐服务初始化失败")
                    }
                    let value = fn.call(withArguments: [cookie])
                    if let exception = context.exception {
                        context.exception = nil
                        throw APIError.server(exception.toString() ?? "音乐服务初始化失败")
                    }
                    let json = value?.toString() ?? "{}"
                    continuation.resume(returning: Self.cookieDictionary(fromJSON: json))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    func invoke(path: String, query: [String: String], cookie: String) async throws -> Result {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                do {
                    let context = try KugouRuntime.shared.preparedContext()
                    guard let fn = context.objectForKeyedSubscript("__kugouInvoke"), !fn.isUndefined else {
                        throw APIError.server("音乐服务初始化失败")
                    }
                    let queryJSON = Self.jsonString(query)
                    let done: @convention(block) (JSValue, JSValue) -> Void = { error, result in
                        if !error.isNull && !error.isUndefined, let message = error.toString(), !message.isEmpty {
                            continuation.resume(throwing: APIError.server(message))
                            return
                        }
                        guard let text = result.toString(), let data = text.data(using: .utf8),
                              let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                            continuation.resume(throwing: APIError.badResponse)
                            return
                        }
                        continuation.resume(returning: Self.result(from: envelope))
                    }
                    fn.call(withArguments: [path, queryJSON, cookie, done])
                    if let exception = context.exception {
                        context.exception = nil
                        continuation.resume(throwing: APIError.server(exception.toString() ?? "请求失败"))
                    }
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private func preparedContext() throws -> JSContext {
        if let context { return context }
        guard let url = Bundle.main.url(forResource: "kugou-runtime", withExtension: "js"),
              let source = try? String(contentsOf: url, encoding: .utf8) else {
            throw APIError.server("音乐服务组件缺失")
        }
        guard let context = JSContext() else {
            throw APIError.server("音乐服务初始化失败")
        }
        context.exceptionHandler = { _, _ in }

        let randomBlock: @convention(block) (Int) -> [Int] = { count in
            let length = max(0, count)
            var bytes = [UInt8](repeating: 0, count: length)
            if length > 0 {
                _ = bytes.withUnsafeMutableBytes { buffer in
                    SecRandomCopyBytes(kSecRandomDefault, length, buffer.baseAddress!)
                }
            }
            return bytes.map(Int.init)
        }
        context.setObject(randomBlock, forKeyedSubscript: "__kugouRandomBytes" as NSString)

        let requestBlock: @convention(block) (String, JSValue) -> Void = { [weak self] payload, callback in
            KugouRuntime.shared.performNativeRequest(payload) { error, result in
                KugouRuntime.shared.queue.async {
                    if let error {
                        callback.call(withArguments: [error, NSNull()])
                    } else {
                        callback.call(withArguments: [NSNull(), result ?? ""])
                    }
                }
            }
        }
        context.setObject(requestBlock, forKeyedSubscript: "__kugouNativeRequest" as NSString)
        context.evaluateScript(source)
        if let exception = context.exception {
            context.exception = nil
            throw APIError.server(exception.toString() ?? "音乐服务初始化失败")
        }
        self.context = context
        return context
    }

    private func performNativeRequest(_ payloadJSON: String, completion: @escaping (String?, String?) -> Void) {
        guard let data = payloadJSON.data(using: .utf8),
              let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let urlString = payload["url"] as? String,
              let url = URL(string: urlString) else {
            completion("接口地址无效", nil)
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = (payload["method"] as? String) ?? "GET"
        if let headers = payload["headers"] as? [String: Any] {
            for (key, value) in headers {
                request.setValue(String(describing: value), forHTTPHeaderField: key)
            }
        }
        if let body = payload["body"] as? [String: Any], let kind = body["kind"] as? String {
            if kind == "text", let text = body["value"] as? String {
                request.httpBody = text.data(using: .utf8)
            } else if kind == "base64", let encoded = body["value"] as? String {
                request.httpBody = Data(base64Encoded: encoded)
            }
        }

        session.dataTask(with: request) { data, response, error in
            if let error {
                completion(error.localizedDescription, nil)
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion("服务器返回无法解析", nil)
                return
            }
            var headers: [String: Any] = [:]
            for (key, value) in http.allHeaderFields {
                headers[String(describing: key).lowercased()] = String(describing: value)
            }
            let cookies = Self.setCookieValues(from: http, url: url)
            if !cookies.isEmpty {
                headers["set-cookie"] = cookies
            }
            let envelope: [String: Any] = [
                "status": http.statusCode,
                "headers": headers,
                "dataBase64": (data ?? Data()).base64EncodedString(),
            ]
            guard let encoded = try? JSONSerialization.data(withJSONObject: envelope),
                  let text = String(data: encoded, encoding: .utf8) else {
                completion("服务器返回无法解析", nil)
                return
            }
            completion(nil, text)
        }.resume()
    }

    private static func result(from envelope: [String: Any]) -> Result {
        let status = envelope["status"] as? Int ?? 502
        let cookies = cookieDictionary(fromList: envelope["cookie"] as? [String] ?? [])
        if let body = envelope["body"] as? [String: Any] {
            return Result(status: status, json: body, cookies: cookies)
        }
        if let text = envelope["body"] as? String {
            if let data = text.data(using: .utf8),
               let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] {
                return Result(status: status, json: json, cookies: cookies)
            }
            return Result(status: status, json: ["data": text], cookies: cookies)
        }
        return Result(status: status, json: [:], cookies: cookies)
    }

    private static func cookieDictionary(fromJSON json: String) -> [String: String] {
        guard let data = json.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return [:]
        }
        var cookies: [String: String] = [:]
        for (key, value) in object {
            cookies[key] = String(describing: value)
        }
        return cookies
    }

    private static func cookieDictionary(fromList list: [String]) -> [String: String] {
        var cookies: [String: String] = [:]
        for item in list {
            let pair = item.split(separator: ";", maxSplits: 1, omittingEmptySubsequences: true).first.map(String.init) ?? item
            guard let index = pair.firstIndex(of: "=") else { continue }
            let name = String(pair[..<index]).trimmingCharacters(in: .whitespacesAndNewlines)
            let value = String(pair[pair.index(after: index)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { cookies[name] = value }
        }
        return cookies
    }

    private static func setCookieValues(from response: HTTPURLResponse, url: URL) -> [String] {
        var fields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            fields[String(describing: key)] = String(describing: value)
        }
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: url)
        if !cookies.isEmpty {
            return cookies.map { "\($0.name)=\($0.value)" }
        }
        let raw = fields.first { $0.key.lowercased() == "set-cookie" }?.value ?? ""
        if raw.isEmpty { return [] }
        return [raw]
    }

    private static func jsonString(_ object: [String: String]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }
}
