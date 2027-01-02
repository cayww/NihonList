import Foundation
import PencilKit
import UIKit
import XCTest
@testable import NihonList

final class NoteEditingTests: XCTestCase {
    @MainActor
    func testNormalizedNoteTagsSplitsOnEnumerationComma() {
        XCTAssertEqual(
            AppStore.normalizedNoteTags(["日语、N2，#考试 日语"]),
            ["日语", "N2", "考试"]
        )
    }

    func testNormalizedTitleCollapsesWhitespaceAndTruncates() {
        XCTAssertEqual(UserNote.normalizedTitle("  语法\n  复习   笔记 "), "语法 复习 笔记")
        XCTAssertEqual(UserNote.normalizedTitle(String(repeating: "あ", count: 60)).count, UserNote.titleMaxLength)
    }

    func testAutoTitleFallsBackFromContentToHandwritingThenDate() {
        let date = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(
            UserNote.autoTitle(content: "## 标题\n正文", handwritingOCRText: "手写", hasInk: true, createdAt: date),
            "标题"
        )
        XCTAssertEqual(
            UserNote.autoTitle(content: "", handwritingOCRText: "手写第一行\n第二行", hasInk: true, createdAt: date),
            "手写第一行"
        )
        XCTAssertTrue(
            UserNote.autoTitle(content: "", handwritingOCRText: nil, hasInk: true, createdAt: date)
                .hasPrefix("手写笔记 · ")
        )
        XCTAssertEqual(
            UserNote.autoTitle(content: "", handwritingOCRText: nil, hasInk: false, createdAt: date),
            "未命名笔记"
        )
    }

    @MainActor
    func testSetNotePersistsPageCountAndClearsWithoutInk() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "word:テスト"
        let ink = Data([0x01, 0x02])

        store.setNote("笔记", inkData: ink, for: key, handwritingPageCount: 3)
        let saved = try XCTUnwrap(store.state.notes?[key])
        XCTAssertEqual(saved.handwritingPageCount, 3)

        Thread.sleep(forTimeInterval: 0.02)
        store.setNote("笔记", inkData: ink, for: key, handwritingPageCount: 3)
        XCTAssertEqual(store.state.notes?[key], saved)

