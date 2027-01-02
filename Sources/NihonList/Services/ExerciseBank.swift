import Foundation

/// 题目自身的作答形式：文法三大题、文字・語彙六大题与読解六类题。
enum ExerciseType: String, CaseIterable, Identifiable, Hashable {
    case connection
    case ordering
    case passage
    case kanjiReading
    case orthography
    case wordFormation
    case context
    case paraphrase
    case usage
    case readingShort
    case readingMedium
    case readingLong
    case readingIntegrated
    case readingOpinion
    case readingSearch

    var id: String { rawValue }

    /// 题目所属的 JLPT 习题大类。
    var subject: ExerciseSubject {
        switch self {
        case .connection, .ordering, .passage:
            return .grammar
        case .kanjiReading, .orthography, .wordFormation, .context, .paraphrase, .usage:
            return .vocabulary
        case .readingShort, .readingMedium, .readingLong, .readingIntegrated, .readingOpinion, .readingSearch:
            return .reading
        }
    }

    /// 该科目在试卷中出现的题型。
    static func types(for subject: ExerciseSubject) -> [ExerciseType] {
        allCases.filter { $0.subject == subject }
    }

    var title: String {
        switch self {
        case .connection: return "接续选择"
        case .ordering: return "句子排序"
        case .passage: return "文章完形"
        case .kanjiReading: return "汉字读音"
        case .orthography: return "汉字写法"
        case .wordFormation: return "词语构成"
        case .context: return "语境填空"
        case .paraphrase: return "近义替换"
        case .usage: return "用法辨析"
        case .readingShort: return "短文読解"
        case .readingMedium: return "中文読解"
        case .readingLong: return "長文読解"
        case .readingIntegrated: return "統合理解"
        case .readingOpinion: return "主張理解"
        case .readingSearch: return "情報検索"
        }
    }

    var symbol: String {
        switch self {
        case .connection: return "square.and.pencil"
        case .ordering: return "arrow.up.arrow.down"
        case .passage: return "doc.text"
        case .kanjiReading: return "textformat"
        case .orthography: return "pencil.and.outline"
        case .wordFormation: return "puzzlepiece.extension"
        case .context: return "text.bubble"
        case .paraphrase: return "arrow.left.arrow.right"
        case .usage: return "text.alignleft"
        case .readingShort: return "doc.text"
        case .readingMedium: return "doc.richtext"
        case .readingLong: return "book.pages"
        case .readingIntegrated: return "rectangle.split.2x1"
        case .readingOpinion: return "quote.bubble"
        case .readingSearch: return "magnifyingglass"
        }
    }

    /// 题库就绪后才允许进入答题页，避免用占位数据误导。
    var isAvailable: Bool { true }
}

/// 习题大类：按 JLPT 科目划分，包含「文字・語彙」「文法」「読解」三大科目。
enum ExerciseSubject: String, CaseIterable, Identifiable, Hashable {
    case vocabulary
    case grammar
    case reading

    var id: String { rawValue }

    var title: String {
        switch self {
        case .vocabulary: return "文字・語彙"
        case .grammar: return "文法"
        case .reading: return "読解"
        }
    }

    var symbol: String {
        switch self {
        case .vocabulary: return "textformat.abc"
        case .grammar: return "text.book.closed"
        case .reading: return "book"
        }
    }

    /// 题库就绪后才允许进入答题页，避免用占位数据误导。
    var isAvailable: Bool { true }
}

/// 四选一习题条目，对应文法、文字・語彙与読解题库；阅读题复用同一结构。
struct ClozeQuestion: Codable, Identifiable, Hashable {
    let id: String
    let level: String
    let type: String
    let grammarId: String
    let grammarPattern: String
    let grammarMeaning: String
    let prompt: String
    let translationZh: String
    let options: [String]
    let answerIndex: Int
    let answer: String
    let explanation: String
    let sourceFile: String
}

extension ClozeQuestion {
    /// 题目所属题型；旧版填空题数据默认归为填空题。
    var exerciseType: ExerciseType {
        switch type {
        case "ordering_star": return .ordering
        case "passage_cloze": return .passage
        case "reading_short": return .readingShort
        case "reading_medium": return .readingMedium
        case "reading_long": return .readingLong
        case "reading_integrated": return .readingIntegrated
        case "reading_opinion": return .readingOpinion
        case "reading_search": return .readingSearch
        case "vocab_reading": return .kanjiReading
        case "vocab_orthography": return .orthography
        case "vocab_word_formation": return .wordFormation
        case "vocab_context": return .context
        case "vocab_paraphrase": return .paraphrase
        case "vocab_usage": return .usage
        default: return .connection
        }
    }

    /// 笔记与错题本展示用的题干：把空位标记换成全角下划线。
    var displayPrompt: String {
        prompt.replacingOccurrences(of: "____", with: "＿＿")
    }

    /// 笔记与错题本共用的解析文本：题目解析 + 语法点及含义。
    var displayAnalysis: String {
        var parts: [String] = []
        if !explanation.isEmpty { parts.append(explanation) }
        if !grammarPattern.isEmpty {
            parts.append(grammarMeaning.isEmpty ? grammarPattern : "\(grammarPattern)：\(grammarMeaning)")
        }
        return parts.joined(separator: "\n")
    }
}

