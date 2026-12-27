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

    func testExamSingleLineMergesBreaks() {
        XCTAssertEqual(examSingleLine("あ<br>い"), "あ い")
    }

    func testBackupArchiveRoundTripAndLegacyCompatibility() throws {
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
        XCTAssertEqual(decoded.settings, Optional(settings.snapshot))
        XCTAssertEqual(decoded.settings?.animationsEnabled, Optional(false))
        XCTAssertEqual(decoded.settings?.hapticFeedbackEnabled, Optional(false))

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "examSessions")
        let legacyData = try JSONSerialization.data(withJSONObject: object)
        XCTAssertThrowsError(try JSONDecoder().decode(BackupArchive.self, from: legacyData))

        // 更早的备份没有 settings 字段：仍应能恢复学习数据，配置由调用方回退到默认值。
        var preSettingsObject = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        preSettingsObject.removeValue(forKey: "settings")
        let preSettingsData = try JSONSerialization.data(withJSONObject: preSettingsObject)
        let preSettingsDecoded = try JSONDecoder().decode(BackupArchive.self, from: preSettingsData)
        XCTAssertNil(preSettingsDecoded.settings)
        XCTAssertEqual(preSettingsDecoded.examSessions["exam"], Optional(snapshot))

        // 上一版备份带有 settings，但还没有界面动画 / 震动反馈字段：解码后应用时回退为开启。
        var preSwitchObject = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var preSwitchSettings = try XCTUnwrap(preSwitchObject["settings"] as? [String: Any])
        preSwitchSettings.removeValue(forKey: "animationsEnabled")
        preSwitchSettings.removeValue(forKey: "hapticFeedbackEnabled")
        preSwitchObject["settings"] = preSwitchSettings
        let preSwitchData = try JSONSerialization.data(withJSONObject: preSwitchObject)
        let preSwitchDecoded = try JSONDecoder().decode(BackupArchive.self, from: preSwitchData)
        XCTAssertNil(preSwitchDecoded.settings?.animationsEnabled)
        XCTAssertNil(preSwitchDecoded.settings?.hapticFeedbackEnabled)
        let targetSuite = "ExamModelsTests-target-\(UUID().uuidString)"
        let targetDefaults = try XCTUnwrap(UserDefaults(suiteName: targetSuite))
        defer { targetDefaults.removePersistentDomain(forName: targetSuite) }
        AppSettings.apply(try XCTUnwrap(preSwitchDecoded.settings), defaults: targetDefaults)
        XCTAssertTrue(AppSettings(defaults: targetDefaults).animationsEnabled)
        XCTAssertTrue(AppSettings(defaults: targetDefaults).hapticFeedbackEnabled)
    }
}
