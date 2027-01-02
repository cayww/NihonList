import Combine
import Foundation

/// 真题题目笔记对应的题目信息（试卷名、题号、板块、题干），供笔记本列表展示。
struct ExamNoteQuestionInfo {
    let examTitle: String
    let questionNumber: Int?
    let categoryTitle: String?
    let stem: String?
}

/// 题目笔记的完整上下文（题干、材料与译文、选项、答案、解析），供笔记本编写页展示。
struct ExamNoteContext {
    let examTitle: String
    let examTag: String?
    let questionNumber: Int?
    let categoryTitle: String?
    let stemMarkup: String?
    let stem: String
    let material: String?
    let materialMarkup: String?
    let materialTranslation: String?
    let optionsMarkup: [String]
    let options: [String]
    let correctIndex: Int?
    let selectedIndex: Int?
    let analysis: String?
    /// 听力题的逐题音频片段材料 id 与字幕 HTML（非听力题或缺少试卷时为空）。
    let audioMaterialID: String?
    let audioSubtitleHTML: String?

    var isListening: Bool { categoryTitle == ExamCategory.listening.title }
}

/// 从笔记键解析真题题目信息：优先用错题本/收藏本已存条目，否则读取本地已缓存试卷。
@MainActor
enum ExamNoteResolver {
    private struct PaperLite: Decodable {
        let blocks: [BlockLite]

        enum CodingKeys: String, CodingKey {
            case blocks = "671"
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            blocks = (try? c.decode([BlockLite].self, forKey: .blocks)) ?? []
        }
    }

    private struct BlockLite: Decodable {
        let objectId: String?
        let dataType: Int?
        let questionType: Int?
        let index: Int?
        let title: String?
        let items: [String]?
    }

    private static var paperCache: [String: PaperLite] = [:]
    private static var fullPaperCache: [String: ExamPaper] = [:]

    static func clearCache() {
        paperCache.removeAll()
        fullPaperCache.removeAll()
    }

    // MARK: - 缺失试卷自动补全

    private static var paperDownloads: [String: Task<Bool, Never>] = [:]

    /// 判断这条笔记是否缺本地试卷缓存：错题 / 收藏条目自带题目信息时不缺；
    /// 本机已有试卷缓存（无论能否定位到题）时也不缺，避免重复下载。
    /// 返回笔记键中的 examID 作为下载任务标识；无需下载时返回 nil。
    /// - Parameter entriesByID: 批量检查时传入一次性构建的错题 / 收藏查找表，避免每条笔记重新排序扫描。
    static func missingPaperExamID(
        noteKey: String,
        store: AppStore,
        entriesByID: [String: WrongBookEntry]? = nil
    ) -> String? {
        guard let (examID, _) = parseKey(noteKey) else { return nil }
        let baseKey = NoteKey.baseKey(noteKey)
        let entry: WrongBookEntry?
        if let entriesByID {
            entry = entriesByID[baseKey]
        } else {
            entry = store.wrongBookEntry(id: baseKey)
        }
        if let entry {
            let hasQuestion = entry.questionNumber != nil || !(entry.stem ?? "").isEmpty
            if hasQuestion { return nil }
        }
        guard !FileManager.default.fileExists(atPath: ExamPaperLoader.cachedURL(examID: examID).path) else {
            return nil
        }
        guard let exam = ExamStore.shared.allExams.first(where: { ($0.examID ?? "") == examID || $0.key == examID }),
              let tag = exam.tag, !tag.isEmpty,
              let remoteID = exam.examID, !remoteID.isEmpty else { return nil }
        return examID
    }

