import Foundation
import Network

final class LocalHTTPServer {
    static let apiPrefix = "/__api"
    static let backendBaseURL = URL(string: "http://www.chanbaihai.cn:18766")!

    private let webRoot: URL
    private let queue = DispatchQueue(label: "cn.chanbaihai.moekoe.local-server")
    private var listener: NWListener?
    private(set) var port: UInt16 = 0

    init(webRoot: URL) {
        self.webRoot = webRoot
    }

    var origin: String {
        "http://127.0.0.1:\(port)"
    }

    func start() throws {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredInterfaceType = .loopback

        let listener = try NWListener(using: parameters, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }

        let started = DispatchSemaphore(value: 0)
        var startError: Error?
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                started.signal()
            case .failed(let error):
                startError = error
                started.signal()
            default:
                break
            }
        }
        listener.start(queue: queue)
        started.wait()
        if let startError {
            throw startError
        }
        guard let actualPort = listener.port?.rawValue, actualPort > 0 else {
            throw NSError(domain: "LocalHTTPServer", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "本地服务未能绑定端口"
            ])
        }
        self.listener = listener
        self.port = actualPort
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(on: connection, buffer: Data())
    }

    private func receive(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if error != nil {
                connection.cancel()
                return
            }
            var next = buffer
            if let data {
                next.append(data)
            }
            if let request = HTTPRequest.parse(next) {
                self.respond(to: request, on: connection)
                return
            }
            if isComplete || next.count > 16 * 1024 * 1024 {
                connection.cancel()
                return
            }
            self.receive(on: connection, buffer: next)
        }
    }

    private func respond(to request: HTTPRequest, on connection: NWConnection) {
        if request.method == "OPTIONS" {
            send(HTTPResponse(status: 204, headers: corsHeaders(for: request), body: Data()), on: connection)
            return
        }

        let path = request.path
        if path == Self.apiPrefix || path.hasPrefix(Self.apiPrefix + "/") {
            proxy(request, on: connection)
            return
        }

        serveStatic(request, on: connection)
    }

    private func serveStatic(_ request: HTTPRequest, on connection: NWConnection) {
        let relative = sanitizedRelativePath(request.path)
        var fileURL = webRoot.appendingPathComponent(relative)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDirectory), isDirectory.boolValue {
            fileURL.appendPathComponent("index.html")
        }

        if !FileManager.default.fileExists(atPath: fileURL.path) {
            let fallback = webRoot.appendingPathComponent("index.html")
            if request.method == "GET", FileManager.default.fileExists(atPath: fallback.path), !relative.contains(".") {
                fileURL = fallback
            } else {
                send(HTTPResponse(status: 404, headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data("Not Found".utf8)), on: connection)
                return
            }
        }

        do {
            var data = try Data(contentsOf: fileURL)
            var headers = [
                "Content-Type": mimeType(for: fileURL),
                "Cache-Control": "no-cache"
            ]
            if fileURL.lastPathComponent == "index.html" {
                data = injectBootstrap(into: data)
                headers["Content-Type"] = "text/html; charset=utf-8"
            }
            if request.method == "HEAD" {
                send(HTTPResponse(status: 200, headers: headers, body: data, includeBody: false), on: connection)
                return
            }
            send(HTTPResponse(status: 200, headers: headers, body: data), on: connection)
        } catch {
            send(HTTPResponse(status: 500, headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data("Read error".utf8)), on: connection)
        }
    }

    private func proxy(_ request: HTTPRequest, on connection: NWConnection) {
        var backendPath = String(request.path.dropFirst(Self.apiPrefix.count))
        if backendPath.isEmpty {
            backendPath = "/"
        }
        var components = URLComponents(url: Self.backendBaseURL, resolvingAgainstBaseURL: false)!
        components.path = backendPath
        components.query = request.query

        guard let url = components.url else {
            send(HTTPResponse(status: 400, headers: ["Content-Type": "text/plain; charset=utf-8"], body: Data("Bad API path".utf8)), on: connection)
            return
        }

        var urlRequest = URLRequest(url: url, timeoutInterval: 30)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body.isEmpty ? nil : request.body
        urlRequest.httpShouldHandleCookies = false

        let skipped = Set(["host", "connection", "content-length", "accept-encoding", "origin", "referer"])
        for (name, value) in request.headers where !skipped.contains(name.lowercased()) {
            urlRequest.setValue(value, forHTTPHeaderField: name)
        }
        urlRequest.setValue("www.chanbaihai.cn:18766", forHTTPHeaderField: "Host")

        let task = URLSession.shared.dataTask(with: urlRequest) { [weak self] data, response, error in
            guard let self else { return }
            self.queue.async {
                if let error {
                    let message = "后端请求失败: \(error.localizedDescription)"
                    self.send(HTTPResponse(status: 502, headers: [
                        "Content-Type": "text/plain; charset=utf-8"
                    ], body: Data(message.utf8)), on: connection)
                    return
                }
                let http = response as? HTTPURLResponse
                var headers: [String: String] = [:]
                http?.allHeaderFields.forEach { key, value in
                    guard let name = key as? String else { return }
                    let lower = name.lowercased()
                    if ["transfer-encoding", "connection", "content-encoding", "content-length"].contains(lower) {
                        return
                    }
                    headers[name] = String(describing: value)
                }
                self.send(HTTPResponse(status: http?.statusCode ?? 502, headers: headers, body: data ?? Data()), on: connection)
            }
        }
        task.resume()
    }

    private func injectBootstrap(into data: Data) -> Data {
        guard var html = String(data: data, encoding: .utf8) else { return data }
        let apiBase = origin + Self.apiPrefix
        let script = """
        <script>
        (function () {
          try {
            var settings = {};
            try { settings = JSON.parse(localStorage.getItem('settings') || '{}') || {}; } catch (e) {}
            settings.apiBaseUrlMode = 'custom';
            settings.apiBaseUrl = '\(apiBase)';
            localStorage.setItem('settings', JSON.stringify(settings));
          } catch (e) {}
          if (navigator.serviceWorker) {
            navigator.serviceWorker.getRegistrations().then(function (regs) {
              regs.forEach(function (reg) { reg.unregister(); });
            }).catch(function () {});
          }
        })();
        </script>
        """
        let style = """
        <style>
          header.app-header, header {
            padding-top: calc(15px + env(safe-area-inset-top, 0px)) !important;
          }
          @media (max-width: 768px) {
            :root {
              --header-offset-mobile: calc(56px + env(safe-area-inset-top, 0px));
              --safe-top: env(safe-area-inset-top, 0px);
              --safe-bottom: env(safe-area-inset-bottom, 0px);
            }
          }
        </style>
        """
        if let range = html.range(of: "<head>", options: .caseInsensitive) {
            html.insert(contentsOf: "\n\(script)\n\(style)\n", at: range.upperBound)
        } else {
            html = script + style + html
        }
        return Data(html.utf8)
    }

    private func sanitizedRelativePath(_ path: String) -> String {
        let decoded = path.removingPercentEncoding ?? path
        let trimmed = decoded.split(separator: "?").first.map(String.init) ?? decoded
        let parts = trimmed.split(separator: "/").filter { $0 != "." && $0 != ".." && !$0.isEmpty }
        if parts.isEmpty {
            return "index.html"
        }
        return parts.joined(separator: "/")
    }

    private func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "webmanifest": return "application/json; charset=utf-8"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "svg": return "image/svg+xml"
        case "webp": return "image/webp"
        case "ico": return "image/x-icon"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        case "ttf": return "font/ttf"
        case "mp3": return "audio/mpeg"
        case "mp4": return "video/mp4"
        case "wasm": return "application/wasm"
        case "map": return "application/json"
        default: return "application/octet-stream"
        }
    }

    private func corsHeaders(for request: HTTPRequest) -> [String: String] {
        [
            "Access-Control-Allow-Origin": request.headers["Origin"] ?? "*",
            "Access-Control-Allow-Methods": "GET,POST,PUT,PATCH,DELETE,OPTIONS",
            "Access-Control-Allow-Headers": request.headers["Access-Control-Request-Headers"] ?? "*",
            "Access-Control-Allow-Credentials": "true"
        ]
    }

    private func send(_ response: HTTPResponse, on connection: NWConnection) {
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}

