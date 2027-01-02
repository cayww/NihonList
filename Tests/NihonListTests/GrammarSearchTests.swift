import Foundation
import XCTest
@testable import NihonList

final class GrammarSearchTests: XCTestCase {
    private func makePoint(meaning: String = "表示某种含义", attention: String = "") -> GrammarPoint {
        GrammarPoint(
            id: "test",
            pattern: "〜テスト",
            level: "N3",
            kana: "てすと",
            category: "文法",
            meaning: meaning,
            basis: "",
            similar: [],
            senses: [
                GrammarSense(
                    meaning: "测试含义",
                    jpMeaning: "",
                    connection: "名词＋テスト",
                    category: "文法",
                    explainCN: "测试说明",
                    explainJP: "",
                    attentionCN: attention,
                    attentionJP: "",
                    examples: []
                )
            ],
            comparisons: []
        )
    }

    func testGrammarFieldsIncludeAttentionText() {
        let point = makePoint(attention: "注意：前项不能是过去时。")
        let fields = StudySearchEngine.grammarFields(point)

        XCTAssertTrue(fields.contains("注意：前项不能是过去时。"))
        XCTAssertTrue(fields.contains("测试说明"))
        XCTAssertTrue(fields.contains("名词＋テスト"))
    }

    func testGrammarSearchTextIncludesAttentionText() {
        let point = makePoint(attention: "只用于否定句。")
        let normalized = point.searchText

        XCTAssertTrue(normalized.contains(SearchTextNormalizer.normalize("只用于否定句。")))
        XCTAssertTrue(normalized.contains(SearchTextNormalizer.normalize("测试说明")))
    }

    func testGrammarSearchTextCombinesCustomMeaningForExactAndFuzzy() {
        let point = makePoint()
        let customMeaning = "自定义释义：用于测试模糊搜索"

        let exact = GrammarSearchText.combined(
            base: point.searchText,
            customMeaning: customMeaning,
            defaultMeaning: point.displayMeaning
        )
        let fuzzy = GrammarSearchText.combined(
            base: point.fuzzySearchText,
            customMeaning: customMeaning,
            defaultMeaning: point.displayMeaning
        )

        XCTAssertTrue(exact.contains(SearchTextNormalizer.normalize(customMeaning)))
        XCTAssertTrue(fuzzy.contains(SearchTextNormalizer.normalize(customMeaning)))
        XCTAssertEqual(
            GrammarSearchText.combined(
                base: point.fuzzySearchText,
                customMeaning: point.displayMeaning,
                defaultMeaning: point.displayMeaning
            ),
            point.fuzzySearchText
        )
    }
}