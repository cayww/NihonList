import Foundation
import Combine
import CryptoKit
import os

private let audioCacheLogger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "NihonList", category: "ExampleAudioCache")

private struct AudioMapItem: Sendable {
    let key: String
    let path: String
}

private struct LoadedAudioMap: Sendable {
    let map: [String: String]
    let items: [AudioMapItem]
    let grammarFileNames: Set<String>
}

private struct AudioMapMetadata: Decodable {
    let version: Int
    let exampleCount: Int
    let grammarCount: Int
}

/// 例句 / 语法句型音频缓存。
/// 映射表按类型拆成 `example_audio_map.json` 与 `grammar_audio_map.json`，
/// 只有切换到对应学习内容或真正要查音频时才在后台解码，避免启动时阻塞主线程。
/// 命中则下载并缓存到本地，未命中由调用方回退系统 TTS。
@MainActor
final class ExampleAudioCache: ObservableObject {
    static let shared = ExampleAudioCache()

    enum BatchKind: Sendable {
        case examples
        case grammar
    }

    // MARK: - 缓存统计（词例句与语法发音分开统计）

    @Published private(set) var cachedCount = 0
    @Published private(set) var cachedBytes: Int64 = 0
    @Published private(set) var exampleCachedCount = 0
    @Published private(set) var exampleCachedBytes: Int64 = 0
    @Published private(set) var grammarCachedCount = 0
    @Published private(set) var grammarCachedBytes: Int64 = 0

    // MARK: - 批量预下载状态

    @Published private(set) var downloadKind: BatchKind?
    @Published private(set) var isCancellingDownload = false
    @Published private(set) var downloadCompleted = 0
    @Published private(set) var downloadTotal = 0
    @Published private(set) var downloadFailed = 0
    @Published private(set) var preparingDownloadKind: BatchKind?

    var isDownloadingExamples: Bool { downloadKind == .examples }
    var isDownloadingGrammar: Bool { downloadKind == .grammar }
    var isPreparingDownload: Bool { preparingDownloadKind != nil }

    private let cacheRoot: URL
    private let metadata: AudioMapMetadata?
    private let session: URLSession

    private var exampleMap: [String: String] = [:]
    private var grammarMap: [String: String] = [:]
    private var exampleItems: [AudioMapItem] = []
    private var grammarItems: [AudioMapItem] = []
    private var grammarFileNames: Set<String> = []
    private var isExampleMapLoaded = false
    private var isGrammarMapLoaded = false
    private var loadTasks: [BatchKind: Task<Void, Never>] = [:]
    private var downloadTask: Task<Void, Never>?

    var exampleTotalCount: Int {
        isExampleMapLoaded ? exampleItems.count : (metadata?.exampleCount ?? 0)
    }

    var grammarTotalCount: Int {
        isGrammarMapLoaded ? grammarItems.count : (metadata?.grammarCount ?? 0)
    }

