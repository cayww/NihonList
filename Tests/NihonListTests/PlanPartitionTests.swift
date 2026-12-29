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
        XCTAssertEqual(PlanPartition.actualListCount(total: 700, listCount: 33), 33)
        XCTAssertEqual(PlanPartition.actualListCount(total: 700, listCount: 14), 14)
        XCTAssertEqual(PlanPartition.actualListCount(total: 28_000, listCount: 560), 560)
        XCTAssertEqual(PlanPartition.actualListCount(total: 11, listCount: 10), 10)
        XCTAssertEqual(PlanPartition.actualListCount(total: 0, listCount: 10), 0)
    }

    func testBalancedSizesMatchChosenListCount() {
        let sizes700 = PlanPartition.balancedSizes(total: 700, listCount: 33)
        XCTAssertEqual(sizes700.count, 33)
        XCTAssertEqual(sizes700.reduce(0, +), 700)
        XCTAssertEqual(sizes700.max(), PlanPartition.perList(total: 700, listCount: 33))
        XCTAssertEqual(sizes700.max()! - sizes700.min()!, 1)

        XCTAssertEqual(PlanPartition.balancedSizes(total: 11, listCount: 10), [2, 1, 1, 1, 1, 1, 1, 1, 1, 1])
        XCTAssertEqual(PlanPartition.balancedSizes(total: 5, listCount: 10), [1, 1, 1, 1, 1])
        XCTAssertEqual(PlanPartition.balancedSizes(total: 0, listCount: 10), [])

        for total in [5, 11, 30, 200, 700, 10_000, 28_000] {
            let range = PlanPartition.listCountRange(total: total)
            for n in [range.lowerBound, range.upperBound] {
                let sizes = PlanPartition.balancedSizes(total: total, listCount: n)
                XCTAssertEqual(sizes.count, PlanPartition.actualListCount(total: total, listCount: n))
                XCTAssertEqual(sizes.reduce(0, +), total)
                XCTAssertTrue(sizes.allSatisfy { $0 > 0 })
            }
        }
    }

    func testPerListChoicesAlwaysContainCurrentPerList() {
        for total in [5, 11, 30, 700, 28_000] {
            let range = PlanPartition.listCountRange(total: total)
            let middle = (range.lowerBound + range.upperBound) / 2
            for n in [range.lowerBound, middle, range.upperBound] {
                let choices = PlanPartition.perListChoices(total: total, listCount: n)
                XCTAssertEqual(choices, choices.sorted())
                XCTAssertTrue(
                    choices.contains(PlanPartition.perList(total: total, listCount: n)),
                    "total=\(total), n=\(n)"
                )
            }
        }
        XCTAssertEqual(PlanPartition.perListChoices(total: 0, listCount: 1), [0])
    }

    func testSmallContentAndEmptyTotalsAreClamped() {
        XCTAssertEqual(PlanPartition.listCountRange(total: 0), 1...1)
        XCTAssertEqual(PlanPartition.defaultListCount(total: 0), 1)
        XCTAssertEqual(PlanPartition.perList(total: 0, listCount: 1), 0)

        // 小体量内容不再被钳成固定 10 组
        XCTAssertEqual(PlanPartition.listCountRange(total: 30), 1...30)
        XCTAssertEqual(PlanPartition.defaultListCount(total: 30), 1)
        XCTAssertTrue(PlanPartition.perListOptions(total: 30).count > 1)

        XCTAssertEqual(PlanPartition.listCountRange(total: 5), 1...5)
        XCTAssertEqual(PlanPartition.defaultListCount(total: 5), 1)
        XCTAssertEqual(PlanPartition.perList(total: 5, listCount: 5), 1)
    }

    func testN5Grammar140ItemsHasFlexibleGroupChoices() {
        let total = 140
        let range = PlanPartition.listCountRange(total: total)
        XCTAssertEqual(range, 1...28)
        // 语法默认每组 20 条 -> 7 组
        XCTAssertEqual(PlanPartition.defaultListCount(total: total, targetPerList: 20), 7)
        let choices = PlanPartition.perListOptions(total: total)
        XCTAssertTrue(choices.count >= 5, "N5 语法应有多个每组条数可选，实际 \(choices)")
        XCTAssertTrue(choices.contains(10))
        XCTAssertTrue(choices.contains(20))
        // 每个可选组数都能均衡生成对应数量非空分组
        for n in range {
            let sizes = PlanPartition.balancedSizes(total: total, listCount: n)
            XCTAssertEqual(sizes.count, n)
            XCTAssertEqual(sizes.reduce(0, +), total)
            XCTAssertTrue(sizes.allSatisfy { $0 > 0 })
        }
        // 大词书范围保持不变
        XCTAssertEqual(PlanPartition.listCountRange(total: 700), 10...35)
        XCTAssertEqual(PlanPartition.listCountRange(total: 1_000), 10...50)
    }

    func testNoSingleOptionCollapseAcrossTotalsAndBoundaryContinuity() {
        // 10 条以上不应再出现「只能选唯一一个组数」的塌缩
        for total in 10...1_500 {
            let range = PlanPartition.listCountRange(total: total)
            XCTAssertGreaterThan(range.lowerBound, 0)
            XCTAssertGreaterThanOrEqual(range.upperBound, range.lowerBound)
            if total >= 10 {
                XCTAssertGreaterThan(range.upperBound, range.lowerBound, "total=\(total) collapsed to \(range)")
            }
            for option in PlanPartition.perListOptions(total: total, targetPerList: 20) {
                let count = PlanPartition.listCount(forPerList: option, total: total)
                XCTAssertEqual(PlanPartition.perList(total: total, listCount: count), option, "total=\(total), option=\(option)")
            }
        }
        // 200 条不再有 10...10 限制
        XCTAssertEqual(PlanPartition.listCountRange(total: 200), 2...40)
        XCTAssertEqual(PlanPartition.listCountRange(total: 199), 2...39)
    }
}