    /// 从 R2 下载缺失试卷并写入本地缓存（与 `ExamPaperLoader` 同一目录与 JSON 格式）。
    /// 返回 true 表示本次新下载并落盘成功；已有缓存、同一试卷正在下载或失败时返回 false。
    @MainActor
    @discardableResult
    static func downloadPaperIfNeeded(examID: String) async -> Bool {
        let destination = ExamPaperLoader.cachedURL(examID: examID)
        guard !FileManager.default.fileExists(atPath: destination.path) else { return false }
        if let running = paperDownloads[examID] { return await running.value }
        guard let exam = ExamStore.shared.allExams.first(where: { ($0.examID ?? "") == examID || $0.key == examID }),
              let tag = exam.tag, !tag.isEmpty,
              let remoteID = exam.examID, !remoteID.isEmpty else { return false }
        let task = Task { () -> Bool in
            await fetchAndStorePaper(tag: tag, remoteID: remoteID, destination: destination)
        }
        paperDownloads[examID] = task
        let downloaded = await task.value
        paperDownloads[examID] = nil
        if downloaded {
            // 丢弃此前“找不到该题”的解析缓存，并让已缓存的搜索索引重新构建。
            clearCache()
            SearchIndexStore.shared.invalidateExamIndex()
        }
        return downloaded
    }