    /// `cacheRoot` 仅供测试注入临时目录；正式运行使用 Application Support 下的固定目录。
    init(cacheRoot: URL? = nil) {
        let fm = FileManager.default
        let root: URL
        if let cacheRoot {
            root = cacheRoot
        } else {
            let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            root = support.appendingPathComponent("NihonList/audio/examples", isDirectory: true)
        }
        self.cacheRoot = root
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)

        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 30
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: config)

        if let url = Bundle.module.url(forResource: "audio_map_meta", withExtension: "json") {
            do {
                let data = try Data(contentsOf: url)
                metadata = try JSONDecoder().decode(AudioMapMetadata.self, from: data)
            } catch {
                audioCacheLogger.error("Failed to load audio_map_meta.json: \(String(describing: error), privacy: .public)")
                metadata = nil
            }
        } else {
            audioCacheLogger.error("Missing bundled resource audio_map_meta.json")
            metadata = nil
        }

        refreshStats()
    }

    // MARK: - 映射表按需加载

    /// 后台加载指定类型的音频映射表；重复调用会复用同一次加载。
    func load(_ kind: BatchKind) async {
        guard !isMapLoaded(kind) else { return }
        if let existing = loadTasks[kind] {
            await existing.value
            return
        }
        let resourceName = kind == .grammar ? "grammar_audio_map" : "example_audio_map"
        let isGrammar = kind == .grammar
        let task = Task { [weak self] in
            let loaded = await Self.loadMap(named: resourceName, isGrammar: isGrammar)
            guard let self, let loaded, !Task.isCancelled else { return }
            self.installLoadedMap(loaded, for: kind)
        }
        loadTasks[kind] = task
        await task.value
        loadTasks[kind] = nil
    }

    private func installLoadedMap(_ loaded: LoadedAudioMap, for kind: BatchKind) {
        switch kind {
        case .examples:
            exampleMap = loaded.map
            exampleItems = loaded.items
            isExampleMapLoaded = true
        case .grammar:
            grammarMap = loaded.map
            grammarItems = loaded.items
            grammarFileNames = loaded.grammarFileNames
            isGrammarMapLoaded = true
        }
        refreshStats()
    }

    private func isMapLoaded(_ kind: BatchKind) -> Bool {
        switch kind {
        case .examples: return isExampleMapLoaded
        case .grammar: return isGrammarMapLoaded
        }
    }

    private func map(for kind: BatchKind) -> [String: String] {
        kind == .grammar ? grammarMap : exampleMap
    }

    private func items(for kind: BatchKind) -> [AudioMapItem] {
        kind == .grammar ? grammarItems : exampleItems
    }

    private nonisolated static func loadMap(named resourceName: String, isGrammar: Bool) async -> LoadedAudioMap? {
        guard let url = Bundle.module.url(forResource: resourceName, withExtension: "json") else {
            audioCacheLogger.error("Missing bundled resource \(resourceName, privacy: .public).json")
            return nil
        }
        return await Task.detached(priority: .utility) {
            do {
                let data = try Data(contentsOf: url)
                let map = try JSONDecoder().decode([String: String].self, from: data)
                let items = map.map {
                    AudioMapItem(key: Self.cacheKey(for: $0.key, path: $0.value), path: $0.value)
                }
                    .sorted { $0.key < $1.key }
                let fileNames = isGrammar ? Set(items.map { Self.cacheFileName(for: $0.key) }) : []
                return LoadedAudioMap(map: map, items: items, grammarFileNames: fileNames)
            } catch {
                audioCacheLogger.error("Failed to load \(resourceName, privacy: .public).json: \(String(describing: error), privacy: .public)")
                return nil
            }
        }.value
    }

    // MARK: - 播放音频

    /// 内置映射表里是否有这条例句 / 句型的音频；映射表未加载时返回 false。
    func hasAudio(for text: String, kind: BatchKind) -> Bool {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !key.isEmpty && map(for: kind)[key] != nil
    }

    /// 查表并获取例句音频：命中则返回本地 URL，未命中 / 下载失败返回 nil（调用方回退系统 TTS）。
    func requestAudio(for text: String, kind: BatchKind, completion: @escaping (URL?) -> Void) {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else {
            completion(nil)
            return
        }
        Task { [weak self] in
            guard let self else {
                completion(nil)
                return
            }
            await self.load(kind)
            guard let relativePath = self.map(for: kind)[key],
                  let remoteURL = URL(string: ResourceHost.audio(relativePath)) else {
                completion(nil)
                return
            }
            let cacheKey = Self.cacheKey(for: key, path: relativePath)
            if let cached = self.cachedURL(for: cacheKey) {
                completion(cached)
                return
            }
            let destination = self.localURL(for: cacheKey)
            let downloaded = await Self.downloadAndStore(
                from: remoteURL,
                to: destination,
                session: self.session
            )
            guard downloaded else {
                completion(nil)
                return
            }
            self.refreshStats()
            completion(destination)
        }
    }

    // MARK: - 批量预下载

    /// 一次下载全部单词例句发音（已缓存的自动跳过）。
    func downloadAllExamples() {
        startDownload(.examples)
    }

    /// 一次下载全部 `grammar/` 语法句型与例句发音（已缓存的自动跳过）。
    func downloadAllGrammar() {
        startDownload(.grammar)
    }

    private func startDownload(_ kind: BatchKind) {
        guard downloadKind == nil, preparingDownloadKind == nil else { return }
        if isMapLoaded(kind) {
            beginDownload(kind)
            return
        }
        preparingDownloadKind = kind
        Task { [weak self] in
            guard let self else { return }
            await self.load(kind)
            self.preparingDownloadKind = nil
            if self.isMapLoaded(kind) {
                self.beginDownload(kind)
            }
        }
    }

    private func beginDownload(_ kind: BatchKind) {
        guard downloadKind == nil else { return }
        let all = items(for: kind)
        guard !all.isEmpty else { return }

        downloadKind = kind
        isCancellingDownload = false
        downloadTotal = all.count
        downloadCompleted = 0
        downloadFailed = 0

        let root = cacheRoot
        let session = self.session
        downloadTask = Task { [weak self] in
            let missing = await Task.detached(priority: .utility) {
                all.filter { !FileManager.default.fileExists(atPath: Self.localURL(for: $0.key, cacheRoot: root).path) }
            }.value
            guard let self else { return }
            guard !Task.isCancelled else {
                self.finishDownload(kind: kind)
                return
            }
            self.downloadCompleted = all.count - missing.count

            let batchSize = 6
            var index = 0
            while index < missing.count && !Task.isCancelled {
                let end = min(index + batchSize, missing.count)
                let batch = Array(missing[index..<end])
                let succeeded = await withTaskGroup(of: Bool.self) { group -> Int in
                    for item in batch {
                        group.addTask {
                            await Self.downloadOne(item: item, cacheRoot: root, session: session)
                        }
                    }
                    var count = 0
                    for await ok in group where ok { count += 1 }
                    return count
                }
                self.downloadCompleted += batch.count
                self.downloadFailed += batch.count - succeeded
                index = end
            }
            self.finishDownload(kind: kind)
        }
    }

    /// 停止批量下载。
    func cancelDownload() {
        guard downloadKind != nil, !isCancellingDownload else { return }
        isCancellingDownload = true
        downloadTask?.cancel()
    }

    private func finishDownload(kind: BatchKind) {
        guard downloadKind == kind else { return }
        downloadKind = nil
        isCancellingDownload = false
        downloadTask = nil
        refreshStats()
    }

    private nonisolated static func downloadOne(item: AudioMapItem, cacheRoot: URL, session: URLSession) async -> Bool {
        guard let url = URL(string: ResourceHost.audio(item.path)) else { return false }
        let destination = localURL(for: item.key, cacheRoot: cacheRoot)
        return await downloadAndStore(from: url, to: destination, session: session)
    }

    private nonisolated static func downloadAndStore(from url: URL, to destination: URL, session: URLSession) async -> Bool {
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        do {
            let (data, response) = try await session.data(for: request)
            guard !data.isEmpty,
                  let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  Self.isMP3Data(data) else {
                return false
            }
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    // MARK: - 本地路径

    /// NHK 反义词按词条路径缓存，避免与同形异读的语法录音共用文件。
    nonisolated static func cacheKey(for text: String, path: String) -> String {
        path.hasPrefix("nhk/") ? path : text
    }

    /// 用缓存键的 SHA256 作为本地文件名。
    nonisolated static func cacheFileName(for text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined() + ".mp3"
    }

    private nonisolated static func localURL(for text: String, cacheRoot: URL) -> URL {
        cacheRoot.appendingPathComponent(cacheFileName(for: text))
    }

    private func localURL(for text: String) -> URL {
        Self.localURL(for: text, cacheRoot: cacheRoot)
    }

    private func cachedURL(for text: String) -> URL? {
        let url = localURL(for: text)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private nonisolated static func isMP3Data(_ data: Data) -> Bool {
        data.prefix(3) == Data([0x49, 0x44, 0x33])
            || data.prefix(2) == Data([0xFF, 0xFB])
            || data.prefix(2) == Data([0xFF, 0xF3])
    }

    // MARK: - 统计与清理

    func refreshStats() {
        guard let enumerator = FileManager.default.enumerator(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else {
            cachedCount = 0
            cachedBytes = 0
            exampleCachedCount = 0
            exampleCachedBytes = 0
            grammarCachedCount = 0
            grammarCachedBytes = 0
            return
        }
        var count = 0
        var total: Int64 = 0
        var exampleCount = 0
        var exampleTotal: Int64 = 0
        var grammarCount = 0
        var grammarTotal: Int64 = 0
        for case let url as URL in enumerator where url.pathExtension.lowercased() == "mp3" {
            let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            count += 1
            total += size
            if isGrammarMapLoaded {
                if grammarFileNames.contains(url.lastPathComponent) {
                    grammarCount += 1
                    grammarTotal += size
                } else {
                    exampleCount += 1
                    exampleTotal += size
                }
            }
        }
        cachedCount = count
        cachedBytes = total
        exampleCachedCount = exampleCount
        exampleCachedBytes = exampleTotal
        grammarCachedCount = grammarCount
        grammarCachedBytes = grammarTotal
    }

    /// 只清理单词例句发音，不影响语法发音。
    func clearExampleCache() async {
        await load(.grammar)
        guard isGrammarMapLoaded else { return }
        removeCachedFiles { !grammarFileNames.contains($0) }
    }

    /// 只清理语法发音，不影响单词例句发音。
    func clearGrammarCache() async {
        await load(.grammar)
        guard isGrammarMapLoaded else { return }
        removeCachedFiles { grammarFileNames.contains($0) }
    }

    /// 清理全部例句与语法发音缓存。
    func clearCache() {
        try? FileManager.default.removeItem(at: cacheRoot)
        try? FileManager.default.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
        refreshStats()
    }

    private func removeCachedFiles(where shouldRemove: (String) -> Bool) {
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: cacheRoot,
            includingPropertiesForKeys: nil
        ) else { return }
        for url in urls where url.pathExtension.lowercased() == "mp3" && shouldRemove(url.lastPathComponent) {
            try? FileManager.default.removeItem(at: url)
        }
        refreshStats()
    }
}