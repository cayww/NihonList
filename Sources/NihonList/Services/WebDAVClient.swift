import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

/// WebDAV 同步错误；errorDescription 直接作为设置页提示。
enum WebDAVError: LocalizedError, Equatable {
    case invalidConfiguration(String)
    case unauthorized
    case forbidden
    case notFound
    case preconditionFailed
    case conflict
    case rateLimited
    case server(Int)
    case badResponse(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let message):
            return message
        case .unauthorized:
            return "WebDAV 认证失败，请检查用户名与应用密码。"
        case .forbidden:
            return "WebDAV 拒绝访问，请检查账号权限或目录是否可写。"
        case .notFound:
            return "找不到 WebDAV 远端目录，请检查服务器地址。"
        case .preconditionFailed:
            return "远端同步文件版本冲突，请稍后重试。"
        case .conflict:
            return "WebDAV 远端目录不存在或上级目录不可用，请先在网盘中创建该文件夹。"
        case .rateLimited:
            return "WebDAV 请求过于频繁，请稍后再试。"
        case .server(let code):
            return "WebDAV 服务器错误（HTTP \(code)），请稍后再试。"
        case .badResponse(let message):
            return "WebDAV 响应异常：\(message)"
        case .network(let message):
            return message
        }
    }
}

/// WebDAV 同步目录配置：用户选择的远端根目录 + 用户名；应用密码单独存钥匙串。
struct WebDAVConfig: Codable, Equatable, Sendable {
    /// 规范化后的根地址：带 scheme、无末尾斜杠、路径逐段百分号编码。
    let baseURLString: String
    let username: String

    init?(url: String, username: String) {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.contains(":") else { return nil }
        guard let normalized = try? WebDAVConfig.normalizedURL(from: url) else { return nil }
        self.baseURLString = normalized
        self.username = trimmedUser
    }

    private init(normalizedURL: String, username: String) {
        self.baseURLString = normalizedURL
        self.username = username
    }

    var url: URL {
        if let url = URL(string: baseURLString) { return url }
        // baseURLString 已由 normalizedURL 校验，正常不会走到此处；返回空文件 URL 避免强制解包。
        return URL(fileURLWithPath: "/")
    }

    /// 是否可沿用已保存的应用密码：同主机同账号，同源修改路径允许；
    /// 允许 HTTP→HTTPS 升级（含端口变化），但禁止 HTTPS→HTTP 降级和同协议换端口。
    func canReusePassword(for candidate: WebDAVConfig) -> Bool {
        guard username == candidate.username,
              let storedHost = url.host?.lowercased(),
              let candidateHost = candidate.url.host?.lowercased(),
              storedHost == candidateHost else {
            return false
        }
        let storedScheme = url.scheme?.lowercased() ?? ""
        let candidateScheme = candidate.url.scheme?.lowercased() ?? ""
        if storedScheme == "https", candidateScheme == "http" {
            return false
        }
        if storedScheme == "http", candidateScheme == "https" {
            return true
        }
        let storedPort = url.port ?? (storedScheme == "https" ? 443 : 80)
        let candidatePort = candidate.url.port ?? (candidateScheme == "https" ? 443 : 80)
        return storedScheme == candidateScheme && storedPort == candidatePort
    }

    /// 设置页展示用：协议 + 主机 + 路径（不含账号）。
    var displayName: String {
        let u = url
        let scheme = u.scheme?.lowercased() ?? ""
        let host = u.host ?? baseURLString
        let path = u.path
        let hostPath = path.isEmpty || path == "/" ? host : host + path
        return scheme.isEmpty ? hostPath : "\(scheme)://\(hostPath)"
    }

    static func make(url: String, username: String) throws -> WebDAVConfig {
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.contains(":") else {
            throw WebDAVError.invalidConfiguration("WebDAV 用户名不能包含冒号。")
        }
        let normalized = try normalizedURL(from: url)
        return WebDAVConfig(normalizedURL: normalized, username: trimmedUser)
    }

