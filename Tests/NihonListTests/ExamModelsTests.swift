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

    func testExamAttributedTextPreservesUnderlinedSpaces() {
        let attributed = examAttributedText("<u>漢&nbsp;&nbsp;字</u>")
        XCTAssertEqual(attributed.characters.map { String($0) }.joined(), "漢  字")
    }

    func testExamAttributedTextStripsAdjacentUnderlineCloseMarkers() {
        let raw = "<u></u>きのう\u{3000}たなかさんに\u{3000}<u>話</u><u>しました</u>。&nbsp;"
        let attributed = examAttributedText(raw)
        let plain = attributed.characters.map { String($0) }.joined()

        XCTAssertEqual(plain, "きのう たなかさんに 話しました。")
        XCTAssertFalse(plain.contains("\u{E001}"))
        XCTAssertFalse(plain.contains("/U"))

        let underlined = attributed.runs.compactMap { run -> String? in
            guard run.underlineStyle == .single else { return nil }
            return attributed[run.range].characters.map { String($0) }.joined()
        }.joined()
        XCTAssertEqual(underlined, "話しました")
    }

    func testExamSingleLineMergesBreaks() {
        XCTAssertEqual(examSingleLine("あ<br>い"), "あ い")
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
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(BackupArchive.self, from: legacyData))
    }

}
