import Foundation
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
}