    /// 规范化用户输入的地址：缺协议补 https；去掉末尾斜杠、查询与片段；允许 http / https。
    static func normalizedURL(from raw: String) throws -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            throw WebDAVError.invalidConfiguration("请填写 WebDAV 服务器地址。")
        }
        if !text.contains("://") {
            text = "https://" + text
        }
        guard var comps = URLComponents(string: text),
              let scheme = comps.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = comps.host,
              !host.isEmpty,
              comps.user == nil,
              comps.password == nil,
              comps.query == nil,
              comps.fragment == nil else {
            throw WebDAVError.invalidConfiguration("WebDAV 地址无效，请填写完整地址（如 https://dav.jianguoyun.com/dav/NihonList）。")
        }
        let segments = comps.path
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { encodePathSegment(String($0).removingPercentEncoding ?? String($0)) }
        comps.percentEncodedPath = segments.isEmpty ? "" : "/" + segments.joined(separator: "/")
        comps.query = nil
        comps.fragment = nil
        guard let url = comps.url else {
            throw WebDAVError.invalidConfiguration("WebDAV 地址无效，请填写完整地址（如 https://dav.jianguoyun.com/dav/NihonList）。")
        }
        return url.absoluteString
    }

    /// 仅允许 ASCII 非保留字符，避免把中文目录名/空格原样塞进 URL。
    static func encodePathSegment(_ segment: String) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return segment.addingPercentEncoding(withAllowedCharacters: allowed) ?? segment
    }

}

/// PROPFIND 返回的单个目录项。
struct WebDAVItem: Equatable, Sendable {
    let name: String
    let isDirectory: Bool
    let etag: String?
    let contentLength: Int?
}

/// 拒绝自动跟随重定向：由 WebDAVClient 校验同源/不降级后再手动跟随，避免把 Basic 凭据带往其它主机。
final class WebDAVNoRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

/// 极简 WebDAV 客户端：PROPFIND / GET / PUT / MKCOL，Basic 认证，串行请求由调用方保证。
struct WebDAVClient: Sendable {
    let config: WebDAVConfig
    let password: String
    private let session: URLSession