    /// 下载 → 解压 gzip → 校验 JSON → 原子写入；在通用执行器上运行，不阻塞主线程。
    private nonisolated static func fetchAndStorePaper(tag: String, remoteID: String, destination: URL) async -> Bool {
        guard let url = URL(string: ExamPaperLoader.baseURL + "\(tag)/\(remoteID).json.gz") else { return false }
        var request = URLRequest(url: url)
        request.setValue("NihonList-iOS", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return false }
            let isGzip = data.count > 2 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B
            guard let jsonData = isGzip ? ExamPaperLoader.gunzip(data) : data else { return false }
            guard let decoded = try? JSONDecoder().decode(ExamPaper.self, from: jsonData),
                  !decoded.outline.isEmpty else { return false }
            let fm = FileManager.default
            try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try jsonData.write(to: destination, options: .atomic)
            return true
        } catch {
            return false
        }
    }

    /// 解析 `exam:<examID>:<questionID>`。
    nonisolated static func parseKey(_ key: String) -> (examID: String, questionID: String)? {
        let baseKey = NoteKey.baseKey(key)
        let parts = baseKey.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.first == "exam", parts.count >= 3 else { return nil }
        let comps = Array(parts.dropFirst())
        let examID = comps[0]
        let questionID = comps[1...].joined(separator: ":")
        guard !examID.isEmpty, !questionID.isEmpty else { return nil }
        return (examID, questionID)
    }

    @MainActor
    static func resolve(noteKey: String, store: AppStore) -> ExamNoteQuestionInfo? {
        if let questionID = NoteKey.exerciseQuestionID(noteKey),
           let question = ExerciseBank.shared.question(id: questionID) {
            return ExamNoteQuestionInfo(
                examTitle: "习题",
                questionNumber: nil,
                categoryTitle: "\(question.level) · \(question.exerciseType.title)",
                stem: question.displayPrompt
            )
        }
        guard let (examID, questionID) = parseKey(noteKey) else { return nil }
        let exam = ExamStore.shared.allExams.first { ($0.examID ?? "") == examID || $0.key == examID }
        let entry = store.wrongBookEntry(id: NoteKey.baseKey(noteKey))
        let examTitle = entry?.examTitle ?? exam?.title ?? "真题题目"
        if let entry, entry.questionNumber != nil || !(entry.stem ?? "").isEmpty {
            return ExamNoteQuestionInfo(
                examTitle: examTitle,
                questionNumber: entry.questionNumber,
                categoryTitle: entry.categoryTitle,
                stem: entry.stem
            )
        }
        guard let paper = loadPaper(examID: examID),
              let found = findQuestion(in: paper, questionID: questionID) else {
            return ExamNoteQuestionInfo(examTitle: examTitle, questionNumber: nil, categoryTitle: nil, stem: nil)
        }
        let stem = examSingleLine(found.block.title ?? "")
        return ExamNoteQuestionInfo(
            examTitle: examTitle,
            questionNumber: found.number,
            categoryTitle: found.category.title,
            stem: stem.isEmpty ? nil : stem
        )
    }

    /// 编写页完整上下文：错题 / 收藏条目优先，否则解码本地已缓存试卷。
    @MainActor
    static func resolveContext(
        noteKey: String,
        store: AppStore,
        selectedOverride: Int? = nil
    ) -> ExamNoteContext? {
        if let questionID = NoteKey.exerciseQuestionID(noteKey),
           let question = ExerciseBank.shared.question(id: questionID) {
            let entry = store.wrongBookEntry(id: NoteKey.baseKey(noteKey))
            let analysis = question.displayAnalysis
            return ExamNoteContext(
                examTitle: "习题",
                examTag: question.level,
                questionNumber: nil,
                categoryTitle: question.exerciseType.title,
                stemMarkup: nil,
                stem: question.displayPrompt,
                material: nil,
                materialMarkup: nil,
                materialTranslation: question.translationZh.isEmpty ? nil : question.translationZh,
                optionsMarkup: question.options,
                options: question.options,
                correctIndex: question.answerIndex,
                selectedIndex: selectedOverride
                    ?? ExerciseProgressStore.shared.answer(questionID: questionID)
                    ?? entry?.selectedIndex,
                analysis: analysis.isEmpty ? nil : analysis,
                audioMaterialID: nil,
                audioSubtitleHTML: nil
            )
        }
        guard let (examID, questionID) = parseKey(noteKey) else { return nil }
        let exam = ExamStore.shared.allExams.first { ($0.examID ?? "") == examID || $0.key == examID }
        let progressAnswer = ExamProgressStore.shared.answer(examID: examID, questionID: questionID)
        if let entry = store.wrongBookEntry(id: NoteKey.baseKey(noteKey)) {
            let options = entry.options ?? []
            let markup = entry.optionsMarkup ?? options
            return ExamNoteContext(
                examTitle: entry.examTitle ?? exam?.title ?? "真题题目",
                examTag: entry.examTag ?? exam?.tag,
                questionNumber: entry.questionNumber,
                categoryTitle: entry.categoryTitle,
                stemMarkup: entry.stemMarkup,
                stem: entry.stem ?? "",
                material: entry.material,
                materialMarkup: entry.materialMarkup,
                materialTranslation: entry.materialTranslation,
                optionsMarkup: markup,
                options: options,
                correctIndex: entry.correctIndex,
                selectedIndex: selectedOverride ?? entry.selectedIndex ?? progressAnswer,
                analysis: entry.analysis,
                audioMaterialID: entry.audioMaterialID,
                audioSubtitleHTML: entry.audioSubtitleHTML
            )
        }
        guard let paper = loadFullPaper(examID: examID),
              let found = findFullQuestion(in: paper, questionID: questionID) else { return nil }
        let q = found.question
        let text = paper.texts[q.id]
        let ctx = paper.context(forQuestionID: q.id)
        let plainOptions = text?.optionLines ?? (q.block.options ?? []).map { examSingleLine($0) }
        let rawOptions = q.block.options ?? plainOptions
        let analysis = text?.plainAnalysis ?? ""
        let isListening = found.category == .listening
        return ExamNoteContext(
            examTitle: exam?.title ?? "真题题目",
            examTag: exam?.tag,
            questionNumber: q.number,
            categoryTitle: found.category.title,
            stemMarkup: q.block.title,
            stem: text?.lineTitle ?? "",
            material: ctx?.material,
            materialMarkup: ctx?.materialMarkup,
            materialTranslation: ctx?.materialTranslation,
            optionsMarkup: rawOptions,
            options: plainOptions,
            correctIndex: Int(q.block.rightAnswer ?? ""),
            selectedIndex: selectedOverride ?? progressAnswer,
            analysis: analysis.isEmpty ? nil : analysis,
            audioMaterialID: isListening ? ctx?.materialID : nil,
            audioSubtitleHTML: isListening ? ctx?.subtitleHTML : nil
        )
    }

    private static func loadPaper(examID: String) -> PaperLite? {
        if let cached = paperCache[examID] { return cached }
        let url = ExamPaperLoader.cachedURL(examID: examID)
        guard let data = try? Data(contentsOf: url),
              let paper = try? JSONDecoder().decode(PaperLite.self, from: data) else { return nil }
        if paperCache.count >= 32 { paperCache.removeAll() }
        paperCache[examID] = paper
        return paper
    }

    private static func loadFullPaper(examID: String) -> ExamPaper? {
        if let cached = fullPaperCache[examID] { return cached }
        let url = ExamPaperLoader.cachedURL(examID: examID)
        guard let data = try? Data(contentsOf: url),
              let paper = try? JSONDecoder().decode(ExamPaper.self, from: data) else { return nil }
        if fullPaperCache.count >= 4 { fullPaperCache.removeAll() }
        fullPaperCache[examID] = paper
        return paper
    }

    private static func findFullQuestion(
        in paper: ExamPaper,
        questionID: String
    ) -> (number: Int, category: ExamCategory, question: ExamQuestion)? {
        for section in paper.outline {
            for item in section.items {
                if case .question(let q) = item, q.id == questionID {
                    return (q.number, section.category, q)
                }
            }
        }
        return nil
    }

    /// 与搜索索引相同的顺序推导题号与所属板块。
    private static func findQuestion(
        in paper: PaperLite,
        questionID: String
    ) -> (number: Int, category: ExamCategory, block: BlockLite)? {
        var byID: [String: BlockLite] = [:]
        byID.reserveCapacity(paper.blocks.count)
        for block in paper.blocks {
            if let oid = block.objectId, !oid.isEmpty { byID[oid] = block }
        }
        let headers = paper.blocks.filter { $0.dataType == 20 }
        var number = 0
        for category in ExamCategory.allCases {
            let catHeaders = headers
                .filter { ExamCategory.from(questionType: $0.questionType) == category }
                .sorted { ($0.index ?? 0) < ($1.index ?? 0) }
            for header in catHeaders {
                for childID in header.items ?? [] {
                    guard let child = byID[childID] else { continue }
                    if child.dataType == 22 {
                        number += 1
                        if child.objectId == questionID { return (number, category, child) }
                    } else if child.dataType == 21 {
                        for qid in child.items ?? [] {
                            guard let q = byID[qid], q.dataType == 22 else { continue }
                            number += 1
                            if q.objectId == questionID { return (number, category, q) }
                        }
                    }
                }
            }
        }
        return nil
    }
}

