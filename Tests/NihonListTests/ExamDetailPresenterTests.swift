import Foundation
import XCTest
@testable import NihonList

final class ExamDetailPresenterTests: XCTestCase {
    private func makeExam(key: String = "N1/normal/exam1", id: String = "exam1") throws -> ExamIndexEntry {
        let json = """
        {"title":"2026年7月 N1","tag":"N1","id":"\(id)"}
        """
        var entry = try JSONDecoder().decode(ExamIndexEntry.self, from: Data(json.utf8))
        entry.key = key
        return entry
    }

    func testHostSwitchAnimationOnlyForListOverviewTransitions() throws {
        let presenter = ExamDetailPresenter()
        let exam = try makeExam()

        presenter.openOverview(exam)
        XCTAssertTrue(presenter.animatesHostSwitch)
        XCTAssertEqual(presenter.activeID, "overview:\(exam.id)")
        XCTAssertEqual(presenter.openedExams.map(\.id), [exam.id])

        presenter.start(exam, mode: .exam)
        XCTAssertFalse(presenter.animatesHostSwitch)
        XCTAssertEqual(presenter.activeID, "session:\(exam.id):\(ExamMode.exam.rawValue)")
        XCTAssertEqual(presenter.sessions.count, 1)

        // 同一试卷与模式重复进入时复用常驻做题页。
        presenter.start(exam, mode: .exam)
        XCTAssertEqual(presenter.sessions.count, 1)

        // 练习与考试模式各自保留独立做题页。
        presenter.start(exam, mode: .practice)
        XCTAssertFalse(presenter.animatesHostSwitch)
        XCTAssertEqual(presenter.sessions.count, 2)

        presenter.backToOverview(exam)
        XCTAssertFalse(presenter.animatesHostSwitch)
        XCTAssertEqual(presenter.activeID, "overview:\(exam.id)")

        presenter.close()
        XCTAssertTrue(presenter.animatesHostSwitch)
        XCTAssertNil(presenter.activeID)
    }
}
