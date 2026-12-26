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
}