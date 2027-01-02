import XCTest
@testable import NihonList

final class WebDAVClientTests: XCTestCase {
    private var cacheDirectory: URL!

    override func setUpWithError() throws {
        cacheDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("WebDAVClientTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        WebDAVStubURLProtocol.reset()
        if let cacheDirectory {
            try? FileManager.default.removeItem(at: cacheDirectory)
        }
        cacheDirectory = nil
    }

    // MARK: - 地址规范化与安全校验

    func testNormalizeURLAddsHTTPSAndTrimsTrailingSlash() throws {
        XCTAssertEqual(
            try WebDAVConfig.normalizedURL(from: "  dav.jianguoyun.com/dav/NihonList/  "),
            "https://dav.jianguoyun.com/dav/NihonList"
        )
    }

    func testNormalizeURLPercentEncodesChineseAndSpaces() throws {
        XCTAssertEqual(
            try WebDAVConfig.normalizedURL(from: "https://example.com/dav/学习 笔记/"),
            "https://example.com/dav/%E5%AD%A6%E4%B9%A0%20%E7%AC%94%E8%AE%B0"
        )
    }

    func testPublicAndPrivateHTTPBothAllowed() {
        XCTAssertEqual(
            try WebDAVConfig.normalizedURL(from: "http://dav.example.com:53317/NihonList"),
            "http://dav.example.com:53317/NihonList"
        )
        XCTAssertNoThrow(try WebDAVConfig.normalizedURL(from: "http://dav.jianguoyun.com/dav"))
        XCTAssertNoThrow(try WebDAVConfig.normalizedURL(from: "http://192.168.1.10:5005/dav"))
        XCTAssertNoThrow(try WebDAVConfig.normalizedURL(from: "http://10.0.0.5:8080/dav"))
        XCTAssertNoThrow(try WebDAVConfig.normalizedURL(from: "http://localhost:8080/dav"))
        XCTAssertNoThrow(try WebDAVConfig.normalizedURL(from: "http://nas.local/dav"))
        XCTAssertNoThrow(try WebDAVConfig.normalizedURL(from: "https://dav.example.org/dav"))
    }

    func testRejectsInlineCredentialsAndColonUsername() {
        XCTAssertNil(WebDAVConfig(url: "https://user:pw@example.com/dav", username: "u"))
        XCTAssertNil(WebDAVConfig(url: "https://example.com/dav", username: "a:b"))
        XCTAssertNil(WebDAVConfig(url: "   ", username: "u"))
        XCTAssertNil(WebDAVConfig(url: "ftp://example.com/dav", username: "u"))
    }

    func testCanReusePasswordRejectsDowngradeAndPortChange() throws {
        let stored = try WebDAVConfig.make(url: "https://dav.example.com:8443/dav", username: "u")
        XCTAssertTrue(try stored.canReusePassword(for: WebDAVConfig.make(url: "https://dav.example.com:8443/dav/other", username: "u")))
        XCTAssertFalse(try stored.canReusePassword(for: WebDAVConfig.make(url: "http://dav.example.com:8443/dav", username: "u")))
        XCTAssertFalse(try stored.canReusePassword(for: WebDAVConfig.make(url: "https://dav.example.com:9443/dav", username: "u")))
        XCTAssertFalse(try stored.canReusePassword(for: WebDAVConfig.make(url: "https://dav.example.com:8443/dav", username: "other")))

        let httpStored = try WebDAVConfig.make(url: "http://192.168.1.10:8080/dav", username: "u")
        XCTAssertTrue(try httpStored.canReusePassword(for: WebDAVConfig.make(url: "https://192.168.1.10:8443/dav", username: "u")))
        XCTAssertFalse(try httpStored.canReusePassword(for: WebDAVConfig.make(url: "http://192.168.1.10:9090/dav", username: "u")))
    }

    func testDisplayNameIsSchemeHostPlusPath() throws {
        let config = try WebDAVConfig.make(url: "https://dav.jianguoyun.com/dav/NihonList/", username: "u")
        XCTAssertEqual(config.displayName, "https://dav.jianguoyun.com/dav/NihonList")
    }

    // MARK: - Multistatus 解析

    func testMultistatusParserHandlesNamespacesAndMultiplePropstats() throws {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <D:multistatus xmlns:D="DAV:">
        <D:response><D:href>/Devices/</D:href><D:propstat><D:prop><D:getetag>W/"dir"</D:getetag><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat><D:propstat><D:prop><D:getcontentlength/></D:prop><D:status>HTTP/1.1 404 Not Found</D:status></D:propstat></D:response>
        <D:response><D:href>/Devices/abc/word-states.json</D:href><D:propstat><D:prop><D:getetag>W/"file"</D:getetag><D:getcontentlength>123</D:getcontentlength><D:resourcetype/></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
        <D:response><D:href>/Devices/a%20b/</D:href><D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype></D:prop><D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
        </D:multistatus>
        """
        let items = try WebDAVMultistatusParser.parse(data: Data(xml.utf8), baseURL: URL(string: "http://example.com/")!)
        // 404 propstat 不应覆盖 200 的 props；目录名百分号解码；目录自身（baseURL 对应项）不在该示例中。
        XCTAssertEqual(items.map(\.name), ["Devices", "word-states.json", "a b"])
        XCTAssertEqual(items[0].isDirectory, true)
        XCTAssertEqual(items[0].etag, "W/\"dir\"")
        XCTAssertNil(items[0].contentLength)
        XCTAssertEqual(items[1].etag, "W/\"file\"")
        XCTAssertEqual(items[1].contentLength, 123)
        XCTAssertEqual(items[1].isDirectory, false)
        XCTAssertTrue(items[2].isDirectory)
    }

    func testMultistatusParserSkipsDirectoryItselfWithinChineseBasePath() throws {
        let xml = """
        <multistatus xmlns="DAV:">
          <response><href>/dav/%E5%AD%A6%E4%B9%A0/Devices/</href><propstat><prop><resourcetype><collection/></resourcetype></prop><status>HTTP/1.1 200 OK</status></propstat></response>
          <response><href>/dav/%E5%AD%A6%E4%B9%A0/Devices/id/meta.json</href><propstat><prop><getetag>"e1"</getetag></prop><status>HTTP/1.1 200 OK</status></propstat></response>
        </multistatus>
        """
        let items = try WebDAVMultistatusParser.parse(
            data: Data(xml.utf8),
            baseURL: URL(string: "https://example.com/dav/%E5%AD%A6%E4%B9%A0/Devices/")!
        )
        XCTAssertEqual(items.map(\.name), ["meta.json"])
        XCTAssertEqual(items[0].etag, "\"e1\"")
    }

    // MARK: - 缓存

    func testCacheStoreLoadPrune() {
        let cache = WebDAVCache(directory: cacheDirectory)
        cache.store(key: "dev/meta.json", data: Data([1, 2, 3]), etag: "e1")
        cache.store(key: "dev/meta.json", data: Data(), etag: "e2")
        XCTAssertEqual(cache.etag(forKey: "dev/meta.json"), "e2")
        // 同 key 二次 store 以最后一次为准
        cache.store(key: "dev/meta.json", data: Data([9]), etag: "e3")
        let loaded = cache.load(key: "dev/meta.json")
        XCTAssertEqual(loaded?.etag, "e3")
        XCTAssertEqual(loaded?.data, Data([9]))

        // 重新加载索引仍可用（跨启动）
        let reopened = WebDAVCache(directory: cacheDirectory)
        XCTAssertEqual(reopened.etag(forKey: "dev/meta.json"), "e3")

        reopened.prune(keeping: ["other/x.json"])
        XCTAssertNil(reopened.etag(forKey: "dev/meta.json"))
        XCTAssertNil(WebDAVCache(directory: cacheDirectory).etag(forKey: "dev/meta.json"))
    }

    func testSyncDomainFileNameRoundTrip() {
        for domain in SyncDomain.allCases {
            XCTAssertEqual(SyncDomain(fileName: domain.fileName), domain)
        }
        XCTAssertNil(SyncDomain(fileName: "unknown.json"))
        XCTAssertNil(SyncDomain(fileName: "Devices"))
    }

    // MARK: - 传输层（URLProtocol 桩）

    func testTransportCachesUnchangedFilesByETag() async throws {
        let dev = UUID()
        let payload = Data("{\"v\":1}".utf8)
        var etag = "e1"
        var body = payload
        WebDAVStubURLProtocol.install { request in
            let path = request.url?.path ?? ""
            let method = request.httpMethod ?? ""
            if method == "PROPFIND" && path == "/dav/Devices" {
                let xml = """
                <multistatus xmlns="DAV:"><response><href>/dav/Devices/</href><propstat><prop><resourcetype><collection/></resourcetype></prop><status>HTTP/1.1 200 OK</status></propstat></response><response><href>/dav/Devices/\(dev.uuidString)/</href><propstat><prop><resourcetype><collection/></resourcetype></prop><status>HTTP/1.1 200 OK</status></propstat></response></multistatus>
                """
                return .init(status: 207, headers: ["Content-Type": "application/xml"], body: Data(xml.utf8))
            }
            if method == "PROPFIND" && path == "/dav/Devices/\(dev.uuidString)" {
                let xml = """
                <multistatus xmlns="DAV:"><response><href>/dav/Devices/\(dev.uuidString)/</href><propstat><prop><resourcetype><collection/></resourcetype></prop><status>HTTP/1.1 200 OK</status></propstat></response><response><href>/dav/Devices/\(dev.uuidString)/meta.json</href><propstat><prop><getetag>\(etag)</getetag><getcontentlength>\(body.count)</getcontentlength><resourcetype/></prop><status>HTTP/1.1 200 OK</status></propstat></response></multistatus>
                """
                return .init(status: 207, headers: ["Content-Type": "application/xml"], body: Data(xml.utf8))
            }
            if method == "GET" && path == "/dav/Devices/\(dev.uuidString)/meta.json" {
                return .init(status: 200, headers: ["ETag": etag], body: body)
            }
            return .init(status: 404, headers: [:], body: Data())
        }

        let config = try WebDAVConfig.make(url: "https://example.com/dav", username: "u")
        let session = makeStubSession()
        let first = WebDAVTransport(config: config, password: "p", cache: WebDAVCache(directory: cacheDirectory), session: session)
        let r1 = try await first.readAll()
        XCTAssertEqual(r1[.meta]?.map(\.data) ?? [], [payload])
        XCTAssertEqual(WebDAVStubURLProtocol.requests(method: "GET").count, 1)
        XCTAssertEqual(WebDAVStubURLProtocol.requests(method: "PROPFIND").count, 2)

        // 同一 ETag：新 transport 实例（模拟重启）直接命中本地缓存，不发 GET。
        WebDAVStubURLProtocol.install(handler: WebDAVStubURLProtocol.lastHandler!)
        let second = WebDAVTransport(config: config, password: "p", cache: WebDAVCache(directory: cacheDirectory), session: makeStubSession())
        let r2 = try await second.readAll()
        XCTAssertEqual(r2[.meta]?.map(\.data) ?? [], [payload])
        XCTAssertEqual(WebDAVStubURLProtocol.requests(method: "GET").count, 0)
        XCTAssertEqual(WebDAVStubURLProtocol.requests(method: "PROPFIND").count, 2)

        // ETag 变化：只重新 GET 变化的文件。
        etag = "e2"
        body = Data("{\"v\":2}".utf8)
        WebDAVStubURLProtocol.install(handler: WebDAVStubURLProtocol.lastHandler!)
        let third = WebDAVTransport(config: config, password: "p", cache: WebDAVCache(directory: cacheDirectory), session: makeStubSession())
        let r3 = try await third.readAll()
        XCTAssertEqual(r3[.meta]?.map(\.data) ?? [], [body])
        XCTAssertEqual(WebDAVStubURLProtocol.requests(method: "GET").count, 1)
    }

    func testTransportSendsConditionalHeadersAndCachesNewETag() async throws {
        let dev = UUID()
        let config = try WebDAVConfig.make(url: "https://example.com/dav/学习", username: "u")
        var putCount = 0
        WebDAVStubURLProtocol.install { request in
            let method = request.httpMethod ?? ""
            if method == "MKCOL" { return .init(status: 201, headers: [:], body: Data()) }
            if method == "PUT" {
                putCount += 1
                return .init(status: putCount == 1 ? 201 : 204, headers: ["ETag": putCount == 1 ? "\"e1\"" : "\"e2\""], body: Data())
            }
            return .init(status: 404, headers: [:], body: Data())
        }
        let transport = WebDAVTransport(
            config: config, password: "p",
            cache: WebDAVCache(directory: cacheDirectory), session: makeStubSession()
        )
        try await transport.write(data: Data("a".utf8), domain: .meta, deviceID: dev)
        try await transport.write(data: Data("b".utf8), domain: .meta, deviceID: dev)

        let puts = WebDAVStubURLProtocol.requests(method: "PUT")
        XCTAssertEqual(puts.count, 2)
        XCTAssertEqual(puts[0].value(forHTTPHeaderField: "If-None-Match"), "*")
        XCTAssertNil(puts[0].value(forHTTPHeaderField: "If-Match"))
        XCTAssertEqual(puts[1].value(forHTTPHeaderField: "If-Match"), "\"e1\"")
        XCTAssertNil(puts[1].value(forHTTPHeaderField: "If-None-Match"))
        // 中文目录按段百分号编码；Basic 凭据来自配置与密码。
        XCTAssertTrue(puts[0].url?.absoluteString.contains("/dav/%E5%AD%A6%E4%B9%A0/Devices/\(dev.uuidString)/meta.json") == true)
        XCTAssertEqual(puts[0].value(forHTTPHeaderField: "Authorization"), "Basic " + Data("u:p".utf8).base64EncodedString())
        // 写入成功后 ETag 与数据进缓存
        let cached = WebDAVCache(directory: cacheDirectory).load(key: "\(dev.uuidString)/meta.json")
        XCTAssertEqual(cached?.etag, "\"e2\"")
        XCTAssertEqual(cached?.data, Data("b".utf8))
    }

    func testTransportInvalidatesCacheAndThrowsOnConflict() async throws {
        let dev = UUID()
        let config = try WebDAVConfig.make(url: "https://example.com/dav", username: "u")
        var putStatus = 412
        WebDAVStubURLProtocol.install { request in
            let method = request.httpMethod ?? ""
            if method == "MKCOL" { return .init(status: 201, headers: [:], body: Data()) }
            if method == "PUT" {
                if putStatus == 200 {
                    return .init(status: 201, headers: ["ETag": "\"fresh\""], body: Data())
                }
                return .init(status: putStatus, headers: [:], body: Data())
            }
            return .init(status: 404, headers: [:], body: Data())
        }
        let cache = WebDAVCache(directory: cacheDirectory)
        cache.store(key: "\(dev.uuidString)/meta.json", data: Data("old".utf8), etag: "\"stale\"")
        let transport = WebDAVTransport(config: config, password: "p", cache: cache, session: makeStubSession())

        do {
            try await transport.write(data: Data("new".utf8), domain: .meta, deviceID: dev)
            XCTFail("412 应抛出 preconditionFailed")
        } catch let error as WebDAVError {
            XCTAssertEqual(error, .preconditionFailed)
        }
        XCTAssertNil(WebDAVCache(directory: cacheDirectory).etag(forKey: "\(dev.uuidString)/meta.json"))
        // 412 的请求带的是缓存里的旧 ETag
        XCTAssertEqual(WebDAVStubURLProtocol.requests(method: "PUT").first?.value(forHTTPHeaderField: "If-Match"), "\"stale\"")

        putStatus = 200
        try await transport.write(data: Data("new".utf8), domain: .meta, deviceID: dev)
        XCTAssertEqual(WebDAVCache(directory: cacheDirectory).etag(forKey: "\(dev.uuidString)/meta.json"), "\"fresh\"")
    }

    func testTransportMapsUnauthorizedAndMissingRoot() async throws {
        let config = try WebDAVConfig.make(url: "https://example.com/dav", username: "u")
        WebDAVStubURLProtocol.install { _ in .init(status: 401, headers: [:], body: Data()) }
        let unauthorized = WebDAVTransport(config: config, password: "p", cache: WebDAVCache(directory: cacheDirectory), session: makeStubSession())
        do {
            _ = try await unauthorized.readAll()
            XCTFail("401 应抛 unauthorized")
        } catch let error as WebDAVError {
            XCTAssertEqual(error, .unauthorized)
        }

        WebDAVStubURLProtocol.install { _ in .init(status: 404, headers: [:], body: Data()) }
        let missing = WebDAVTransport(config: config, password: "p", cache: WebDAVCache(directory: cacheDirectory), session: makeStubSession())
        let result = try await missing.readAll()
        XCTAssertTrue(result.isEmpty)
    }

    private func makeStubSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [WebDAVStubURLProtocol.self]
        return URLSession(configuration: cfg)
    }
}

/// 拦截 URLSession 请求的测试桩：记录请求并按 handler 返回响应。
private final class WebDAVStubURLProtocol: URLProtocol {
    struct StubResponse {
        let status: Int
        let headers: [String: String]
        let body: Data
    }

    private static let lock = NSLock()
    private static var handler: ((URLRequest) -> StubResponse)?
    private static var recorded: [URLRequest] = []

    static var lastHandler: ((URLRequest) -> StubResponse)? {
        lock.lock()
        defer { lock.unlock() }
        return handler
    }

    static func install(handler: @escaping (URLRequest) -> StubResponse) {
        lock.lock()
        self.handler = handler
        recorded = []
        lock.unlock()
    }

    static func reset() {
        lock.lock()
        handler = nil
        recorded = []
        lock.unlock()
    }

    static func requests(method: String) -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded.filter { ($0.httpMethod ?? "") == method }
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        Self.lock.lock()
        Self.recorded.append(request)
        let handler = Self.handler
        Self.lock.unlock()
        guard let handler, let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let stub = handler(request)
        guard let response = HTTPURLResponse(
            url: url,
            statusCode: stub.status,
            httpVersion: "HTTP/1.1",
            headerFields: stub.headers
        ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: stub.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