    private static let sharedDelegate = WebDAVNoRedirectDelegate()
    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 45
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.urlCache = nil
        cfg.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: cfg, delegate: WebDAVClient.sharedDelegate, delegateQueue: nil)
    }()

    init(config: WebDAVConfig, password: String, session: URLSession? = nil) {
        self.config = config
        self.password = password
        self.session = session ?? WebDAVClient.sharedSession
    }

    // MARK: - URLs

    func url(for relativePath: String) -> URL {
        let base = config.baseURLString
        guard !relativePath.isEmpty else { return config.url }
        let encoded = relativePath
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { WebDAVConfig.encodePathSegment(String($0)) }
            .joined(separator: "/")
        return URL(string: base + "/" + encoded) ?? config.url
    }

    // MARK: - WebDAV methods

    /// 列目录（Depth=1 时含目录自身，解析时已去掉）。
    func propfind(relativePath: String, depth: Int = 1) async throws -> [WebDAVItem] {
        var request = makeRequest("PROPFIND", relativePath)
        request.setValue(String(depth), forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        let body = """
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getetag/><d:getcontentlength/></d:prop></d:propfind>
        """
        request.httpBody = Data(body.utf8)
        let (data, response) = try await send(request)
        switch response.statusCode {
        case 207, 200:
            let base = request.url ?? url(for: relativePath)
            return try WebDAVMultistatusParser.parse(data: data, baseURL: base)
        default:
            throw Self.statusError(response.statusCode)
        }
    }

    func get(relativePath: String) async throws -> (data: Data, etag: String?) {
        let request = makeRequest("GET", relativePath)
        let (data, response) = try await send(request)
        guard response.statusCode == 200 else {
            throw Self.statusError(response.statusCode)
        }
        return (data, Self.etag(from: response))
    }

    /// 条件写入：ifNoneMatch 仅在远端文件不存在时使用（`*`），ifMatch 携带上次已知 ETag 防止覆盖他人修改。
    func put(relativePath: String, data: Data, ifMatch: String? = nil, ifNoneMatch: String? = nil) async throws -> String? {
        var request = makeRequest("PUT", relativePath)
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        if let ifMatch {
            request.setValue(ifMatch, forHTTPHeaderField: "If-Match")
        }
        if let ifNoneMatch {
            request.setValue(ifNoneMatch, forHTTPHeaderField: "If-None-Match")
        }
        request.httpBody = data
        let (_, response) = try await send(request)
        switch response.statusCode {
        case 200, 201, 204:
            return Self.etag(from: response)
        default:
            throw Self.statusError(response.statusCode)
        }
    }

    /// 创建集合；已存在（405）按成功处理，便于重复调用。
    func mkcol(relativePath: String) async throws {
        let request = makeRequest("MKCOL", relativePath)
        let (_, response) = try await send(request)
        switch response.statusCode {
        case 200, 201, 204, 405:
            return
        default:
            throw Self.statusError(response.statusCode)
        }
    }

    // MARK: - Request plumbing

    private func makeRequest(_ method: String, _ relativePath: String) -> URLRequest {
        var request = URLRequest(url: url(for: relativePath))
        request.httpMethod = method
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("NihonList", forHTTPHeaderField: "User-Agent")
        if !config.username.isEmpty || !password.isEmpty {
            let token = Data("\(config.username):\(password)".utf8).base64EncodedString()
            request.setValue("Basic \(token)", forHTTPHeaderField: "Authorization")
        }
        return request
    }

    private static func etag(from response: HTTPURLResponse) -> String? {
        let value = response.value(forHTTPHeaderField: "ETag")?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    private static func statusError(_ code: Int) -> WebDAVError {
        switch code {
        case 401: return .unauthorized
        case 403: return .forbidden
        case 404: return .notFound
        case 409: return .conflict
        case 412: return .preconditionFailed
        case 429: return .rateLimited
        default: return .server(code)
        }
    }

    /// 归一化 origin（scheme + host + 有效端口），用于重定向时判断是否同源。
    private static func origin(of url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased(), !host.isEmpty else {
            return nil
        }
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        return "\(scheme)://\(host):\(port)"
    }

    private func send(_ request: URLRequest, redirectsLeft: Int = 3) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await perform(request)
        if (300..<400).contains(response.statusCode),
           let location = response.value(forHTTPHeaderField: "Location"),
           let from = request.url,
           let target = URL(string: location, relativeTo: from)?.absoluteURL {
            guard redirectsLeft > 0 else {
                throw WebDAVError.badResponse("重定向次数过多")
            }
            // 同源校验必须比较 scheme + host + 端口：仅比 host 会把 Basic 凭据带给同主机的其它服务端口。
            let sameOrigin = Self.origin(of: from) != nil && Self.origin(of: from) == Self.origin(of: target)
            let downgrade = from.scheme?.lowercased() == "https" && target.scheme?.lowercased() == "http"
            guard sameOrigin, !downgrade else {
                throw WebDAVError.badResponse("服务器要求跳转到其它地址或降级到 HTTP，已拒绝以保护账号密码")
            }
            var next = request
            next.url = target
            return try await send(next, redirectsLeft: redirectsLeft - 1)
        }
        return (data, response)
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        do {
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw WebDAVError.badResponse("非 HTTP 响应")
            }
            return (data, http)
        } catch let error as WebDAVError {
            throw error
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
                 .cannotConnectToHost, .timedOut, .secureConnectionFailed:
                throw WebDAVError.network("网络不可用或连接超时，请稍后重试。")
            default:
                throw WebDAVError.network("无法连接 WebDAV 服务器：\(error.localizedDescription)")
            }
        } catch {
            throw WebDAVError.network("无法连接 WebDAV 服务器：\(error.localizedDescription)")
        }
    }
}