        store.setNote("笔记", inkData: Data(), for: key, handwritingPageCount: 3)
        let cleared = try XCTUnwrap(store.state.notes?[key])
        XCTAssertNil(cleared.inkData)
        XCTAssertNil(cleared.handwritingPageCount)
    }

    @MainActor
    func testNoteMutationsReportWhetherNoteStillExists() {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "custom:return-value"
        let empty = { store.setCustomNote(
            key: key,
            title: "  ",
            content: "\n",
            inkData: nil,
            tags: [],
            isPinned: false,
            paperStyle: .blank
        ) }
        XCTAssertFalse(empty())
        XCTAssertTrue(store.setCustomNote(
            key: key,
            title: "标题",
            content: "",
            inkData: nil,
            tags: [],
            isPinned: false,
            paperStyle: .blank
        ))
        XCTAssertNotNil(store.state.notes?[key])
        // 无变化保存仍表示笔记存在。
        XCTAssertTrue(store.setCustomNote(
            key: key,
            title: "标题",
            content: "",
            inkData: nil,
            tags: [],
            isPinned: false,
            paperStyle: .blank
        ))
        XCTAssertFalse(empty())
        XCTAssertNil(store.state.notes?[key])

        let wordKey = "word:return-value"
        XCTAssertFalse(store.setNote("  ", inkData: nil, for: wordKey))
        XCTAssertTrue(store.setNote("笔记", inkData: nil, for: wordKey))
        XCTAssertTrue(store.setNote("笔记", inkData: nil, for: wordKey))
        XCTAssertFalse(store.setNote("", inkData: nil, for: wordKey))
        XCTAssertNil(store.state.notes?[wordKey])
    }

    @MainActor
    func testSetCustomNotePersistsPageCountAndTags() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "custom:page-count"
        let ink = Data([0x03])

        store.setCustomNote(
            key: key,
            title: "标题",
            content: "正文",
            inkData: ink,
            tags: ["日语、N2"],
            isPinned: false,
            paperStyle: .ruled,
            paperDensity: .standard,
            handwritingPageCount: 2
        )
        let saved = try XCTUnwrap(store.state.notes?[key])
        XCTAssertEqual(saved.handwritingPageCount, 2)
        XCTAssertEqual(saved.effectiveTags, ["日语", "N2"])

        store.setCustomNote(
            key: key,
            title: "标题",
            content: "正文",
            inkData: ink,
            tags: ["日语", "N2"],
            isPinned: false,
            paperStyle: .ruled,
            paperDensity: .standard,
            handwritingPageCount: 4
        )
        XCTAssertEqual(store.state.notes?[key]?.handwritingPageCount, 4)

        store.setCustomNote(
            key: key,
            title: "标题",
            content: "正文",
            inkData: nil,
            tags: [],
            isPinned: false,
            paperStyle: .ruled,
            paperDensity: .standard,
            handwritingPageCount: 4
        )
        XCTAssertNil(store.state.notes?[key]?.handwritingPageCount)
    }

    func testDeferredPublishStillProvidesPersistedInkImmediately() {
        let ink = NoteInkStore(data: Data(), pageCount: 3)
        let latest = Data([0x01, 0x02])

        ink.update(latest, deferPublish: true)

        XCTAssertTrue(ink.isEmpty)
        XCTAssertEqual(ink.persistedInkData, latest)
        XCTAssertEqual(ink.persistedPageCount, 3)
    }

    func testPersistedInkIsNilWithoutData() {
        let ink = NoteInkStore(data: Data(), pageCount: 3)
        XCTAssertNil(ink.persistedInkData)
        XCTAssertNil(ink.persistedPageCount)
    }

    func testUserNotePageCountCodableRoundTrip() throws {
        var note = UserNote(content: "正文", createdAt: Date(timeIntervalSince1970: 100), updatedAt: Date(timeIntervalSince1970: 200))
        note.handwritingPageCount = 5

        let data = try JSONEncoder().encode(note)
        let decoded = try JSONDecoder().decode(UserNote.self, from: data)

        XCTAssertEqual(decoded.handwritingPageCount, 5)
        XCTAssertEqual(decoded.content, "正文")
    }

    @MainActor
    func testHandwritingOCRResultPersistsAndClearsWhenInkChanges() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "word:OCR"
        let firstInk = Data([0x01, 0x02])
        let firstHash = HandwritingOCRService.inkHash(for: firstInk)
        store.setNote("笔记", inkData: firstInk, for: key, handwritingPageCount: 2)
        let before = try XCTUnwrap(store.state.notes?[key])

        let line = NoteHandwritingLine(
            text: "にほんご",
            page: 1,
            x: 0.1,
            y: 0.2,
            width: 0.4,
            height: 0.05,
            confidence: 0.9
        )
        let result = HandwritingOCRResult(
            text: "にほんご",
            lines: [line],
            inkHash: firstHash,
            version: HandwritingOCRService.recognitionVersion,
            recognizedAt: Date()
        )
        store.applyHandwritingOCRResult(result, for: key)

        let recognized = try XCTUnwrap(store.state.notes?[key])
        XCTAssertEqual(recognized.handwritingOCRText, "にほんご")
        XCTAssertEqual(recognized.handwritingOCRLines, [line])
        XCTAssertEqual(recognized.handwritingOCRInkHash, firstHash)
        XCTAssertEqual(recognized.updatedAt, before.updatedAt)
        XCTAssertTrue(recognized.hasSearchableHandwriting)

        // 只改文字、不换墨迹时保留已识别结果。
        store.setNote("补充文字", inkData: firstInk, for: key, handwritingPageCount: 2)
        XCTAssertEqual(store.state.notes?[key]?.handwritingOCRText, "にほんご")

        // 墨迹变化后旧识别结果必须失效，等待重新识别。
        let secondInk = Data([0x03, 0x04])
        store.setNote("补充文字", inkData: secondInk, for: key, handwritingPageCount: 2)
        let updated = try XCTUnwrap(store.state.notes?[key])
        XCTAssertNil(updated.handwritingOCRText)
        XCTAssertNil(updated.handwritingOCRLines)
        XCTAssertNil(updated.handwritingOCRUserCorrected)
        XCTAssertNil(updated.handwritingOCRInkHash)
        XCTAssertNil(updated.handwritingOCRVersion)
        XCTAssertNil(updated.handwritingOCRUpdatedAt)
    }

    @MainActor
    func testHandwritingOCRRejectsStaleInkHash() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "custom:ocr-stale"
        let ink = Data([0x05])
        store.setCustomNote(
            key: key,
            title: "标题",
            content: "",
            inkData: ink,
            tags: [],
            isPinned: false,
            paperStyle: .blank,
            handwritingPageCount: 1
        )
        let stale = HandwritingOCRResult(
            text: "旧结果",
            lines: [],
            inkHash: "not-current",
            version: HandwritingOCRService.recognitionVersion,
            recognizedAt: Date()
        )
        store.applyHandwritingOCRResult(stale, for: key)
        XCTAssertNil(store.state.notes?[key]?.handwritingOCRText)
    }

    func testHandwritingOCRLineMapsBackToDrawingRect() {
        let layout = HandwritingImageRenderer.Layout(
            drawing: PKDrawing(),
            pageOrigin: CGPoint(x: -10, y: -5),
            pageWidth: 200,
            pageHeight: 300,
            displayScale: 0.5,
            totalDisplayHeight: 150
        )
        let line = NoteHandwritingLine(
            text: "にほんご",
            page: 1,
            x: 0.1,
            y: 0.2,
            width: 0.3,
            height: 0.1,
            confidence: 0.9
        )

        let rect = layout.drawingRect(for: line)

        XCTAssertEqual(rect.minX, 10, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 55, accuracy: 0.001)
        XCTAssertEqual(rect.width, 60, accuracy: 0.001)
        XCTAssertEqual(rect.height, 30, accuracy: 0.001)
    }

    func testHandwritingSearchPrioritizesLinesWithAllTokens() {
        let line1 = NoteHandwritingLine(text: "にほんご", page: 1, x: 0, y: 0, width: 0.2, height: 0.05, confidence: 0.9)
        let line2 = NoteHandwritingLine(text: "べんきょう", page: 1, x: 0, y: 0.1, width: 0.2, height: 0.05, confidence: 0.9)

        XCTAssertEqual(
            HandwritingOCRSearch.matchingLines(in: [line1, line2], query: "にほんご"),
            [line1]
        )
        XCTAssertEqual(
            HandwritingOCRSearch.matchingLines(in: [line1, line2], query: "にほん べんきょう"),
            [line1, line2]
        )
        XCTAssertTrue(HandwritingOCRSearch.matchingLines(in: [line1, line2], query: "").isEmpty)
    }

    func testHandwritingSearchMatchesAlternativesAndFuzzyForMultiCharacterQuery() {
        let lineWithAlternative = NoteHandwritingLine(
            text: "死の魔女 イレイナ",
            page: 1,
            x: 0,
            y: 0,
            width: 0.6,
            height: 0.05,
            confidence: 0.8,
            alternatives: ["灰の魔女 イレイナ"]
        )
        XCTAssertEqual(
            HandwritingOCRSearch.matchingLines(in: [lineWithAlternative], query: "灰の魔女"),
            [lineWithAlternative]
        )

        // 没有候选时，多字查询允许 1 个编辑距离的模糊命中。
        let lineWithoutAlternative = NoteHandwritingLine(
            text: "死の魔女 イレイナ",
            page: 1,
            x: 0,
            y: 0,
            width: 0.6,
            height: 0.05,
            confidence: 0.8
        )
        XCTAssertEqual(
            HandwritingOCRSearch.matchingLines(in: [lineWithoutAlternative], query: "灰の魔女"),
            [lineWithoutAlternative]
        )

        // 单字查询不启用模糊，避免把「灰」误当成「死」。
        let singleCharacterLine = NoteHandwritingLine(
            text: "死の魔女",
            page: 1,
            x: 0,
            y: 0,
            width: 0.3,
            height: 0.05,
            confidence: 0.8
        )
        XCTAssertTrue(HandwritingOCRSearch.matchingLines(in: [singleCharacterLine], query: "灰").isEmpty)
        XCTAssertTrue(HandwritingOCRSearch.matchesText(
            "死の魔女 イレイナ\n灰の魔女 イレイナ",
            tokens: SearchIndex.tokens(from: "灰の魔女")
        ))
    }

    @MainActor
    func testHandwritingOCRManualCorrectionPersistsAndClearsWhenInkChanges() throws {
        let store = AppStore(initialLoadStarter: { _ in })
        let key = "custom:ocr-correction"
        let ink = Data([0x0A, 0x0B])
        store.setCustomNote(
            key: key,
            title: "",
            content: "",
            inkData: ink,
            tags: [],
            isPinned: false,
            paperStyle: .blank,
            handwritingPageCount: 1
        )
        let hash = HandwritingOCRService.inkHash(for: ink)
        let line = NoteHandwritingLine(
            text: "死の魔女 イレイナ",
            page: 1,
            x: 0.1,
            y: 0.2,
            width: 0.5,
            height: 0.05,
            confidence: 0.8
        )
        store.applyHandwritingOCRResult(
            HandwritingOCRResult(
                text: "死の魔女 イレイナ",
                lines: [line],
                indexText: "死の魔女 イレイナ\n灰の魔女 イレイナ",
                inkHash: hash,
                version: HandwritingOCRService.recognitionVersion,
                recognizedAt: Date()
            ),
            for: key
        )

        var correctedLine = line
        correctedLine.text = "灰の魔女 イレイナ"
        correctedLine.alternatives = nil
        store.applyHandwritingOCRCorrection(
            text: correctedLine.text,
            lines: [correctedLine],
            for: key
        )

        let corrected = try XCTUnwrap(store.state.notes?[key])
        XCTAssertEqual(corrected.handwritingOCRText, "灰の魔女 イレイナ")
        XCTAssertNil(corrected.handwritingOCRIndexText)
        XCTAssertEqual(corrected.handwritingOCRLines, [correctedLine])
        XCTAssertEqual(corrected.handwritingOCRInkHash, hash)
        XCTAssertEqual(corrected.handwritingOCRVersion, HandwritingOCRService.recognitionVersion)
        XCTAssertEqual(corrected.handwritingOCRUserCorrected, true)

        // 同版本的迟到识别结果不能覆盖用户刚完成的校正。
        store.applyHandwritingOCRResult(
            HandwritingOCRResult(
                text: "死の魔女 イレイナ",
                lines: [line],
                indexText: "死の魔女 イレイナ",
                inkHash: hash,
                version: HandwritingOCRService.recognitionVersion,
                recognizedAt: Date().addingTimeInterval(5)
            ),
            for: key
        )
        let afterLateResult = try XCTUnwrap(store.state.notes?[key])
        XCTAssertEqual(afterLateResult.handwritingOCRText, "灰の魔女 イレイナ")
        XCTAssertEqual(afterLateResult.handwritingOCRUserCorrected, true)

        // 手动校正绑定当前墨迹；墨迹变化后仍要清空并重新识别。
        let newInk = Data([0x0C])
        store.setCustomNote(
            key: key,
            title: "",
            content: "",
            inkData: newInk,
            tags: [],
            isPinned: false,
            paperStyle: .blank,
            handwritingPageCount: 1
        )
        let updated = try XCTUnwrap(store.state.notes?[key])
        XCTAssertNil(updated.handwritingOCRText)
        XCTAssertNil(updated.handwritingOCRLines)
        XCTAssertNil(updated.handwritingOCRUserCorrected)
    }

    @MainActor
    func testListFormattingMixedSelectionDoesNotDoublePrefix() {
        let textView = UITextView()
        textView.text = "- item\ntodo"
        textView.selectedRange = NSRange(location: 0, length: (textView.text as NSString).length)
        let controller = MarkdownTextController()
        controller.textView = textView

        controller.apply(.list)

        XCTAssertEqual(textView.text, "- item\n- todo")
    }

    @MainActor
    func testListFormattingRemovesPrefixWhenAllLinesPrefixed() {
        let textView = UITextView()
        textView.text = "- one\n- two"
        textView.selectedRange = NSRange(location: 0, length: (textView.text as NSString).length)
        let controller = MarkdownTextController()
        controller.textView = textView

        controller.apply(.list)

        XCTAssertEqual(textView.text, "one\ntwo")
    }

    func testInkStoreTracksUnsavedChangesAgainstBaseline() {
        let ink = NoteInkStore(data: Data())

        XCTAssertFalse(ink.hasLocalInkChanges)

        ink.update(Data([0x01, 0x02]))
        XCTAssertTrue(ink.hasLocalInkChanges)

        ink.update(Data())
        XCTAssertFalse(ink.hasLocalInkChanges)
    }

    func testNoteMatchPrefersTextOverHandwriting() {
        let tokens = SearchIndex.tokens(from: "关键词")

        let textAndHandwriting = StudySearchEngine.noteMatchResult(
            textFields: ["正文包含关键词"],
            handwritingText: "手写关键词",
            tokens: tokens
        )
        XCTAssertTrue(textAndHandwriting.matched)
        XCTAssertFalse(textAndHandwriting.matchedHandwriting)

        let handwritingOnly = StudySearchEngine.noteMatchResult(
            textFields: ["普通正文"],
            handwritingText: "手写关键词",
            tokens: tokens
        )
        XCTAssertTrue(handwritingOnly.matched)
        XCTAssertTrue(handwritingOnly.matchedHandwriting)

        let noMatch = StudySearchEngine.noteMatchResult(
            textFields: ["普通正文"],
            handwritingText: "手写内容",
            tokens: tokens
        )
        XCTAssertFalse(noMatch.matched)
        XCTAssertFalse(noMatch.matchedHandwriting)
    }

    func testMarkdownTaskToggleInPreview() throws {
        let source = "# 今日计划\n\n- [ ] 背 20 个单词\n  - [x] 复习旧词\n\n```\n- [ ] 代码里的示例\n```\n- [ ] 做一套听力"
        XCTAssertTrue(MarkdownBlockParser.containsTask(source))

        let blocks = try MarkdownBlockParser.parse(source)
        let taskIndices: [Int] = blocks.compactMap { block in
            if case .task(_, _, _, let index) = block { return index }
            return nil
        }
        XCTAssertEqual(taskIndices, [0, 1, 2])

        let afterFirst = MarkdownBlockParser.togglingTask(in: source, taskIndex: 0)
        XCTAssertTrue(afterFirst.contains("- [x] 背 20 个单词"))
        XCTAssertTrue(afterFirst.contains("  - [x] 复习旧词"))
        XCTAssertTrue(afterFirst.contains("- [ ] 代码里的示例"))
        XCTAssertTrue(afterFirst.contains("- [ ] 做一套听力"))

        let afterSecond = MarkdownBlockParser.togglingTask(in: afterFirst, taskIndex: 1)
        XCTAssertTrue(afterSecond.contains("  - [ ] 复习旧词"))
        XCTAssertTrue(afterSecond.contains("- [x] 背 20 个单词"))

        let toggledBack = MarkdownBlockParser.togglingTask(in: afterFirst, taskIndex: 0)
        XCTAssertEqual(toggledBack, source)

        XCTAssertEqual(MarkdownBlockParser.togglingTask(in: source, taskIndex: 99), source)
        XCTAssertFalse(MarkdownBlockParser.containsTask("普通笔记\n\n没有待办"))
    }

    func testMarkdownTaskToggleInsideOuterFence() throws {
        let source = "```\n- [ ] 第一项\n- [x] 第二项\n```"
        XCTAssertTrue(MarkdownBlockParser.containsTask(source))
        let blocks = try MarkdownBlockParser.parse(source)
        XCTAssertEqual(blocks.count, 2)
        let toggled = MarkdownBlockParser.togglingTask(in: source, taskIndex: 1)
        XCTAssertTrue(toggled.contains("- [ ] 第一项"))
        XCTAssertTrue(toggled.contains("- [ ] 第二项"))
        XCTAssertTrue(toggled.hasPrefix("```\n"))
        XCTAssertTrue(toggled.hasSuffix("\n```"))

        let toggledFirst = MarkdownBlockParser.togglingTask(in: source, taskIndex: 0)
        XCTAssertTrue(toggledFirst.contains("- [x] 第一项"))
        XCTAssertTrue(toggledFirst.contains("- [x] 第二项"))
    }
}
