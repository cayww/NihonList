import Foundation
import XCTest
@testable import NihonList

final class AppStoreTests: XCTestCase {
    @MainActor
    func testInitKeepsFirstFrameLightweightAndNotReady() {
        let store = AppStore()
        XCTAssertFalse(store.isReady)
        XCTAssertNil(store.plan)
        XCTAssertNil(store.grammarPlan)
    }

    @MainActor
    func testStartInitialLoadIfNeededRunsOnlyOnce() {
        var starts = 0
        let store = AppStore(initialLoadStarter: { _ in
            starts += 1
        })

        store.startInitialLoadIfNeeded()
        store.startInitialLoadIfNeeded()

        XCTAssertEqual(starts, 1)
        XCTAssertFalse(store.isReady)
    }


    @MainActor
    func testUnstarGrammarIsIdempotent() {
        let store = AppStore(initialLoadStarter: { _ in })

        store.toggleGrammarStarred("g1")
        XCTAssertTrue(store.grammarState("g1").starred)
        XCTAssertNotNil(store.grammarState("g1").starredAt)

        // 答对后移出语法本，不应再次调用 toggle 把已移出的条目加回来。
        store.unstarGrammar("g1")
        XCTAssertFalse(store.grammarState("g1").starred)
        XCTAssertNil(store.grammarState("g1").starredAt)

        store.unstarGrammar("g1")
        XCTAssertFalse(store.grammarState("g1").starred)
        XCTAssertNil(store.grammarState("g1").starredAt)

        store.unstarGrammar("missing")
        XCTAssertFalse(store.grammarState("missing").starred)
    }

    @MainActor
    func testSetNoteSkipsUnchangedContentAndInk() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "exam:2025-12:q1"
        let ink = Data([0x01, 0x02, 0x03])
        store.setNote("笔记内容", inkData: ink, for: key)
        let original = try XCTUnwrap(store.state.notes?[key])

        Thread.sleep(forTimeInterval: 0.02)
        store.setNote("笔记内容", inkData: Data([0x01, 0x02, 0x03]), for: key)

        XCTAssertEqual(store.state.notes?[key], original)
    }

    @MainActor
    func testSetNoteRefreshesUpdatedAtOnlyWhenContentChanges() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "word:テスト"
        store.setNote("笔记内容", inkData: Data([0x01]), for: key)
        let original = try XCTUnwrap(store.state.notes?[key])

        Thread.sleep(forTimeInterval: 0.02)
        store.setNote("笔记内容", inkData: Data([0x02]), for: key)
        let inkChanged = try XCTUnwrap(store.state.notes?[key])
        XCTAssertGreaterThan(inkChanged.updatedAt, original.updatedAt)
        XCTAssertEqual(inkChanged.createdAt, original.createdAt)

        Thread.sleep(forTimeInterval: 0.02)
        store.setNote("更新后的内容", inkData: Data([0x02]), for: key)
        let contentChanged = try XCTUnwrap(store.state.notes?[key])
        XCTAssertGreaterThan(contentChanged.updatedAt, inkChanged.updatedAt)
        XCTAssertEqual(contentChanged.createdAt, original.createdAt)
    }

    @MainActor
    func testSetNoteDeletesEmptyNoteWithoutCreatingMissingEntry() {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "grammar:example"

        store.setNote("   ", inkData: nil, for: "missing")
        XCTAssertNil(store.state.notes)

        store.setNote("笔记内容", for: key)
        XCTAssertNotNil(store.state.notes?[key])

        store.setNote(" \n ", inkData: Data(), for: key)
        XCTAssertNil(store.state.notes?[key])
        XCTAssertNil(store.state.notes)
    }
}
