import Foundation
import XCTest
@testable import NihonList

final class ExamNoteResolverTests: XCTestCase {
    func testParseKeySplitsExamIDAndNestedQuestionID() {
        let parsed = ExamNoteResolver.parseKey("exam:N1/normal/abc:q:1")
        XCTAssertEqual(parsed?.examID, "N1/normal/abc")
        XCTAssertEqual(parsed?.questionID, "q:1")
    }

    func testParseKeyRejectsNonExamAndEmptyParts() {
        XCTAssertNil(ExamNoteResolver.parseKey("word:abc"))
        XCTAssertNil(ExamNoteResolver.parseKey("exam::q1"))
        XCTAssertNil(ExamNoteResolver.parseKey("exam:abc"))
        XCTAssertNil(ExamNoteResolver.parseKey("exam:abc:"))
    }
}
