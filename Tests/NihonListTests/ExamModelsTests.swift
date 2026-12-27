import Foundation
import XCTest
@testable import NihonList

final class ExamModelsTests: XCTestCase {
    func testExamPlainTextCleansRubyFallbackAndControlCharacters() {
        XCTAssertEqual(
            examPlainText("<ruby>漢字<rp>(</rp><rt>かんじ</rt><rp>)</rp></ruby>"),
            "漢字かんじ"
        )
        XCTAssertEqual(examPlainText("A\u{0001}B"), "A B")
        XCTAssertEqual(examPlainText("A\u{200B}B"), "AB")
        XCTAssertEqual(examPlainText("&#9315;&#x25CF;"), "④●")
    }

    private func examPlainString(_ attributed: AttributedString) -> String {
        attributed.characters.map { String($0) }.joined()
    }

    private func examUnderlinedString(_ attributed: AttributedString) -> String {
        attributed.runs.compactMap { run -> String? in
            guard run.underlineStyle == .single else { return nil }
            return attributed[run.range].characters.map { String($0) }.joined()
        }.joined()
    }

    func testExamAttributedTextPreservesUnderlinedSpaces() {
        let attributed = examAttributedText("<u>漢&nbsp;&nbsp;字</u>")
        XCTAssertEqual(examPlainString(attributed), "漢  字")
        XCTAssertEqual(examUnderlinedString(attributed), "漢  字")
        XCTAssertEqual(examAttributedText("<u>&nbsp;★&nbsp;</u>に入る").characters.map { String($0) }.joined(), " ★ に入る")
        XCTAssertEqual(examUnderlinedString(examAttributedText("<u>&nbsp;★&nbsp;</u>に入る")), " ★ ")
    }

    func testExamAttributedTextStripsAdjacentUnderlineCloseMarkers() {
        let raw = "<u></u>きのう\u{3000}たなかさんに\u{3000}<u>話</u><u>しました</u>。&nbsp;"
        let attributed = examAttributedText(raw)
        let plain = examPlainString(attributed)

        XCTAssertEqual(plain, "きのう たなかさんに 話しました。")
        XCTAssertFalse(plain.contains("\u{E001}"))
        XCTAssertFalse(plain.contains("/U"))

        XCTAssertEqual(examUnderlinedString(attributed), "話しました")
        XCTAssertEqual(attributed.runs.filter { $0.underlineStyle == .single }.count, 1)
    }

    func testExamAttributedTextHandlesMalformedUnderlineMarkup() {
        let strayClose = examAttributedText("山本さんは</u><u>優</u><u></u><u>秀</u>な社員だ。")
        XCTAssertEqual(examPlainString(strayClose), "山本さんは優秀な社員だ。")
        XCTAssertEqual(examUnderlinedString(strayClose), "優秀")

        let nested = examAttributedText("①<u><u> そのこと</u></u>とは何か。")
        XCTAssertEqual(examPlainString(nested), "① そのこととは何か。")
        XCTAssertEqual(examUnderlinedString(nested), " そのこと")

        let unclosed = examAttributedText("A<u>重点")
        XCTAssertEqual(examPlainString(unclosed), "A重点")
        XCTAssertEqual(examUnderlinedString(unclosed), "重点")

        let attributes = examAttributedText("A<U CLASS=\"mark\">重点</U>B")
        XCTAssertEqual(examPlainString(attributes), "A重点B")
        XCTAssertEqual(examUnderlinedString(attributes), "重点")
    }

    func testExamSingleLineMergesBreaks() {
        XCTAssertEqual(examSingleLine("あ<br>い"), "あ い")
        XCTAssertEqual(examSingleLine("<u>話</u><br><u>しました</u>"), "話 しました")
    }

    func testBackupArchiveRoundTrip() throws {
        let suite = "ExamModelsTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var settings = AppSettings(defaults: defaults)
        settings.animationsEnabled = false
        settings.hapticFeedbackEnabled = false
        settings.displayMode = .japaneseOnly
        settings.reminderEnabled = true
        settings.reminderHour = 7
        settings.reminderMinute = 30

        let snapshot = ExamSessionSnapshot(
            answers: ["q1": 2],
            remainingSeconds: 1200,
            currentQuestionID: "q1",
            scrollRowID: "q-q1",
            expandedCategories: ["grammar"]
        )
        let archive = BackupArchive(
            state: PersistedState(),
            examAnswers: ["exam": ["q1": 1]],
            examSessions: ["exam": snapshot],
            settings: settings.snapshot
        )
        let data = try JSONEncoder().encode(archive)
        let decoded = try JSONDecoder().decode(BackupArchive.self, from: data)
        XCTAssertEqual(decoded.examSessions["exam"], Optional(snapshot))
        XCTAssertEqual(decoded.examAnswers["exam"]?["q1"] ?? -1, 1)
        XCTAssertEqual(decoded.settings, settings.snapshot)
        XCTAssertFalse(decoded.settings.animationsEnabled)
        XCTAssertFalse(decoded.settings.hapticFeedbackEnabled)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "examSessions")
        let incompleteData = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(BackupArchive.self, from: incompleteData))
    }

}
