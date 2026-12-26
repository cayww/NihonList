import Foundation
import XCTest
@testable import NihonList

final class GrammarSpeechTests: XCTestCase {
    // MARK: - patternText

    func testPatternTextRemovesAnnotationsAndPlaceholders() {
        XCTAssertEqual(GrammarSpeech.patternText("お(ご)〜"), "お")
        XCTAssertEqual(GrammarSpeech.patternText("が(格助词)"), "が")
        XCTAssertEqual(GrammarSpeech.patternText("の（格助词）"), "の")
        XCTAssertEqual(GrammarSpeech.patternText("この•その•あの•どの"), "このそのあのどの")
        XCTAssertEqual(GrammarSpeech.patternText("Vて+ N1"), "て")
        XCTAssertEqual(GrammarSpeech.patternText("あまり〜ない"), "あまりない")
    }

    func testPatternTextSplitsAlternativesWithComma() {
        XCTAssertEqual(GrammarSpeech.patternText("ください/くださいませんか"), "ください、くださいませんか")
        XCTAssertEqual(GrammarSpeech.patternText("〜ておく／ておく"), "ておく、ておく")
        XCTAssertEqual(GrammarSpeech.patternText("  お / ご  "), "お、ご")
    }

    func testPatternTextReturnsNilWhenNothingSpokenRemains() {
        XCTAssertNil(GrammarSpeech.patternText("〜"))
        XCTAssertNil(GrammarSpeech.patternText("N1"))
        XCTAssertNil(GrammarSpeech.patternText("   "))
    }

    // MARK: - exampleText

    func testExampleTextStripsHighlightTagsAndNonJapaneseLines() {
        XCTAssertEqual(GrammarSpeech.exampleText("<hi>学生</hi>です。\n这是中文对白"), "学生です。")
        XCTAssertEqual(GrammarSpeech.exampleText("  「はい」と答える  "), "「はい」と答える")
    }

    func testExampleTextStripsSpeakerLabelsAtLineStartAndInsideSentence() {
        // 行首标签
        XCTAssertEqual(
            GrammarSpeech.exampleText("A:お体はいかがですか。\nB：おかげさまで、元気になりました。"),
            "お体はいかがですか。\nおかげさまで、元気になりました。"
        )
        // 句中出现或连在一行的标签（预生成音频的朗读文本同样会去掉）
        XCTAssertEqual(
            GrammarSpeech.exampleText("Ａ：もしもし、夏子さん、もう見た？Ｂ：あ、ごめんなさい。"),
            "もしもし、夏子さん、もう見た？あ、ごめんなさい。"
        )
        XCTAssertEqual(
            GrammarSpeech.exampleText("今、いちばんほしいものは何ですか。Ｂ：そうですね。"),
            "今、いちばんほしいものは何ですか。そうですね。"
        )
    }

    func testExampleTextReturnsNilForKanjiOnlyOrEmpty() {
        XCTAssertNil(GrammarSpeech.exampleText("風邪気味。"))
        XCTAssertNil(GrammarSpeech.exampleText("専門家"))
        XCTAssertNil(GrammarSpeech.exampleText("   \n  "))
    }
}
