import Foundation
import XCTest
@testable import NihonList

@MainActor
final class ExampleAudioCacheTests: XCTestCase {
    private func makeTempRoot() throws -> URL {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ExampleAudioCacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func loadResourceMap(_ name: String) throws -> [String: String] {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "json"))
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode([String: String].self, from: data)
    }

    func testMetadataMatchesSplitResourcesAndMapsLoadIndependently() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exampleMap = try loadResourceMap("example_audio_map")
        let grammarMap = try loadResourceMap("grammar_audio_map")
        let exampleKey = try XCTUnwrap(exampleMap.keys.first { grammarMap[$0] == nil })
        let grammarKey = try XCTUnwrap(grammarMap.keys.first { exampleMap[$0] == nil })

        let cache = ExampleAudioCache(cacheRoot: root)
        XCTAssertEqual(cache.exampleTotalCount, exampleMap.count)
        XCTAssertEqual(cache.grammarTotalCount, grammarMap.count)
        XCTAssertFalse(cache.hasAudio(for: exampleKey, kind: .examples))
        XCTAssertFalse(cache.hasAudio(for: grammarKey, kind: .grammar))

        await cache.load(.examples)
        XCTAssertTrue(cache.hasAudio(for: exampleKey, kind: .examples))
        XCTAssertTrue(cache.hasAudio(for: "  \(exampleKey)\n", kind: .examples))
        XCTAssertFalse(cache.hasAudio(for: grammarKey, kind: .examples))
        XCTAssertFalse(cache.hasAudio(for: grammarKey, kind: .grammar))
        XCTAssertEqual(cache.exampleTotalCount, exampleMap.count)

        await cache.load(.grammar)
        XCTAssertTrue(cache.hasAudio(for: grammarKey, kind: .grammar))
        XCTAssertFalse(cache.hasAudio(for: exampleKey, kind: .grammar))
        XCTAssertEqual(cache.grammarTotalCount, grammarMap.count)
    }

    func testNHKAntonymsUseSeparateCacheFromGrammar() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let examples = try loadResourceMap("example_audio_map")
        let grammar = try loadResourceMap("grammar_audio_map")
        let cache = ExampleAudioCache(cacheRoot: root)
        await cache.load(.examples)
        await cache.load(.grammar)
        for (text, path) in [("上", "nhk/1736762890585.mp3"), ("得る", "nhk/1736762893167.mp3")] {
            XCTAssertEqual(examples[text], path)
            let grammarPath = try XCTUnwrap(grammar[text])
            let key = ExampleAudioCache.cacheKey(for: text, path: path)
            XCTAssertEqual(key, path)
            XCTAssertEqual(ExampleAudioCache.cacheKey(for: text, path: grammarPath), text)
            for k in [key, text] {
                let file = root.appendingPathComponent(ExampleAudioCache.cacheFileName(for: k))
                try Data([0x49, 0x44, 0x33]).write(to: file)
            }
            let result: URL? = await withCheckedContinuation { continuation in
                cache.requestAudio(for: text, kind: .examples) { continuation.resume(returning: $0) }
            }
            XCTAssertEqual(result?.lastPathComponent, ExampleAudioCache.cacheFileName(for: key))
        }
        await cache.clearGrammarCache()
        XCTAssertEqual(cache.exampleCachedCount, 2)
        XCTAssertEqual(cache.grammarCachedCount, 0)
    }

    func testClearGrammarCacheKeepsExampleFilesAndClearExampleCacheRemovesThem() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let exampleMap = try loadResourceMap("example_audio_map")
        let grammarMap = try loadResourceMap("grammar_audio_map")
        let exampleKey = try XCTUnwrap(exampleMap.keys.first { grammarMap[$0] == nil })
        let grammarKey = try XCTUnwrap(grammarMap.keys.first { exampleMap[$0] == nil })

        let cache = ExampleAudioCache(cacheRoot: root)
        await cache.load(.grammar)

        let exampleURL = root.appendingPathComponent(ExampleAudioCache.cacheFileName(for: exampleKey))
        let grammarURL = root.appendingPathComponent(ExampleAudioCache.cacheFileName(for: grammarKey))
        let mp3Header = Data([0x49, 0x44, 0x33, 0x04])
        try mp3Header.write(to: exampleURL)
        try mp3Header.write(to: grammarURL)

        cache.refreshStats()
        XCTAssertEqual(cache.cachedCount, 2)
        XCTAssertEqual(cache.exampleCachedCount, 1)
        XCTAssertEqual(cache.grammarCachedCount, 1)

        await cache.clearGrammarCache()
        XCTAssertFalse(FileManager.default.fileExists(atPath: grammarURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: exampleURL.path))
        XCTAssertEqual(cache.grammarCachedCount, 0)
        XCTAssertEqual(cache.exampleCachedCount, 1)

        await cache.clearExampleCache()
        XCTAssertFalse(FileManager.default.fileExists(atPath: exampleURL.path))
        XCTAssertEqual(cache.cachedCount, 0)
    }
}