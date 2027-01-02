import Foundation
import XCTest
@testable import NihonList

final class ExerciseBankTests: XCTestCase {
    func testBankLoadsBundledQuestionsAndLevels() throws {
        let bank = ExerciseBank.shared
        XCTAssertEqual(bank.totalCount, 38659)
        XCTAssertEqual(bank.levels, ["N1", "N2", "N3", "N4", "N5"])
        XCTAssertEqual(bank.count(level: ExerciseBank.allLevel), bank.totalCount)
        XCTAssertEqual(bank.count(level: "N1"), 11693)
        XCTAssertEqual(bank.count(level: "N2"), 12266)
        XCTAssertEqual(bank.count(level: "N3"), 7416)
        XCTAssertEqual(bank.count(level: "N4"), 4595)
        XCTAssertEqual(bank.count(level: "N5"), 2689)
        XCTAssertNil(bank.question(id: "missing_question"))

        XCTAssertEqual(bank.count(type: .connection, level: ExerciseBank.allLevel), 7147)
        XCTAssertEqual(bank.count(type: .ordering, level: ExerciseBank.allLevel), 2770)
        XCTAssertEqual(bank.count(type: .passage, level: ExerciseBank.allLevel), 2800)
        XCTAssertEqual(bank.count(type: .connection, level: "N1"), 2251)
        XCTAssertEqual(bank.count(type: .ordering, level: "N1"), 880)
        XCTAssertEqual(bank.count(type: .passage, level: "N1"), 720)
        XCTAssertEqual(bank.count(type: .readingShort, level: ExerciseBank.allLevel), 1050)
        XCTAssertEqual(bank.count(type: .readingMedium, level: ExerciseBank.allLevel), 1450)
        XCTAssertEqual(bank.count(type: .readingLong, level: ExerciseBank.allLevel), 531)
        XCTAssertEqual(bank.count(type: .readingIntegrated, level: ExerciseBank.allLevel), 164)
        XCTAssertEqual(bank.count(type: .readingOpinion, level: ExerciseBank.allLevel), 3366)
        XCTAssertEqual(bank.count(type: .readingSearch, level: ExerciseBank.allLevel), 1600)

        let question = try XCTUnwrap(bank.question(id: "n1_cloze_001"))
        XCTAssertEqual(bank.answerIndex(forQuestionID: "n1_cloze_001"), question.answerIndex)
        XCTAssertEqual(bank.level(forQuestionID: "vocab_n1_reading_001"), "N1")
        XCTAssertEqual(bank.level(forQuestionID: "ungraded_cloze_001"), "N2")
        XCTAssertEqual(question.level, "N1")
        XCTAssertEqual(question.exerciseType, .connection)
        XCTAssertFalse(question.displayPrompt.contains("____"))
        XCTAssertTrue(question.displayPrompt.contains("＿＿"))
        XCTAssertTrue(question.displayAnalysis.contains(question.explanation))
    }

    func testBankQuestionsAreWellFormed() {
        let bank = ExerciseBank.shared
        XCTAssertEqual(Set(bank.questions.map(\.id)).count, bank.questions.count)
        let connection = bank.questions(type: .connection, level: ExerciseBank.allLevel)
        let ordering = bank.questions(type: .ordering, level: ExerciseBank.allLevel)
        let passage = bank.questions(type: .passage, level: ExerciseBank.allLevel)
        let perGrammar = Dictionary(grouping: connection, by: \.grammarId)
        XCTAssertTrue(perGrammar.values.contains { $0.count > 1 })
        XCTAssertTrue(perGrammar.values.allSatisfy { $0.count <= 25 })
        XCTAssertTrue(ordering.allSatisfy { $0.exerciseType == .ordering })
        XCTAssertTrue(passage.allSatisfy { $0.exerciseType == .passage })
        for question in bank.questions {
            XCTAssertEqual(question.options.count, 4, question.id)
            XCTAssertEqual(Set(question.options).count, 4, question.id)
            XCTAssertTrue(question.options.indices.contains(question.answerIndex), question.id)
            XCTAssertEqual(question.options[question.answerIndex], question.answer, question.id)
            switch question.exerciseType {
            case .ordering:
                XCTAssertTrue(question.prompt.contains("（★）"), question.id)
            case .connection, .passage, .context, .wordFormation:
                XCTAssertTrue(question.prompt.contains("____"), question.id)
            case .kanjiReading, .orthography, .paraphrase:
                XCTAssertTrue(question.prompt.contains("【"), question.id)
            case .usage:
                XCTAssertFalse(question.answer.isEmpty, question.id)
            case .readingShort, .readingMedium, .readingLong, .readingIntegrated, .readingOpinion, .readingSearch:
                XCTAssertTrue(question.prompt.contains("問："), question.id)
            }
            XCTAssertFalse(question.answer.isEmpty, question.id)
            XCTAssertFalse(question.translationZh.isEmpty, question.id)
            XCTAssertFalse(question.explanation.isEmpty, question.id)
        }
    }