private struct HTTPRequest {
    let method: String
    let path: String
    let query: String?
    let headers: [String: String]
    let body: Data

    static func parse(_ data: Data) -> HTTPRequest? {
        guard let headerRange = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let headerData = data.subdata(in: data.startIndex..<headerRange.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = headerText.split(separator: "\r\n", omittingEmptySubsequences: false)
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let idx = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<idx]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
            headers[name] = value
        }

        let contentLength = Int(headers.first { $0.key.lowercased() == "content-length" }?.value ?? "0") ?? 0
        let bodyStart = headerRange.upperBound
        let available = data.count - bodyStart
        if available < contentLength {
            return nil
        }
        let body = data.subdata(in: bodyStart..<(bodyStart + contentLength))
        let rawTarget = String(parts[1])
        let split = rawTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(split.first ?? "/")
        let query = split.count > 1 ? String(split[1]) : nil
        return HTTPRequest(method: String(parts[0]).uppercased(), path: path.isEmpty ? "/" : path, query: query, headers: headers, body: body)
    }
}

private struct HTTPResponse {
    let status: Int
    let headers: [String: String]
    let body: Data
    var includeBody: Bool = true

    func serialized() -> Data {
        var headerLines = ["HTTP/1.1 \(status) \(reasonPhrase(status))"]
        var merged = headers
        merged["Content-Length"] = "\(body.count)"
        merged["Connection"] = "close"
        for (name, value) in merged {
            headerLines.append("\(name): \(value)")
        }
        var data = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if includeBody {
            data.append(body)
        }
        return data
    }

    private func reasonPhrase(_ status: Int) -> String {
        switch status {
        case 200: return "OK"
        case 204: return "No Content"
        case 400: return "Bad Request"
        case 404: return "Not Found"
        case 500: return "Internal Server Error"
        case 502: return "Bad Gateway"
        default: return "OK"
        }
    }
}
