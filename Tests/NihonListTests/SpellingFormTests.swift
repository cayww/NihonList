import Foundation
import XCTest
@testable import NihonList

final class SpellingFormTests: XCTestCase {
    private func makeWord(w: String, k: String) throws -> VocabWord {
        let json = "{\"id\":\"test\",\"w\":\"\(w)\",\"k\":\"\(k)\",\"m\":\"吃\",\"l\":\"N5\"}"
        return try JSONDecoder().decode(VocabWord.self, from: Data(json.utf8))
    }

    func testKanaAndJapaneseTargets() throws {
        let word = try makeWord(w: "食べる", k: "たべる")
        XCTAssertEqual(SpellingForm.kana.targetText(for: word), "たべる")
        XCTAssertEqual(SpellingForm.kana.targetCharacters(for: word), ["た", "べ", "る"])
        XCTAssertEqual(SpellingForm.japanese.targetText(for: word), "食べる")
        XCTAssertEqual(SpellingForm.japanese.targetCharacters(for: word), ["食", "べ", "る"])
    }

    func testGrammarTargetCharacters() {
        XCTAssertEqual(
            SpellingForm.kana.targetCharacters(kana: "お", japanese: "お∼ください"),
            ["お"]
        )
        XCTAssertEqual(
            SpellingForm.japanese.targetCharacters(kana: "お", japanese: "お∼ください"),
            ["お", "∼", "く", "だ", "さ", "い"]
        )
    }

    func testKanaOnlyWordStaysKanaInJapaneseForm() throws {
        let word = try makeWord(w: "あげる", k: "あげる")
        XCTAssertEqual(SpellingForm.japanese.targetText(for: word), "あげる")
    }

    func testTypedAnswerNormalization() {
        XCTAssertEqual(SpellingForm.kana.normalizedAnswer(" タ ベ ル "), "たべる")
        XCTAssertEqual(SpellingForm.japanese.normalizedAnswer("食 べる"), "食べる")
        XCTAssertEqual(SpellingForm.kana.normalizedAnswer("～か"), "か")
        XCTAssertEqual(SpellingForm.japanese.normalizedAnswer("お∼ください"), "おください")
        XCTAssertEqual(SpellingForm.japanese.normalizedAnswer("う_"), "う")
        XCTAssertEqual(SpellingForm.japanese.normalizedAnswer("“あります”和“います”"), "\"あります\"和\"います\"")
        XCTAssertEqual(
            SpellingForm.japanese.targetCharacters(kana: "とちゅう", japanese: "途中"),
            ["途", "中"]
        )
        XCTAssertEqual(
            SpellingForm.kana.targetCharacters(kana: "とちゅう", japanese: "途中"),
            ["と", "ち", "ゅ", "う"]
        )
    }
}
