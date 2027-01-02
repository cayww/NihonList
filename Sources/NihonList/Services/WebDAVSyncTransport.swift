import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// WebDAV 远端文件的本地镜像缓存：按 ETag 判断远端是否变化，未变化时直接用缓存内容，省掉每轮 GET。
final class WebDAVCache: @unchecked Sendable {
    struct Index: Codable {
        var entries: [String: Entry] = [:]
    }

    struct Entry: Codable, Equatable {
        let etag: String
    }

    private let directory: URL
    private let indexURL: URL
    private let dataDirectory: URL
    private let lock = NSLock()
    private var index: Index

    init(directory: URL) {
        self.directory = directory
        self.indexURL = directory.appendingPathComponent("index.json")
        self.dataDirectory = directory.appendingPathComponent("data", isDirectory: true)
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder().decode(Index.self, from: data) {
            index = decoded
        } else {
            index = Index()
        }
    }

    /// 不同服务器/账号使用独立缓存目录，切换配置不会误用旧缓存。
    static func defaultRoot(for config: WebDAVConfig) -> URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let key = "\(config.baseURLString)\n\(config.username)"
        return base
            .appendingPathComponent("NihonList", isDirectory: true)
            .appendingPathComponent("webdav-cache", isDirectory: true)
            .appendingPathComponent(stableKey(key), isDirectory: true)
    }

    /// 仅用于目录隔离的稳定短哈希（FNV-1a 64），不参与数据校验。
    private static func stableKey(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return String(format: "%016llx", hash)
    }

    private func dataFile(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: "/", with: "_")
        return dataDirectory.appendingPathComponent(safe)
    }

    func load(key: String) -> (etag: String, data: Data)? {
        lock.lock()
        defer { lock.unlock() }
        guard let entry = index.entries[key] else { return nil }
        guard let data = try? Data(contentsOf: dataFile(for: key)) else {
            index.entries.removeValue(forKey: key)
            return nil
        }
        return (entry.etag, data)
    }

    func etag(forKey key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return index.entries[key]?.etag
    }

    func store(key: String, data: Data, etag: String) {
        lock.lock()
        defer { lock.unlock() }
        do {
            try FileManager.default.createDirectory(at: dataDirectory, withIntermediateDirectories: true)
            try data.write(to: dataFile(for: key), options: .atomic)
        } catch {
            index.entries.removeValue(forKey: key)
            return
        }
        index.entries[key] = Entry(etag: etag)
        saveIndexLocked()
    }

    func remove(key: String) {
        lock.lock()
        defer { lock.unlock() }
        index.entries.removeValue(forKey: key)
        try? FileManager.default.removeItem(at: dataFile(for: key))
        saveIndexLocked()
    }

    func prune(keeping keys: Set<String>) {
        lock.lock()
        defer { lock.unlock() }
        let removed = index.entries.keys.filter { !keys.contains($0) }
        guard !removed.isEmpty else { return }
        for key in removed {
            index.entries.removeValue(forKey: key)
            try? FileManager.default.removeItem(at: dataFile(for: key))
        }
        saveIndexLocked()
    }

    private func saveIndexLocked() {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(index)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            // 索引写失败只会让下一轮重新 GET，不影响正确性。
        }
    }
}

/// WebDAV 传输：目录结构为 Devices/<deviceID>/<domain>.json，
/// 每台设备只写自己的目录；读取时一次 PROPFIND 列出目录与 ETag，未变化的文件直接用本地缓存。
final class WebDAVTransport: @unchecked Sendable {
    private let client: WebDAVClient
    private let cache: WebDAVCache
    private let lock = NSLock()
    private var ensuredDirectories = Set<String>()
    /// 服务器对某些文件不返回 ETag（PUT/GET/PROPFIND 均无）时记录其 key：后续写入退化为无条件 PUT，
    /// 否则每次都会因 `If-None-Match: *` 命中已存在文件而持续 412。
    private var etaglessKeys = Set<String>()

    init(config: WebDAVConfig, password: String, cache: WebDAVCache? = nil, session: URLSession? = nil) {
        self.client = WebDAVClient(config: config, password: password, session: session)
        self.cache = cache ?? WebDAVCache(directory: WebDAVCache.defaultRoot(for: config))
    }

    // MARK: - Transport