    func testSubjectsSplitByJLPTArea() {
        let bank = ExerciseBank.shared
        XCTAssertEqual(ExerciseSubject.allCases.map(\.title), ["文字・語彙", "文法", "読解"])
        XCTAssertTrue(ExerciseSubject.grammar.isAvailable)
        XCTAssertTrue(ExerciseSubject.vocabulary.isAvailable)
        XCTAssertTrue(ExerciseSubject.reading.isAvailable)
        XCTAssertEqual(bank.count(subject: .grammar, level: ExerciseBank.allLevel), 12717)
        XCTAssertEqual(bank.count(subject: .grammar, level: "N1"), 3851)
        XCTAssertEqual(bank.count(subject: .vocabulary, level: ExerciseBank.allLevel), 17781)
        XCTAssertEqual(bank.count(subject: .vocabulary, level: "N1"), 4770)
        XCTAssertEqual(bank.count(subject: .reading, level: ExerciseBank.allLevel), 8161)
        XCTAssertEqual(bank.count(subject: .reading, level: "N1"), 3072)
    }

    func testVocabularyBankCoversJLPTQuestionTypesByLevel() throws {
        let bank = ExerciseBank.shared
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .kanjiReading, level: ExerciseBank.allLevel), 6330)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .orthography, level: ExerciseBank.allLevel), 2520)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .wordFormation, level: ExerciseBank.allLevel), 180)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .context, level: ExerciseBank.allLevel), 5160)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .paraphrase, level: ExerciseBank.allLevel), 631)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .usage, level: ExerciseBank.allLevel), 2960)

        let reading = try XCTUnwrap(bank.question(id: "vocab_n1_reading_001"))
        XCTAssertEqual(reading.exerciseType, .kanjiReading)
        XCTAssertEqual(reading.exerciseType.subject, .vocabulary)
        XCTAssertEqual(reading.level, "N1")
        XCTAssertEqual(reading.type, "vocab_reading")

        XCTAssertTrue(bank.questions(subject: .vocabulary, type: .orthography, level: "N1").isEmpty)
        XCTAssertTrue(bank.questions(subject: .vocabulary, type: .wordFormation, level: "N3").isEmpty)
        XCTAssertTrue(bank.questions(subject: .vocabulary, type: .usage, level: "N5").isEmpty)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .wordFormation, level: "N2"), 180)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .orthography, level: "N5"), 350)
        XCTAssertEqual(bank.count(subject: .vocabulary, type: .usage, level: "N4"), 240)
    }

    func testReadingBankCoversJLPTTypesByLevel() throws {
        let bank = ExerciseBank.shared
        let short = try XCTUnwrap(bank.question(id: "n1_read_short_001"))
        XCTAssertEqual(short.exerciseType, .readingShort)
        XCTAssertEqual(short.exerciseType.subject, .reading)
        XCTAssertEqual(short.level, "N1")
        XCTAssertEqual(short.type, "reading_short")

        XCTAssertEqual(bank.count(subject: .reading, type: .readingSearch, level: "N1"), 400)
        XCTAssertEqual(bank.count(subject: .reading, type: .readingSearch, level: "N5"), 120)
        XCTAssertEqual(bank.count(subject: .reading, type: .readingSearch, level: "N2"), 480)
        XCTAssertEqual(bank.count(subject: .reading, type: .readingLong, level: "N3"), 108)
        XCTAssertEqual(bank.count(subject: .reading, type: .readingIntegrated, level: "N3"), 0)
        XCTAssertEqual(bank.count(subject: .reading, type: .readingOpinion, level: "N2"), 1683)
        XCTAssertTrue(bank.questions(subject: .reading, type: .readingSearch, level: "N4").allSatisfy {
            $0.type == "reading_search" && $0.prompt.contains("問：")
        })
    }

    func testJLPTGrammarBanksMapToTheirExerciseTypes() throws {
        let bank = ExerciseBank.shared
        let ordering = try XCTUnwrap(bank.question(id: "n1_order_001"))
        XCTAssertEqual(ordering.exerciseType, .ordering)
        XCTAssertEqual(ordering.level, "N1")
        XCTAssertEqual(ordering.type, "ordering_star")

        let passage = try XCTUnwrap(bank.question(id: "n1_passage_016"))
        XCTAssertEqual(passage.exerciseType, .passage)
        XCTAssertEqual(passage.level, "N1")
        XCTAssertEqual(passage.type, "passage_cloze")
    }

    func testCorrectedClozeQuestionsMatchTheirGrammarPoints() throws {
        let bank = ExerciseBank.shared
        func question(_ id: String) throws -> ClozeQuestion {
            try XCTUnwrap(bank.questions.first { $0.id == id })
        }

        let n1 = try question("n1_cloze_342")
        XCTAssertEqual(n1.grammarId, "1087")
        XCTAssertEqual(n1.grammarPattern, "何ら～ない/何らの～ない")

        let n3Yasui = try question("n3_cloze_115")
        XCTAssertEqual(n3Yasui.grammarId, "943")
        XCTAssertEqual(n3Yasui.grammarPattern, "いい/よい")

        let n3Sonkei = try question("n3_cloze_139")
        XCTAssertEqual(n3Sonkei.grammarId, "1065")
        XCTAssertEqual(n3Sonkei.grammarPattern, "お/ご〜なさる")
    }

    func testExerciseQuestionScopeFiltersByLatestAnswers() throws {
        let questions = ExerciseBank.shared.questions(level: "N1")
        let first = try XCTUnwrap(questions.first)
        let second = try XCTUnwrap(questions.dropFirst().first)
        let wrongSelected = (second.answerIndex + 1) % second.options.count
        let answers = [
            first.id: first.answerIndex,
            second.id: wrongSelected
        ]

        XCTAssertEqual(
            ExerciseQuestionScope.all.filter(questions, answers: answers).map(\.id),
            questions.map(\.id)
        )
        XCTAssertEqual(
            ExerciseQuestionScope.unseen.filter(questions, answers: answers).count,
            questions.count - 2
        )
        XCTAssertEqual(
            ExerciseQuestionScope.answered.filter(questions, answers: answers).map(\.id),
            [first.id, second.id]
        )
        XCTAssertEqual(
            ExerciseQuestionScope.wrong.filter(questions, answers: answers).map(\.id),
            [second.id]
        )
    }

    func testExerciseNoteKeyParsing() {
        XCTAssertEqual(NoteKey.exerciseQuestionID("exercise:n1_cloze_001"), "n1_cloze_001")
        XCTAssertEqual(
            NoteKey.exerciseQuestionID("exercise:n1_cloze_001:conflict-abc123"),
            "n1_cloze_001"
        )
        XCTAssertNil(NoteKey.exerciseQuestionID("exam:N1/paper:q1"))
        XCTAssertNil(NoteKey.exerciseQuestionID("exercise:"))
    }

    func testWrongBookEntryExerciseKeepsQuestionContext() throws {
        let question = try XCTUnwrap(ExerciseBank.shared.question(id: "n1_cloze_001"))
        let entry = WrongBookEntry.exercise(question: question, selected: 2)

        XCTAssertEqual(entry.id, "exercise:\(question.id)")
        XCTAssertNil(entry.examID)
        XCTAssertEqual(entry.examKey, "exercise:\(question.level)")
        XCTAssertEqual(entry.examTitle, "\(question.level) · 习题")
        XCTAssertEqual(entry.questionID, question.id)
        XCTAssertEqual(entry.categoryTitle, "\(question.level) · 接续选择")
        XCTAssertEqual(entry.options, question.options)
        XCTAssertEqual(entry.correctIndex, question.answerIndex)
        XCTAssertEqual(entry.selectedIndex, 2)
        XCTAssertEqual(entry.source, "习题")
        XCTAssertEqual(entry.material, question.translationZh)
        XCTAssertEqual(entry.analysis, question.displayAnalysis)
    }

    @MainActor
    func testExerciseProgressRoundTripAndClear() async throws {
        await ExamProgressStore.shared.waitForInitialLoad()
        let progress = ExerciseProgressStore.shared
        progress.clear()
        defer { progress.clear() }

        let questionID = "exercise_progress_test_question"
        XCTAssertNil(progress.answer(questionID: questionID))
        progress.record(questionID: questionID, selected: 2)
        XCTAssertEqual(progress.answer(questionID: questionID), 2)

        progress.clear()
        XCTAssertNil(progress.answer(questionID: questionID))
    }

    @MainActor
    func testClearingAnswerRecordsAlsoClearsExerciseProgress() async {
        await ExamProgressStore.shared.waitForInitialLoad()
        let progress = ExerciseProgressStore.shared
        let questionID = "exercise_progress_reset_test"
        defer { ExamProgressStore.shared.resetAll() }

        progress.record(questionID: questionID, selected: 1)
        XCTAssertEqual(progress.answer(questionID: questionID), 1)

        ExamProgressStore.shared.resetAll()
        XCTAssertNil(progress.answer(questionID: questionID))
    }

    @MainActor
    func testResolveContextPrefersLatestExerciseAnswerOverWrongBookSnapshot() async throws {
        await ExamProgressStore.shared.waitForInitialLoad()
        let progress = ExerciseProgressStore.shared
        progress.clear()
        defer { progress.clear() }

        let question = try XCTUnwrap(ExerciseBank.shared.question(id: "n1_cloze_001"))
        progress.record(questionID: question.id, selected: 1)

        let store = AppStore(initialLoadStarter: { _ in })
        store.addWrongBook(WrongBookEntry.exercise(question: question, selected: 0))

        let context = try XCTUnwrap(
            ExamNoteResolver.resolveContext(noteKey: "exercise:\(question.id)", store: store)
        )
        XCTAssertEqual(context.selectedIndex, 1)
        XCTAssertEqual(context.correctIndex, question.answerIndex)
        XCTAssertEqual(context.options, question.options)
        XCTAssertEqual(context.stem, question.displayPrompt)
        XCTAssertEqual(context.analysis, question.displayAnalysis)
    }
}
