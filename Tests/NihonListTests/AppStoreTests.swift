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
    func testRepeatedToastMessageAdvancesRevisionForRetiming() {
        let store = AppStore(initialLoadStarter: { _ in })
        store.toast = "已标记为掌握，已从当前列表收起"
        let first = store.toastRevision
        store.toast = "已标记为掌握，已从当前列表收起"
        XCTAssertEqual(store.toast, "已标记为掌握，已从当前列表收起")
        XCTAssertGreaterThan(store.toastRevision, first)

        let second = store.toastRevision
        store.toast = nil
        XCTAssertNil(store.toast)
        XCTAssertGreaterThan(store.toastRevision, second)
    }

    @MainActor
    func testVisibleWordOrderStaysStableAfterMarkingKnownInRandomMode() {
        let words = (0..<20).map { index in
            VocabWord(
                id: "w\(index)",
                w: "word\(index)",
                k: "kana\(index)",
                m: "meaning\(index)",
                l: "N5",
                a: nil,
                p: nil,
                n: nil,
                f: nil,
                t: nil,
                s: nil,
                o: nil
            )
        }
        let shuffleSeed: UInt64 = 42

        let before = AppStore.orderedWords(
            words,
            knownIDs: [],
            sortMode: .random,
            shuffleSeed: shuffleSeed,
            hardness: { _ in 0 }
        )
        XCTAssertEqual(Set(before.map(\.id)), Set(words.map(\.id)))
        XCTAssertNotEqual(before.map(\.id), words.map(\.id), "随机排序应实际改变词序")

        let knownID = before[4].id
        let after = AppStore.orderedWords(
            words,
            knownIDs: [knownID],
            sortMode: .random,
            shuffleSeed: shuffleSeed,
            hardness: { _ in 0 }
        )
        XCTAssertEqual(after.map(\.id), before.filter { $0.id != knownID }.map(\.id))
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

    @MainActor
    func testPlanKeysUseLibraryPrefixAndRoundTrip() {
        XCTAssertEqual(AppStore.levelPlanKey(level: .n5, library: .standard), "standard:N5")
        XCTAssertEqual(AppStore.levelPlanKey(level: .n5, library: .extended), "extended:N5")
        XCTAssertEqual(AppStore.levelPlanKey(level: .unleveled, library: .extended), "extended:未分级")
        XCTAssertEqual(AppStore.collectionPlanKey(collectionID: "book:kaoyan", library: .extended), "extended:collection:book:kaoyan")

        let standard = AppStore.parseLevelPlanKey("standard:N5")
        XCTAssertEqual(standard?.library, .standard)
        XCTAssertEqual(standard?.level, .n5)
        let extended = AppStore.parseLevelPlanKey("extended:N1")
        XCTAssertEqual(extended?.library, .extended)
        XCTAssertEqual(extended?.level, .n1)
        let unleveled = AppStore.parseLevelPlanKey("extended:未分级")
        XCTAssertEqual(unleveled?.library, .extended)
        XCTAssertEqual(unleveled?.level, .unleveled)

        XCTAssertNil(AppStore.parseLevelPlanKey("N5"))
        XCTAssertNil(AppStore.parseLevelPlanKey("extended:unknown"))
        XCTAssertEqual(AppStore.library(forPlanKey: "extended:N5"), .extended)
        XCTAssertEqual(AppStore.grammarLibrary(forPlanKey: "extended:collection:c"), .extended)
        XCTAssertEqual(AppStore.grammarCollectionPlanKey(collectionID: "c", library: .extended), "extended:collection:c")
    }

    func testTodayPlanSummaryDistinguishesNoPlanFromNoTasks() {
        let noPlan = TodayPlanSummary(word: nil, grammar: nil, hasPlan: false)
        XCTAssertFalse(noPlan.hasPlan)
        XCTAssertFalse(noPlan.hasTasks)

        let planWithoutTodayTasks = TodayPlanSummary(word: nil, grammar: nil)
        XCTAssertTrue(planWithoutTodayTasks.hasPlan)
        XCTAssertFalse(planWithoutTodayTasks.hasTasks)
    }
}
