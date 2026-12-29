import XCTest
@testable import NihonList

final class PlanPartitionTests: XCTestCase {
    func testLargeWordBookUsesManyListsInsteadOfFortyHugeOnes() {
        let total = 28_000
        let range = PlanPartition.listCountRange(total: total)
        XCTAssertEqual(range.lowerBound, 187)
        XCTAssertEqual(range.upperBound, 600)
        XCTAssertEqual(PlanPartition.defaultListCount(total: total), 560)
        XCTAssertEqual(PlanPartition.perListOptions(total: total), [47, 50, 80, 100, 150])
        XCTAssertEqual(PlanPartition.perList(total: total, listCount: 560), 50)
    }

    func testMediumWordBookRangeAndDefault() {
        let total = 1_000
        let range = PlanPartition.listCountRange(total: total)
        XCTAssertEqual(range.lowerBound, 10)
        XCTAssertEqual(range.upperBound, 50)
        XCTAssertEqual(PlanPartition.defaultListCount(total: total), 20)
        XCTAssertEqual(PlanPartition.perListOptions(total: total), [20, 30, 50, 77, 100])
    }

    func testStandardLevelBookStaysCloseToPreviousDefault() {
        let total = 700
        let range = PlanPartition.listCountRange(total: total)
        XCTAssertEqual(range.lowerBound, 10)
        XCTAssertEqual(range.upperBound, 35)
        XCTAssertEqual(PlanPartition.defaultListCount(total: total), 14)
        XCTAssertEqual(PlanPartition.perListOptions(total: total), [20, 30, 50, 70])
    }

    func testEveryPerListOptionRoundTripsThroughListCount() {
        for total in [200, 700, 2_800, 10_000, 28_000] {
            let range = PlanPartition.listCountRange(total: total)
            for option in PlanPartition.perListOptions(total: total) {
                let count = PlanPartition.listCount(forPerList: option, total: total)
                XCTAssertTrue(range.contains(count), "total=\(total), option=\(option)")
                XCTAssertEqual(PlanPartition.perList(total: total, listCount: count), option, "total=\(total)")
            }
        }
    }

    func testClampedListCountAndActualListCount() {
        XCTAssertEqual(PlanPartition.clampedListCount(5, total: 700), 10)
        XCTAssertEqual(PlanPartition.clampedListCount(99, total: 700), 35)
        XCTAssertEqual(PlanPartition.clampedListCount(14, total: 700), 14)
        XCTAssertEqual(PlanPartition.clampedListCount(120, total: 28_000), 187)
        XCTAssertEqual(PlanPartition.clampedListCount(700, total: 28_000), 600)
        XCTAssertEqual(PlanPartition.clampedListCount(10, total: 0), 1)
        XCTAssertEqual(PlanPartition.actualListCount(total: 700, listCount: 33), 32)
        XCTAssertEqual(PlanPartition.actualListCount(total: 700, listCount: 14), 14)
        XCTAssertEqual(PlanPartition.actualListCount(total: 28_000, listCount: 560), 560)
        XCTAssertEqual(PlanPartition.actualListCount(total: 0, listCount: 10), 0)
    }

    func testSmallContentAndEmptyTotalsAreClamped() {
        XCTAssertEqual(PlanPartition.listCountRange(total: 0), 1...1)
        XCTAssertEqual(PlanPartition.defaultListCount(total: 0), 1)
        XCTAssertEqual(PlanPartition.perList(total: 0, listCount: 1), 0)

        XCTAssertEqual(PlanPartition.listCountRange(total: 30), 10...10)
        XCTAssertEqual(PlanPartition.defaultListCount(total: 30), 10)
        XCTAssertEqual(PlanPartition.perListOptions(total: 30), [3])

        XCTAssertEqual(PlanPartition.listCountRange(total: 5), 5...5)
        XCTAssertEqual(PlanPartition.defaultListCount(total: 5), 5)
        XCTAssertEqual(PlanPartition.perList(total: 5, listCount: 5), 1)
    }
}