/// 笔记题目上下文按需补全：真题笔记只保存 `exam:<examID>:<questionID>` 与内容，
/// 当笔记来自其他设备（经云端同步）而本机没有对应试卷缓存时，解析不出题号与题干。
/// 这里负责触发后台下载缺失试卷，成功后递增 `revision`，让笔记列表、编辑页与搜索重新解析。
@MainActor
final class NoteContextLoader: ObservableObject {
    static let shared = NoteContextLoader()

    /// 每成功补全一套缺失试卷递增一次。
    @Published private(set) var revision = 0

    private var preparingExamIDs: Set<String> = []
    private var failedAt: [String: Date] = [:]

    private init() {}

    /// 为单条笔记触发缺失试卷补全；无需补全时直接返回。
    func prepare(noteKey: String, store: AppStore) {
        guard let examID = ExamNoteResolver.missingPaperExamID(noteKey: noteKey, store: store) else { return }
        prepare(examID: examID)
    }

    /// 批量触发（笔记列表 / 搜索快照中的全部笔记键）。
    /// 先一次性建立错题 / 收藏查找表，避免在循环里反复排序扫描整个错题本。
    func prepare(keys: [String], store: AppStore) {
        let examKeys = keys.filter { $0.hasPrefix("exam:") }
        guard !examKeys.isEmpty else { return }
        var entriesByID: [String: WrongBookEntry] = [:]
        for entry in store.wrongBookEntries() {
            entriesByID[entry.id] = entry
        }
        for key in examKeys {
            guard let examID = ExamNoteResolver.missingPaperExamID(
                noteKey: key,
                store: store,
                entriesByID: entriesByID
            ) else { continue }
            prepare(examID: examID)
        }
    }

    private func prepare(examID: String) {
        guard !preparingExamIDs.contains(examID) else { return }
        // 下载失败后 30 秒内不重复请求，离线时避免每次刷新都发请求。
        if let failed = failedAt[examID], Date().timeIntervalSince(failed) < 30 { return }
        preparingExamIDs.insert(examID)
        Task { [weak self] in
            let downloaded = await ExamNoteResolver.downloadPaperIfNeeded(examID: examID)
            guard let self else { return }
            self.preparingExamIDs.remove(examID)
            if downloaded {
                self.failedAt[examID] = nil
                self.revision &+= 1
            } else {
                self.failedAt[examID] = Date()
            }
        }
    }
}