/// 解析 WebDAV `<multistatus>`：按本地名匹配，兼容不同命名空间前缀（D:/d:/lp1: 等）。
enum WebDAVMultistatusParser {
    static func parse(data: Data, baseURL: URL) throws -> [WebDAVItem] {
        guard !data.isEmpty else {
            throw WebDAVError.badResponse("目录列表为空")
        }
        let delegate = Delegate(baseURL: baseURL)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        guard parser.parse() else {
            throw WebDAVError.badResponse("无法解析目录列表")
        }
        return delegate.items
    }

    /// 兼容未开启命名空间处理时 elementName 自带前缀（如 `D:response`）的情况。
    private static func localName(_ elementName: String) -> String {
        let lowered = elementName.lowercased()
        guard let colon = lowered.lastIndex(of: ":") else { return lowered }
        return String(lowered[lowered.index(after: colon)...])
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        struct RawResponse {
            var href: String?
            var isCollection = false
            var etag: String?
            var contentLength: Int?
            /// 至少有一个 2xx 的 propstat；部分服务器会为缺失属性附带 404 propstat，不能让它覆盖成功状态。
            var hasAcceptedPropstat = false
            var sawPropstat = false
        }

        let baseURL: URL
        let basePath: String
        var items: [WebDAVItem] = []
        private var current: RawResponse?
        private var text = ""
        private var propstatStatus: Int?
        private var insideResponse = false

        init(baseURL: URL) {
            self.baseURL = baseURL
            var path = baseURL.path
            while path.count > 1, path.hasSuffix("/") { path.removeLast() }
            self.basePath = path
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let name = WebDAVMultistatusParser.localName(elementName)
            switch name {
            case "response":
                insideResponse = true
                current = RawResponse()
                text = ""
                propstatStatus = nil
            case "propstat":
                text = ""
                propstatStatus = nil
            case "collection":
                if insideResponse { current?.isCollection = true }
            case "href", "getetag", "getcontentlength", "status":
                text = ""
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if insideResponse { text += string }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let name = WebDAVMultistatusParser.localName(elementName)
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch name {
            case "href":
                if insideResponse, current?.href == nil { current?.href = trimmed }
                text = ""
            case "getetag":
                if insideResponse, !trimmed.isEmpty { current?.etag = trimmed }
                text = ""
            case "getcontentlength":
                if insideResponse, !trimmed.isEmpty { current?.contentLength = Int(trimmed) }
                text = ""
            case "status":
                if insideResponse, let range = trimmed.range(of: " ") {
                    let codeText = trimmed[range.upperBound...].prefix(3)
                    propstatStatus = Int(codeText)
                }
                text = ""
            case "propstat":
                if insideResponse {
                    current?.sawPropstat = true
                    if let code = propstatStatus, (200..<300).contains(code) {
                        current?.hasAcceptedPropstat = true
                    }
                }
                propstatStatus = nil
                text = ""
            case "response":
                if let response = current { append(response) }
                current = nil
                insideResponse = false
                propstatStatus = nil
                text = ""
            default:
                text = ""
            }
        }

        private func append(_ response: RawResponse) {
            if response.sawPropstat, !response.hasAcceptedPropstat { return }
            guard let href = response.href, !href.isEmpty else { return }
            let baseDir = baseURL.absoluteString.hasSuffix("/")
                ? baseURL
                : (URL(string: baseURL.absoluteString + "/") ?? baseURL)
            guard let resolved = URL(string: href, relativeTo: baseDir)?.absoluteURL else { return }
            var itemPath = resolved.path
            while itemPath.count > 1, itemPath.hasSuffix("/") { itemPath.removeLast() }
            guard !itemPath.isEmpty, itemPath != basePath else { return }
            let name = (itemPath as NSString).lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else { return }
            items.append(WebDAVItem(name: name, isDirectory: response.isCollection, etag: response.etag, contentLength: response.contentLength))
        }
    }
}
