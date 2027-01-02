import Foundation
import XCTest
@testable import NihonList

final class KanaCatalogTests: XCTestCase {
    func testAllItemsAreUniqueAndHaveClips() {
        let items = KanaCatalog.allItems
        XCTAssertEqual(items.count, 104)
        XCTAssertEqual(Set(items.map(\.hira)).count, items.count)
        XCTAssertTrue(items.allSatisfy { KanaCatalog.clipKey(for: $0.hira) != nil })
    }

    func testKatakanaConversionAndRomaji() {
        XCTAssertEqual(KanaCatalog.toKatakana("きゃ"), "キャ")
        XCTAssertEqual(KanaItem(hira: "し", romaji: "shi", group: .seion).display(.katakana), "シ")
        XCTAssertEqual(KanaCatalog.romaji["を"], "wo")
        XCTAssertEqual(KanaCatalog.clipKey(for: "しゃ"), "sya")
    }

    func testRomajiOptionsAreUniqueAndContainAnswer() {
        let pool = KanaCatalog.items(in: [.seion])
        let item = KanaCatalog.allItems.first { $0.hira == "あ" }!
        let options = KanaCatalog.romajiOptions(correct: item.romaji, item: item, pool: pool)
        XCTAssertEqual(options.count, 4)
        XCTAssertEqual(Set(options).count, 4)
        XCTAssertTrue(options.contains("a"))
    }

    func testKanaOptionsAreUniqueAndExcludeHomophones() {
        let pool = KanaCatalog.items(in: [.dakuon])
        let item = KanaCatalog.allItems.first { $0.hira == "じ" }!
        let options = KanaCatalog.kanaOptions(correct: item.display(.katakana), script: .katakana, item: item, pool: pool)
        XCTAssertEqual(options.count, 4)
        XCTAssertEqual(Set(options).count, 4)
        XCTAssertTrue(options.contains("ジ"))
        XCTAssertFalse(options.contains("ヂ"))
    }

    func testSpellingTilesContainTargetAndDistractors() {
        let youonTiles = KanaCatalog.spellingTiles(answer: "きゃ", script: .hiragana)
        XCTAssertEqual(youonTiles.count, 4)
        XCTAssertEqual(Set(youonTiles.filter { $0.id.hasPrefix("t") }.map(\.ch)), ["き", "ゃ"])
        XCTAssertEqual(Set(youonTiles.map(\.ch)).count, youonTiles.count)
        XCTAssertEqual(Set(youonTiles.map(\.id)).count, youonTiles.count)

        let singleTiles = KanaCatalog.spellingTiles(answer: "シ", script: .katakana)
        XCTAssertEqual(singleTiles.count, 4)
        XCTAssertTrue(singleTiles.contains { $0.ch == "シ" && $0.id == "t0" })
    }

    @MainActor
    func testKanaMistakeStoreRoundTripAndClear() {
        let store = KanaMistakeStore.shared
        defer { store.clear() }
        store.replaceAll(["あ": 2, "か": 0])
        XCTAssertEqual(store.counts["あ"], 2)
        XCTAssertNil(store.counts["か"])
        store.clear()
        XCTAssertTrue(store.counts.isEmpty)
    }
}
