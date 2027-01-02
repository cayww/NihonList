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
struct ClozeQuestion: Codable, Identifiable, Hashable, Sendable {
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

/// 习题搜索结果：`questions` 只保留前 `limit` 条用于展示，`total` 是完整命中数。
struct ExerciseSearchResult: Sendable {
    let questions: [ClozeQuestion]
    let total: Int
}

/// 内置习题题库加载器：启动时只读取轻量清单，题目正文按题库懒加载并限制缓存。
/// 资源缺失或解码失败时返回空题库，不阻塞首页。
final class ExerciseBank: @unchecked Sendable {
    static let shared = ExerciseBank()
    /// 级别筛选中的“全部”选项。
    static let allLevel = "全部"

    private struct Manifest: Codable {
        let version: Int
        let total: Int
        let counts: [String: [String: Int]]
        let answers: [String: Int]
        let idLevels: [String: String]?
    }

    private struct Bank {
        let questions: [ClozeQuestion]
        let byLevel: [String: [ClozeQuestion]]
        let byType: [String: [ClozeQuestion]]
        let byID: [String: ClozeQuestion]

        init(questions: [ClozeQuestion]) {
            self.questions = questions
            self.byLevel = Dictionary(grouping: questions, by: \.level)
            self.byType = Dictionary(grouping: questions, by: { $0.exerciseType.rawValue })
            self.byID = Dictionary(questions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    private final class BankBox: NSObject {
        let bank: Bank

        init(_ bank: Bank) {
            self.bank = bank
        }
    }

    private final class QuestionBox: NSObject {
        let question: ClozeQuestion

        init(_ question: ClozeQuestion) {
            self.question = question
        }
    }

    private struct BankFile: Codable {
        let version: Int?
        let questions: [ClozeQuestion]
    }

    private let manifest: Manifest
    private let lock = NSLock()
    private let searchLock = NSLock()
    /// 只缓存最近使用的一个题库，避免跨题型浏览时把多个大题库同时留在内存。
    private let cache = NSCache<NSString, BankBox>()
    /// 少量按 id 解析过的题目缓存，避免笔记列表反复按 id 重载整个题库。
    private let questionCache = NSCache<NSString, QuestionBox>()

    private static let bankResourceNames = [
        "grammar_cloze_bank",
        "grammar_ordering_bank",
        "grammar_passage_bank",
        "vocab_exercise_bank",
        "reading_passage_bank"
    ]

    private init() {
        cache.countLimit = 1
        questionCache.countLimit = 256
        if let url = Bundle.module.url(forResource: "exercise_bank_manifest", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let decoded = try? JSONDecoder().decode(Manifest.self, from: data) {
            manifest = decoded
        } else {
            manifest = Manifest(version: 0, total: 0, counts: [:], answers: [:], idLevels: nil)
        }
    }

    /// 题库总题数（来自清单，不触发题目正文解码）。
    var totalCount: Int { manifest.total }

    /// 按 JLPT 级别从高到低排列有题目的级别。
    var levels: [String] {
        ["N1", "N2", "N3", "N4", "N5", "未分级"].filter { count(level: $0) > 0 }
    }

    // MARK: - 题库资源定位

    private static func resourceName(for type: ExerciseType) -> String {
        switch type {
        case .connection:
            return "grammar_cloze_bank"
        case .ordering:
            return "grammar_ordering_bank"
        case .passage:
            return "grammar_passage_bank"
        case .kanjiReading, .orthography, .wordFormation, .context, .paraphrase, .usage:
            return "vocab_exercise_bank"
        case .readingShort, .readingMedium, .readingLong, .readingIntegrated, .readingOpinion, .readingSearch:
            return "reading_passage_bank"
        }
    }

    private static func resourceNames(for subject: ExerciseSubject) -> [String] {
        switch subject {
        case .grammar:
            return ["grammar_cloze_bank", "grammar_ordering_bank", "grammar_passage_bank"]
        case .vocabulary:
            return ["vocab_exercise_bank"]
        case .reading:
            return ["reading_passage_bank"]
        }
    }

    /// 题目 id 的命名规则稳定对应到题库文件，用于笔记 / 错题按 id 只加载所属题库。
    private static func resourceName(forQuestionID id: String) -> String? {
        if id.hasPrefix("vocab_") { return "vocab_exercise_bank" }
        if id.contains("_read_") { return "reading_passage_bank" }
        if id.contains("_order_") { return "grammar_ordering_bank" }
        if id.contains("_passage_") { return "grammar_passage_bank" }
        if id.contains("_cloze_") || id.contains("_short_") { return "grammar_cloze_bank" }
        return nil
    }

    private func loadBank(named name: String) -> Bank? {
        let key = name as NSString
        if let box = cache.object(forKey: key) { return box.bank }

        lock.lock()
        defer { lock.unlock() }
        if let box = cache.object(forKey: key) { return box.bank }

        guard let url = Bundle.module.url(forResource: name, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(BankFile.self, from: data) else {
            return nil
        }
        let bank = Bank(questions: file.questions)
        cache.setObject(BankBox(bank), forKey: key, cost: data.count)
        return bank
    }

    /// 释放缓存，不改变已经返回给调用方的题目数组。
    func clearCache() {
        cache.removeAllObjects()
    }

    // MARK: - 清单统计（同步、不加载题目正文）

    func count(level: String) -> Int {
        if level == Self.allLevel { return manifest.total }
        return manifest.counts[level]?.values.reduce(0, +) ?? 0
    }

    func count(type: ExerciseType, level: String) -> Int {
        if level == Self.allLevel {
            return manifest.counts.values.reduce(0) { $0 + ($1[type.rawValue] ?? 0) }
        }
        return manifest.counts[level]?[type.rawValue] ?? 0
    }

    func count(subject: ExerciseSubject, level: String) -> Int {
        ExerciseType.types(for: subject).reduce(0) { $0 + count(type: $1, level: level) }
    }

    func count(subject: ExerciseSubject, type: ExerciseType, level: String) -> Int {
        guard type.subject == subject else { return 0 }
        return count(type: type, level: level)
    }

    /// 某道题的正确答案索引；来自清单，供统计页避免加载全部题目。
    func answerIndex(forQuestionID id: String) -> Int? {
        manifest.answers[id]
    }

    /// 从题目 id 解析级别，供统计按级别汇总已答题目；少数 `ungraded_` 前缀题目从清单读取真实级别。
    func level(forQuestionID id: String) -> String? {
        if let override = manifest.idLevels?[id] { return override }
        let parts = id.split(separator: "_")
        guard let first = parts.first else { return nil }
        let token = (first == "vocab" && parts.count > 1) ? parts[1] : first
        switch token.lowercased() {
        case "n1": return "N1"
        case "n2": return "N2"
        case "n3": return "N3"
        case "n4": return "N4"
        case "n5": return "N5"
        default: return nil
        }
    }

    // MARK: - 题目加载

    /// 兼容旧调用：仅在需要全部题目时使用，会依次经过所有题库。
    var questions: [ClozeQuestion] {
        questions(level: Self.allLevel)
    }

    func questions(level: String) -> [ClozeQuestion] {
        if level != Self.allLevel, count(level: level) == 0 { return [] }
        var result: [ClozeQuestion] = []
        for name in Self.bankResourceNames {
            guard let bank = loadBank(named: name) else { continue }
            if level == Self.allLevel {
                result.append(contentsOf: bank.questions)
            } else {
                result.append(contentsOf: bank.byLevel[level] ?? [])
            }
        }
        return result
    }

    func questions(type: ExerciseType, level: String) -> [ClozeQuestion] {
        guard let bank = loadBank(named: Self.resourceName(for: type)) else { return [] }
        let list = bank.byType[type.rawValue] ?? []
        if level == Self.allLevel { return list }
        return list.filter { $0.level == level }
    }

    func questions(subject: ExerciseSubject, level: String) -> [ClozeQuestion] {
        var result: [ClozeQuestion] = []
        for name in Self.resourceNames(for: subject) {
            guard let bank = loadBank(named: name) else { continue }
            if level == Self.allLevel {
                result.append(contentsOf: bank.questions.filter { $0.exerciseType.subject == subject })
            } else {
                result.append(contentsOf: (bank.byLevel[level] ?? []).filter { $0.exerciseType.subject == subject })
            }
        }
        return result
    }

    func questions(subject: ExerciseSubject, type: ExerciseType, level: String) -> [ClozeQuestion] {
        guard type.subject == subject else { return [] }
        return questions(type: type, level: level)
    }

    func question(id: String) -> ClozeQuestion? {
        let key = id as NSString
        if let cached = questionCache.object(forKey: key) { return cached.question }
        guard manifest.answers[id] != nil,
              let name = Self.resourceName(forQuestionID: id),
              let bank = loadBank(named: name),
              let question = bank.byID[id] else { return nil }
        questionCache.setObject(QuestionBox(question), forKey: key)
        return question
    }

    // MARK: - 异步加载（解码在后台线程）

    func questionsAsync(type: ExerciseType, level: String) async -> [ClozeQuestion] {
        await Task.detached(priority: .userInitiated) { [self] in
            self.questions(type: type, level: level)
        }.value
    }

    func questionsAsync(subject: ExerciseSubject, type: ExerciseType, level: String) async -> [ClozeQuestion] {
        guard type.subject == subject else { return [] }
        return await questionsAsync(type: type, level: level)
    }

    /// 按题目 id 取回题目：只加载这些 id 所属的题库，用于已答题目历史。
    func questions(forIDs ids: Set<String>) async -> [ClozeQuestion] {
        guard !ids.isEmpty else { return [] }
        let needed = Set(ids.compactMap { Self.resourceName(forQuestionID: $0) })
        return await Task.detached(priority: .userInitiated) { [self] in
            self.searchLock.lock()
            defer {
                self.clearCache()
                self.searchLock.unlock()
            }
            var result: [ClozeQuestion] = []
            for name in Self.bankResourceNames where needed.contains(name) {
                guard let bank = self.loadBank(named: name) else { continue }
                for question in bank.questions where ids.contains(question.id) {
                    result.append(question)
                }
            }
            return result
        }.value
    }

    /// 全库搜索：逐个题库扫描，内存中最多保留一个题库，返回前 `limit` 条命中与总命中数。
    func search(query: String, level: String, limit: Int) async -> ExerciseSearchResult {
        await Task.detached(priority: .userInitiated) { [self] in
            let tokens = SearchIndex.tokens(from: query)
            guard !tokens.isEmpty else { return ExerciseSearchResult(questions: [], total: 0) }

            self.searchLock.lock()
            defer {
                self.clearCache()
                self.searchLock.unlock()
            }

            var total = 0
            var hits: [ClozeQuestion] = []
            for name in Self.bankResourceNames {
                guard let bank = self.loadBank(named: name) else { continue }
                for question in bank.questions {
                    if level != Self.allLevel, question.level != level { continue }
                    let haystack = [
                        question.id,
                        question.level,
                        question.exerciseType.title,
                        question.displayPrompt,
                        question.translationZh,
                        question.grammarPattern,
                        question.grammarMeaning,
                        question.explanation,
                        question.answer,
                        question.options.joined(separator: " ")
                    ].joined(separator: " ")
                    let text = SearchTextNormalizer.normalize(haystack)
                    guard tokens.allSatisfy({ text.contains($0) }) else { continue }
                    total += 1
                    if hits.count < limit { hits.append(question) }
                }
            }
            return ExerciseSearchResult(questions: hits, total: total)
        }.value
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