/// 习题练习的题目范围：按每道题最近一次作答记录筛选。
enum ExerciseQuestionScope: String, CaseIterable, Identifiable {
    case all
    case unseen
    case answered
    case wrong

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部题目"
        case .unseen: return "未做过"
        case .answered: return "已答题目"
        case .wrong: return "错题重练"
        }
    }

    func filter(_ questions: [ClozeQuestion], answers: [String: Int]) -> [ClozeQuestion] {
        switch self {
        case .all:
            return questions
        case .unseen:
            return questions.filter { answers[$0.id] == nil }
        case .answered:
            return questions.filter { answers[$0.id] != nil }
        case .wrong:
            return questions.filter { question in
                guard let selected = answers[question.id] else { return false }
                return selected != question.answerIndex
            }
        }
    }
}

/// 内置习题题库加载器；资源缺失或解码失败时返回空题库，不阻塞首页。
final class ExerciseBank {
    static let shared = ExerciseBank()
    /// 级别筛选中的“全部”选项。
    static let allLevel = "全部"

    let questions: [ClozeQuestion]
    private let byLevel: [String: [ClozeQuestion]]
    private let byType: [String: [ClozeQuestion]]
    private let byID: [String: ClozeQuestion]

    private struct BankFile: Codable {
        let version: Int?
        let questions: [ClozeQuestion]
    }

    private static let bankResourceNames = [
        "grammar_cloze_bank",
        "grammar_ordering_bank",
        "grammar_passage_bank",
        "vocab_exercise_bank",
        "reading_passage_bank"
    ]

    private init() {
        var loaded: [ClozeQuestion] = []
        for name in Self.bankResourceNames {
            guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let file = try? JSONDecoder().decode(BankFile.self, from: data) else {
                continue
            }
            loaded.append(contentsOf: file.questions)
        }

        let list = loaded
        questions = list
        byLevel = Dictionary(grouping: list, by: \.level)
        byType = Dictionary(grouping: list, by: { $0.exerciseType.rawValue })
        byID = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// 按 JLPT 级别从高到低排列有题目的级别。
    var levels: [String] {
        ["N1", "N2", "N3", "N4", "N5", "未分级"].filter { !(byLevel[$0] ?? []).isEmpty }
    }

    func questions(level: String) -> [ClozeQuestion] {
        if level == Self.allLevel { return questions }
        return byLevel[level] ?? []
    }

    func questions(type: ExerciseType, level: String) -> [ClozeQuestion] {
        let list = byType[type.rawValue] ?? []
        if level == Self.allLevel { return list }
        return list.filter { $0.level == level }
    }

    func count(level: String) -> Int {
        questions(level: level).count
    }

    func count(type: ExerciseType, level: String) -> Int {
        questions(type: type, level: level).count
    }

    func questions(subject: ExerciseSubject, level: String) -> [ClozeQuestion] {
        questions(level: level).filter { $0.exerciseType.subject == subject }
    }

    func questions(subject: ExerciseSubject, type: ExerciseType, level: String) -> [ClozeQuestion] {
        guard type.subject == subject else { return [] }
        return questions(type: type, level: level)
    }

    func count(subject: ExerciseSubject, level: String) -> Int {
        questions(subject: subject, level: level).count
    }

    func count(subject: ExerciseSubject, type: ExerciseType, level: String) -> Int {
        questions(subject: subject, type: type, level: level).count
    }

    func question(id: String) -> ClozeQuestion? {
        byID[id]
    }
}

/// 记录每道习题最近一次作答，供从笔记本重新打开时恢复“作答情况”。
/// 复用 `ExamProgressStore` 的答题记录存储：清除答题记录、备份导出/导入与云端同步会一并覆盖习题作答。
@MainActor
final class ExerciseProgressStore {
    static let shared = ExerciseProgressStore()
    /// 保留的虚拟试卷 id，避免与真实试卷 id 冲突。
    static let storageExamID = "__exercise__"
    private static let legacyStorageKey = "exerciseSelectedAnswers"

    private init() {
        migrateLegacyDefaultsIfNeeded()
    }

    /// 旧版本把习题作答单独存在 UserDefaults，首次启动时迁移到统一答题记录后删除旧键。
    private func migrateLegacyDefaultsIfNeeded() {
        guard let data = UserDefaults.standard.data(forKey: Self.legacyStorageKey) else { return }
        // 无论解码是否成功都移除旧键，避免重置 / 恢复备份后再次被迁移回来。
        UserDefaults.standard.removeObject(forKey: Self.legacyStorageKey)
        guard let map = try? JSONDecoder().decode([String: Int].self, from: data) else { return }
        for (questionID, selected) in map {
            ExamProgressStore.shared.setAnswer(
                examID: Self.storageExamID,
                questionID: questionID,
                option: selected
            )
        }
    }

    func record(questionID: String, selected: Int) {
        ExamProgressStore.shared.setAnswer(
            examID: Self.storageExamID,
            questionID: questionID,
            option: selected
        )
    }

    func answer(questionID: String) -> Int? {
        ExamProgressStore.shared.answer(examID: Self.storageExamID, questionID: questionID)
    }

    /// 清空全部习题作答记录。
    func clear() {
        ExamProgressStore.shared.reset(examID: Self.storageExamID)
    }
}
