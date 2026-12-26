import XCTest
@testable import NihonList

final class ExamPausedSessionBadgeTests: XCTestCase {
    private func snapshot() -> ExamSessionSnapshot {
        ExamSessionSnapshot(
            answers: ["q1": 1],
            remainingSeconds: 1200,
            currentQuestionID: "q1",
            scrollRowID: "q-q1",
            expandedCategories: ["grammar"]
        )
    }

    @MainActor
    func testIsPausedFollowsDeliveredSessionCollection() {
        let value = snapshot()

        XCTAssertFalse(ExamPausedSessionBadge.isPaused(examID: "exam-1", in: [:]))
        XCTAssertTrue(ExamPausedSessionBadge.isPaused(examID: "exam-1", in: ["exam-1": value]))
        XCTAssertFalse(ExamPausedSessionBadge.isPaused(examID: "exam-2", in: ["exam-1": value]))
        XCTAssertFalse(ExamPausedSessionBadge.isPaused(examID: "", in: ["": value]))
        XCTAssertFalse(ExamPausedSessionBadge.isPaused(examID: "exam-1", in: [:]))
    }
}