    /// 读取所有设备目录（含本机目录：合并时需本机上次发布的记录才能正确判断 needsPublish）。
    func readAll() async throws -> [SyncDomain: [SyncRemoteFile]] {
        let devicesPath = SyncFileStore.devicesDirectoryName
        let deviceDirs: [WebDAVItem]
        do {
            deviceDirs = try await client.propfind(relativePath: devicesPath, depth: 1)
        } catch WebDAVError.notFound {
            cache.prune(keeping: [])
            return [:]
        }

        var files: [SyncDomain: [SyncRemoteFile]] = [:]
        var seen = Set<String>()
        for dir in deviceDirs where dir.isDirectory {
            let dirPath = "\(devicesPath)/\(dir.name)"
            let items: [WebDAVItem]
            do {
                items = try await client.propfind(relativePath: dirPath, depth: 1)
            } catch WebDAVError.notFound {
                continue
            }
            for item in items where !item.isDirectory {
                guard let domain = SyncDomain(fileName: item.name) else { continue }
                let key = "\(dir.name)/\(item.name)"
                let remotePath = "\(dirPath)/\(item.name)"
                let data: Data
                if let etag = item.etag, let cached = cache.load(key: key), cached.etag == etag {
                    data = cached.data
                } else {
                    do {
                        let fetched = try await client.get(relativePath: remotePath)
                        data = fetched.data
                        if let etag = fetched.etag ?? item.etag {
                            cache.store(key: key, data: fetched.data, etag: etag)
                            clearETagless(key)
                        } else {
                            // 服务器未提供任何 ETag：记录该 key，后续写入退化为无条件 PUT。
                            cache.remove(key: key)
                            markETagless(key)
                        }
                    } catch WebDAVError.notFound {
                        // 目录列表与读取之间文件被删除：跳过，留给下一轮。
                        continue
                    }
                }
                seen.insert(key)
                files[domain, default: []].append(SyncRemoteFile(deviceID: dir.name, data: data))
            }
        }
        cache.prune(keeping: seen)
        return files
    }

    func write(data: Data, domain: SyncDomain, deviceID: UUID) async throws {
        let key = "\(deviceID.uuidString)/\(domain.fileName)"
        do {
            try await writeOnce(data: data, domain: domain, deviceID: deviceID)
        } catch WebDAVError.conflict, WebDAVError.notFound {
            // 远端 Devices 或设备目录可能被外部删除：目录缓存已不可信，清掉后重建并重试一次。
            lock.withLock { ensuredDirectories.removeAll() }
            cache.remove(key: key)
            try await writeOnce(data: data, domain: domain, deviceID: deviceID)
        }
    }

    private func writeOnce(data: Data, domain: SyncDomain, deviceID: UUID) async throws {
        let devicesPath = SyncFileStore.devicesDirectoryName
        let deviceDir = "\(devicesPath)/\(deviceID.uuidString)"
        try await ensureDirectory(devicesPath)
        try await ensureDirectory(deviceDir)

        let remotePath = "\(deviceDir)/\(domain.fileName)"
        let key = "\(deviceID.uuidString)/\(domain.fileName)"
        let cachedETag = cache.etag(forKey: key)
        var ifMatch: String?
        var ifNoneMatch: String?
        if let cachedETag {
            // 弱 ETag 不能用于 If-Match（强比较会永远不匹配），退化为无条件 PUT；
            // 每台设备只写自己的目录，同一文件不存在跨设备写写冲突。
            let upper = cachedETag.uppercased()
            if !upper.hasPrefix("W/") {
                ifMatch = cachedETag
            }
        } else if !isETagless(key) {
            // 仅当服务器从未对该文件提供过 ETag 时才发 If-None-Match: *；
            // 已确认无 ETag 支持的服务器直接无条件 PUT，避免每次 412。
            ifNoneMatch = "*"
        }
        do {
            let newETag = try await client.put(
                relativePath: remotePath,
                data: data,
                ifMatch: ifMatch,
                ifNoneMatch: ifNoneMatch
            )
            if let newETag {
                cache.store(key: key, data: data, etag: newETag)
                clearETagless(key)
            } else {
                // 服务器未返回 ETag：清掉缓存，后续按无条件 PUT 处理，下一轮仍会 GET 确认远端内容。
                cache.remove(key: key)
                markETagless(key)
            }
        } catch WebDAVError.preconditionFailed {
            // 服务器已有本机未知的版本：丢弃缓存，下一轮重新 GET 后再合并重发。
            cache.remove(key: key)
            throw WebDAVError.preconditionFailed
        }
    }

    // MARK: - Directory setup

    private func isETagless(_ key: String) -> Bool {
        lock.withLock { etaglessKeys.contains(key) }
    }

    private func markETagless(_ key: String) {
        lock.withLock { _ = etaglessKeys.insert(key) }
    }

    private func clearETagless(_ key: String) {
        lock.withLock { _ = etaglessKeys.remove(key) }
    }

    private func isEnsured(_ path: String) -> Bool {
        lock.withLock { ensuredDirectories.contains(path) }
    }

    private func markEnsured(_ path: String) {
        lock.withLock { _ = ensuredDirectories.insert(path) }
    }

    private func ensureDirectory(_ relativePath: String) async throws {
        if isEnsured(relativePath) { return }
        do {
            try await client.mkcol(relativePath: relativePath)
        } catch WebDAVError.notFound, WebDAVError.conflict {
            guard relativePath == SyncFileStore.devicesDirectoryName else {
                throw WebDAVError.conflict
            }
            // 远端根目录可能尚未创建：尝试创建一次根目录后重试创建 Devices。
            try await client.mkcol(relativePath: "")
            try await client.mkcol(relativePath: relativePath)
        }
        markEnsured(relativePath)
    }
}
