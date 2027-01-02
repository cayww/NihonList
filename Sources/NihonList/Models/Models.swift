import Foundation
import CoreGraphics

// MARK: - Vocabulary (decoded from Resources/vocab.json, extracted from the CC BY-NC 4.0 deck)

struct Sentence: Codable, Hashable {
    var t: String?
    var j: String
    var r: String?
    var z: String
}

struct VocabWord: Codable, Identifiable, Hashable {
    var id: String
    var w: String
    var k: String
    var m: String
    var l: String
    var a: String?
    var p: String?
    var n: String?
    var t: [String]?
    var s: [Sentence]?
    /// 词频排名（1 = 最高频；来自 gokan-dataset 词频索引，未匹配到的词为 nil）。
    var fr: Int? = nil

    /// 展示用来源标签：将资源里的拼音式书目标签转换为中文，内部筛选仍保留原始标签值。
    var displayTags: [String] {
        (t ?? []).map(Self.displayTag)
    }

    static func displayTag(_ tag: String) -> String {
        switch tag {
        case "lvbaoshu": return "绿宝书"
        case "baibaoshu": return "白宝书"
        default: return tag
        }
    }
}

struct VocabFile: Codable {
    var version: Int
    var levels: [String]
    var count: Int
    var words: [VocabWord]
}

/// 词汇精选合集：来自开源项目 Kotoba（MIT）JLPT 阅读题库的本地匹配 id 集合。
struct VocabCollection: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var note: String
    var ids: [String]
}

struct VocabCollectionFile: Codable {
    var version: Int
    /// 内置合集文件可能包含来源字段。
    var source: String?
    var collections: [VocabCollection]
}

enum JLPTLevel: String, Codable, CaseIterable, Identifiable {
    case n5 = "N5"
    case n4 = "N4"
    case n3 = "N3"
    case n2 = "N2"
    case n1 = "N1"
    /// 未标注级别的通用词（`vocab.json` 中 `l == ""`）。
    case unleveled = ""

    var id: String { rawValue.isEmpty ? "unleveled" : rawValue }

    var title: String {
        switch self {
        case .n5: return "JLPT N5"
        case .n4: return "JLPT N4"
        case .n3: return "JLPT N3"
        case .n2: return "JLPT N2"
        case .n1: return "JLPT N1"
        case .unleveled: return "其他词汇"
        }
    }

    var subtitle: String {
        switch self {
        case .n5: return "入门 · 基础词汇"
        case .n4: return "初级 · 日常词汇"
        case .n3: return "中级 · 进阶词汇"
        case .n2: return "中高级 · 实用词汇"
        case .n1: return "高级 · 综合词汇"
        case .unleveled: return "绿宝书 / 白宝书等 · 未标 JLPT 级别"
        }
    }

    var wordCount: Int { VocabStore.shared.words(for: self).count }
}

/// 内置词库版本：标准（原版 10,654 词）与扩展（50,672 词，含未分级）。
enum VocabLibrary: String, CaseIterable, Identifiable {
    case standard
    case extended

    var id: String { rawValue }

    var title: String {
        self == .standard ? "标准词库" : "扩展词库"
    }

    var detail: String {
        self == .standard ? "10,654 词 · N5–N1" : "50,672 词 · N5–N1 与扩展词书"
    }

    var vocabResource: String {
        self == .standard ? "vocab" : "vocab_ext"
    }

    var collectionsResource: String {
        self == .standard ? "vocab_collections" : "vocab_collections_ext"
    }

    var levels: [JLPTLevel] {
        self == .standard ? [.n5, .n4, .n3, .n2, .n1] : [.n5, .n4, .n3, .n2, .n1, .unleveled]
    }

    /// 计划键前缀，区分标准库与扩展库的同名级别、合集。
    var planKeyPrefix: String {
        rawValue + ":"
    }
}

/// 内置语法库版本：标准（1,335 条）与扩展（3,319 条，含未分级）。
enum GrammarLibrary: String, CaseIterable, Identifiable {
    case standard
    case extended

    var id: String { rawValue }

    var title: String {
        self == .standard ? "标准语法库" : "扩展语法库"
    }

    var detail: String {
        self == .standard ? "1,335 条 · N5–N1" : "3,319 条 · N5–N1 与扩展词书"
    }

    var grammarResource: String {
        self == .standard ? "grammar" : "grammar_ext"
    }

    var levels: [String] {
        self == .standard ? ["N5", "N4", "N3", "N2", "N1"] : ["N5", "N4", "N3", "N2", "N1", GrammarStore.unleveledTag]
    }

    var planKeyPrefix: String {
        rawValue + ":"
    }
}

// MARK: - Plan & progress models

enum StudyMode: String, CaseIterable, Identifiable, Hashable {
    case words
    case grammar
    case exam

    var id: String { rawValue }

    var title: String {
        switch self {
        case .words: return "单词"
        case .grammar: return "语法"
        case .exam: return "真题"
        }
    }
}

enum DisplayMode: String, Codable, CaseIterable, Identifiable {
    case bilingual
    case japaneseOnly
    case chineseOnly

    var id: String { rawValue }
    var title: String {
        switch self {
        case .bilingual: return "双语"
        case .japaneseOnly: return "只显示日语"
        case .chineseOnly: return "只显示中文"
        }
    }
}

enum SingleStyle: String, Codable, CaseIterable, Identifiable {
    case slide
    case hidden

    var id: String { rawValue }
    var title: String {
        switch self {
        case .slide: return "侧滑样式"
        case .hidden: return "隐藏样式"
        }
    }
}

/// 记语法行点击行为：与记单词的 TapBehavior 完全对齐（发音即系统 TTS 朗读句型），按左右半区区分。
/// 点按不展开详情，展开详情统一走长按。
enum GrammarTapBehavior: String, Codable, CaseIterable, Identifiable {
    case `default`
    case leftSpeakOnly
    case rightSpeakOnly
    case speakOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .default: return "默认（不熟 +1）"
        case .leftSpeakOnly: return "左侧仅发音"
        case .rightSpeakOnly: return "右侧仅发音"
        case .speakOnly: return "仅发音"
        }
    }

    var detail: String {
        switch self {
        case .default:
            return "点任意位置：朗读句型，并让「不熟次数」加 1"
        case .leftSpeakOnly:
            return "点左侧仅朗读句型；点右侧朗读句型，并让「不熟次数」加 1"
        case .rightSpeakOnly:
            return "点右侧仅朗读句型；点左侧朗读句型，并让「不熟次数」加 1"
        case .speakOnly:
            return "点任意位置仅朗读句型，不改变「不熟次数」"
        }
    }
}

enum TapBehavior: String, Codable, CaseIterable, Identifiable {
    case `default`
    case leftSpeakOnly
    case rightSpeakOnly
    case speakOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .default: return "默认（不熟 +1）"
        case .leftSpeakOnly: return "左侧仅发音"
        case .rightSpeakOnly: return "右侧仅发音"
        case .speakOnly: return "仅发音"
        }
    }

    var detail: String {
        switch self {
        case .default:
            return "点任意位置：发音，并让「不会程度」加 1"
        case .leftSpeakOnly:
            return "点左侧仅发音；点右侧发音，并让「不会程度」加 1"
        case .rightSpeakOnly:
            return "点右侧仅发音；点左侧发音，并让「不会程度」加 1"
        case .speakOnly:
            return "点任意位置仅发音，不改变「不会程度」"
        }
    }
}

enum SortMode: String, Codable, CaseIterable, Identifiable {
    case initial
    case frequency
    case alphabetical
    case random
    case hardFirst

    var id: String { rawValue }

    func title(sequential: Bool) -> String {
        switch self {
        case .initial: return sequential ? "初始排列" : "初始排列"
        case .frequency: return "高频优先"
        case .alphabetical: return "按假名排序"
        case .random: return "随机打乱"
        case .hardFirst: return "不会的词排在前面"
        }
    }
}

struct OnlineDictionary: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var url: String
    var enabled: Bool
    var builtin: Bool
}

/// 应用设置快照。
/// 全部配置项实际持久化在 `UserDefaults`，由 `UserSettingsDefaults` 扩展提供计算属性。
struct AppSettings {
    /// 配置实际读写的 UserDefaults；默认使用标准域，测试可注入隔离 suite。
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// 当前生效的 AI 服务商（按接口域名自动识别）。
    var aiProvider: AIProvider {
        AIProvider.matching(endpoint: aiEndpoint) ?? .custom
    }

    static let defaultDictionaries: [OnlineDictionary] = [
        OnlineDictionary(id: "youdao", name: "有道日语词典", url: "https://dict.youdao.com/result?word=@word@&lang=ja", enabled: true, builtin: true),
        OnlineDictionary(id: "weblio", name: "Weblio 日中中日", url: "https://cjjc.weblio.jp/content/@word@", enabled: true, builtin: true),
        OnlineDictionary(id: "weblio-jp", name: "Weblio 国語辞典", url: "https://www.weblio.jp/content/@word@", enabled: true, builtin: true),
        OnlineDictionary(id: "jisho", name: "Jisho", url: "https://jisho.org/search/@word@", enabled: true, builtin: true),
        OnlineDictionary(id: "takoboto", name: "Takoboto", url: "https://takoboto.jp/?q=@word@", enabled: false, builtin: true),
        OnlineDictionary(id: "bing", name: "必应搜索", url: "https://cn.bing.com/search?q=@word@", enabled: false, builtin: true),
    ]
}

extension AppSettings {
    var vocabLibrary: VocabLibrary {
        if let raw = vocabLibraryRaw, let lib = VocabLibrary(rawValue: raw) { return lib }
        return .standard
    }

    var grammarLibrary: GrammarLibrary {
        if let raw = grammarLibraryRaw, let lib = GrammarLibrary(rawValue: raw) { return lib }
        return .standard
    }

    var grammarDefaultLevel: String {
        if let raw = grammarDefaultLevelRaw,
           raw == GrammarStore.allLevelTag || GrammarStore.shared.levels.contains(raw) {
            return raw
        }
        return GrammarStore.allLevelTag
    }

    var dictationRepeatCountValue: Int { dictationRepeatCount ?? 2 }

    var dictationIntervalValue: Double { dictationInterval ?? 1.0 }

    var dictationAutoNextValue: Bool { dictationAutoNext ?? true }

    var dictationLoopPlaylistValue: Bool { dictationLoopPlaylist ?? true }

    var dictationContentMode: DisplayMode {
        if let raw = dictationContentModeRaw, let mode = DisplayMode(rawValue: raw) {
            return mode
        }
        return .chineseOnly
    }

}

struct WordState: Codable, Equatable {
    var hardness: Int = 0
    var starredAt: Date?
    var meaningOverride: String?
}

struct PlanConfig: Codable, Equatable {
    static let defaultReviewOffsets = [15, 7, 4, 2, 1]

    var level: JLPTLevel
    var totalLists: Int
    var sequential: Bool
    var seed: UInt64
    var createdAt: Date
    /// 可选：自定义复习间隔（相对初次记忆的天数），nil 使用默认 15/7/4/2/1。
    var customReviewOffsets: [Int]? = nil
    /// 可选：词书 / 精选合集 ID；为 nil 表示按 JLPT 级别划分。
    var collectionID: String? = nil
    /// 内置词库版本；nil 表示标准词库。
    var libraryRaw: String? = nil

    var library: VocabLibrary {
        if let raw = libraryRaw, let lib = VocabLibrary(rawValue: raw) { return lib }
        return .standard
    }

    var effectiveReviewOffsets: [Int] {
        let list = (customReviewOffsets ?? PlanConfig.defaultReviewOffsets).filter { $0 > 0 }
        return list.isEmpty ? PlanConfig.defaultReviewOffsets : list
    }
}

struct PlanProgress: Codable, Equatable {
    var config: PlanConfig
    var lists: [[String]]
    var dayDone: [String: [String]]
    var known: [String: [String]]
    var currentDay: Int
    var sortMode: SortMode
    var shuffleSeed: UInt64
    /// 可选：计划开始日期（yyyy-MM-dd）；晚于今天时表示计划延后到该日开始显示。nil 表示立即开始。
    var startDate: String? = nil
}

/// 每日学习记录，用于打卡日历与统计。
struct StudyDayRecord: Codable, Equatable {
    var learned: Int = 0
    var reviewed: Int = 0
    var quizCorrect: Int = 0
    var quizTotal: Int = 0
    /// 单词 / 语法测试分项。
    var wordQuizCorrect: Int = 0
    var wordQuizTotal: Int = 0
    var grammarQuizCorrect: Int = 0
    var grammarQuizTotal: Int = 0
    /// 语法记忆 / 复习条数。
    var grammarLearned: Int = 0
    var grammarReviewed: Int = 0
    /// 当日打卡是否成功：当天该模式的全部任务（新学 + 当天所有复习）都完成才为 true。
    var wordCheckedIn: Bool = false
    var grammarCheckedIn: Bool = false
    /// 当日打卡成功对应的计划键（可能一天内先后打卡多个计划，因此用数组）。
    var wordCheckedPlanKeys: [String] = []
    var grammarCheckedPlanKeys: [String] = []
    /// 当日整体计划是否全部完成：当天计划内的单词 / 语法模块都完成才为 true；真题不计入。
    var planCheckedIn: Bool = false
    /// 习题练习分项：与单词 / 语法 / 真题统计分开记录；没有习题记录的日期保持 nil。
    var exerciseTotal: Int? = nil
    var exerciseCorrect: Int? = nil

    /// 任意学习 / 测试 / 习题活动（不代表当天已打卡）。
    var hasActivity: Bool {
        learned > 0 || reviewed > 0 || quizTotal > 0
            || grammarLearned > 0 || grammarReviewed > 0
            || (exerciseTotal ?? 0) > 0 || (exerciseCorrect ?? 0) > 0
    }
}

/// AI 释义缓存类型：单词 / 语法 / 真题题目。
enum AIExplanationKind: String {
    case word
    case grammar
    case examQuestion
    case sentence
}

/// AI 释义缓存条目：生成成功后保存，重新生成时覆盖 content 与 updatedAt（保留 createdAt）。
struct AIExplanation: Codable, Hashable {
    var content: String
    var provider: String?
    var model: String?
    var createdAt: Date
    var updatedAt: Date
}

/// 一次学习会话的时长（供学习时长与学习报告统计）。
struct StudySession: Codable, Hashable, Identifiable {
    var id: String
    var startedAt: Date
    var endedAt: Date
    var durationSeconds: Int
    /// word / grammar / exam / dictation
    var kind: String
}

/// 手写纸张样式：空白、横线、方格、点阵；仅随记保存该选择，nil 表示空白。
enum NotePaperStyle: String, Codable, CaseIterable, Identifiable, Hashable {
    case blank
    case ruled
    case grid
    case dotted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blank: return "空白"
        case .ruled: return "横线"
        case .grid: return "方格"
        case .dotted: return "点阵"
        }
    }

    var systemImage: String {
        switch self {
        case .blank: return "square"
        case .ruled: return "line.3.horizontal"
        case .grid: return "square.grid.3x3"
        case .dotted: return "circle.grid.3x3.fill"
        }
    }
}

/// 手写纸张线距密度：窄 / 标准 / 宽；nil 表示标准。
enum NotePaperDensity: String, Codable, CaseIterable, Identifiable, Hashable {
    case narrow
    case standard
    case wide

    var id: String { rawValue }

    var title: String {
        switch self {
        case .narrow: return "窄"
        case .standard: return "标准"
        case .wide: return "宽"
        }
    }

    var accessibilityTitle: String { "\(title)线距" }
}

/// PencilKit 画布坐标系中的行框；用于在墨迹编辑后把旧识别结果重新映射到新的页面布局。
struct HandwritingDrawingRect: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(rect: CGRect) {
        self.x = Double(rect.minX)
        self.y = Double(rect.minY)
        self.width = Double(rect.width)
        self.height = Double(rect.height)
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}

/// 手写识别出的一行文字及其在整篇手写页面中的位置。
/// `x/y/width/height` 为相对整篇手写文档宽高的归一化坐标，`page` 为 1 开始的页码。
struct NoteHandwritingLine: Codable, Hashable, Sendable {
    var text: String
    var page: Int
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    var confidence: Float
    /// 同一位置其它识别引擎 / 语言请求给出的候选文本，用于多语言融合后的检索与纠错。
    var alternatives: [String]? = nil
    /// 画布坐标行框；用于墨迹局部修改后保留未改动区域的旧识别结果。
    var drawingRect: HandwritingDrawingRect? = nil
    /// 该行范围内笔迹几何的指纹；指纹未变化时才保留旧识别文本，避免整篇重识别造成文字抖动。
    var strokeSignature: String? = nil
    /// iOS 27 笔画识别返回的该行笔画 ID；用于编辑后只重新识别发生变化的笔画。
    var strokeIDs: [String]? = nil
}

/// 一次手写识别任务的完整结果；`inkHash` 对应被识别墨迹的 SHA256，用于丢弃过期结果。
struct HandwritingOCRResult: Codable, Hashable, Sendable {
    var text: String
    var lines: [NoteHandwritingLine]
    /// 整篇文档可检索的候选文本（包含多语言候选 / PKStrokeRecognizer 的 indexableContent）。
    var indexText: String? = nil
    /// iOS 27 识别时整篇绘图包含的全部笔画 ID；用于区分新增笔画与未被任何行收录的旧笔画。
    var strokeIDs: [String]? = nil
    var inkHash: String
    var version: Int
    var recognizedAt: Date
}

/// 用户个人笔记（Markdown 文字 + 可选 Apple Pencil 手写墨迹）。
/// 既挂在单词 / 语法 / 题目上，也支持 `custom:<UUID>` 的独立随记。
struct UserNote: Codable, Hashable {
    var content: String
    var createdAt: Date
    var updatedAt: Date
    /// 手写墨迹（PencilKit `PKDrawing.dataRepresentation()`）；nil 表示没有手写内容。
    var inkData: Data? = nil
    /// 随记标题；关联合并笔记为 nil。
    var title: String? = nil
    /// 随记标签（不带 #，可多个）；nil 表示没有标签。
    var tags: [String]? = nil
    /// 随记是否置顶；nil / false 表示未置顶。
    var isPinned: Bool? = nil
    /// 笔记手写纸张样式；nil 表示空白。
    var paperStyle: NotePaperStyle? = nil
    /// 笔记手写纸张线距密度；nil 表示标准密度。
    var paperDensity: NotePaperDensity? = nil
    /// 手写画布页数；nil 表示按笔迹范围自动推断。
    var handwritingPageCount: Int? = nil
    /// 单个逻辑页在绘图坐标中的高度；跨设备复用同一页高，避免页码和跳页随屏幕比例变化。
    var handwritingPageHeight: Double? = nil
    /// 手写识别文本；nil 表示尚未识别，空字符串表示已识别但没有文字。
    var handwritingOCRText: String? = nil
    /// 多语言候选 / 引擎索引文本；与主文本一起参与搜索，不直接展示在界面上。
    var handwritingOCRIndexText: String? = nil
    /// 手写逐行识别结果，供后续按页定位与高亮。
    var handwritingOCRLines: [NoteHandwritingLine]? = nil
    /// 上述识别结果对应的墨迹 SHA256。
    var handwritingOCRInkHash: String? = nil
    /// iOS 27 识别时整篇绘图包含的全部笔画 ID。
    var handwritingOCRStrokeIDs: [String]? = nil
    /// 识别模型 / 算法版本；升级后可据此重新识别。
    var handwritingOCRVersion: Int? = nil
    /// 最近一次手写识别完成时间。
    var handwritingOCRUpdatedAt: Date? = nil
    /// 用户是否手动校正过识别结果；校正后跳过自动重识别，直到墨迹变化或用户主动重新识别。
    var handwritingOCRUserCorrected: Bool? = nil
    /// 墨迹刚被编辑前留下的旧识别结果；后台重识别时用它稳定未改动区域，识别完成后清空。
    var handwritingOCRBaselineText: String? = nil
    var handwritingOCRBaselineLines: [NoteHandwritingLine]? = nil
    var handwritingOCRBaselineStrokeIDs: [String]? = nil
    var handwritingOCRBaselineVersion: Int? = nil
    /// 本地记录的字段级最后编辑时间（键为 NoteSyncField.rawValue）；仅用于同步冲突裁决，不发布到同步文件。
    var syncFieldEditedAt: [String: Date]? = nil

    var hasInk: Bool { !(inkData ?? Data()).isEmpty }

    /// 编辑前补齐尚未记录的字段编辑时间，避免未改字段借用新的 updatedAt 冒充刚编辑过。
    mutating func seedSyncFieldEditedAtIfNeeded() {
        guard syncFieldEditedAt == nil else { return }
        var map: [String: Date] = [:]
        for field in NoteSyncField.allCases {
            switch field {
            case .createdAt:
                map[field.rawValue] = createdAt
            case .ocrResult, .ocrBaseline, .ocrUserCorrected:
                map[field.rawValue] = handwritingOCRUpdatedAt ?? updatedAt
            default:
                map[field.rawValue] = updatedAt
            }
        }
        syncFieldEditedAt = map
    }

    mutating func markSyncFieldsEdited(_ fields: [NoteSyncField], at date: Date) {
        guard !fields.isEmpty else { return }
        var map = syncFieldEditedAt ?? [:]
        for field in fields {
            map[field.rawValue] = date
        }
        syncFieldEditedAt = map
    }

    /// 清除与旧墨迹绑定的手写识别结果；墨迹变化后旧结果不能再用于搜索或定位。
    mutating func clearHandwritingOCR() {
        handwritingOCRText = nil
        handwritingOCRIndexText = nil
        handwritingOCRLines = nil
        handwritingOCRInkHash = nil
        handwritingOCRStrokeIDs = nil
        handwritingOCRVersion = nil
        handwritingOCRUpdatedAt = nil
        handwritingOCRUserCorrected = nil
        handwritingOCRBaselineText = nil
        handwritingOCRBaselineLines = nil
        handwritingOCRBaselineStrokeIDs = nil
        handwritingOCRBaselineVersion = nil
    }

    /// 墨迹编辑前先保存旧识别结果作为稳定基线，再清空当前可检索结果等待重新识别。
    /// 若上一次编辑的结果尚未识别完成，则沿用最初的基线，避免连续编辑把旧结果丢掉。
    mutating func captureHandwritingOCRBaselineForEdit() {
        let baselineText = handwritingOCRText ?? handwritingOCRBaselineText
        let baselineLines = handwritingOCRLines ?? handwritingOCRBaselineLines
        let baselineStrokeIDs = handwritingOCRStrokeIDs ?? handwritingOCRBaselineStrokeIDs
        let baselineVersion = handwritingOCRVersion ?? handwritingOCRBaselineVersion
        clearHandwritingOCR()
        handwritingOCRBaselineText = baselineText
        handwritingOCRBaselineLines = baselineLines
        handwritingOCRBaselineStrokeIDs = baselineStrokeIDs
        handwritingOCRBaselineVersion = baselineVersion
    }

    /// 当前手写内容的所有可检索文本候选：主文本、引擎索引文本以及逐行候选。
    var handwritingSearchCandidates: [String] {
        var result: [String] = []
        func append(_ raw: String?) {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !trimmed.isEmpty,
                  !result.contains(trimmed) else { return }
            result.append(trimmed)
        }
        append(handwritingOCRText)
        if let lines = handwritingOCRLines {
            for line in lines {
                append(line.text)
                for alternative in line.alternatives ?? [] {
                    append(alternative)
                }
            }
        }
        if let indexText = handwritingOCRIndexText {
            for part in indexText.components(separatedBy: .newlines) {
                append(part)
            }
        }
        return result
    }

    /// 合并后的手写检索文本；不是 nil 时参与列表 / 全局搜索。
    var handwritingSearchText: String? {
        let candidates = handwritingSearchCandidates
        return candidates.isEmpty ? nil : candidates.joined(separator: "\n")
    }

    /// 是否有可用于搜索的手写识别文本。
    var hasSearchableHandwriting: Bool {
        handwritingSearchText != nil
    }

    /// 清洗后的标签列表。
    var effectiveTags: [String] {
        (tags ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// 列表与搜索展示用标题：优先自定义标题，其次正文首行，再次手写识别文本首行，最后按手写/空白回退。
    var displayTitle: String {
        let cleanTitle = Self.normalizedTitle(title ?? "")
        if !cleanTitle.isEmpty { return cleanTitle }
        return Self.autoTitle(
            content: content,
            handwritingOCRText: handwritingOCRText,
            hasInk: hasInk,
            createdAt: createdAt
        )
    }

    /// 单行标题长度上限：手工标题与派生标题共用。
    static let titleMaxLength = 40

    /// 单行标题规范化：空白与换行折叠为单个空格、去首尾空白，并按统一上限截断。
    static func normalizedTitle(_ raw: String) -> String {
        let words = raw.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        return String(words.joined(separator: " ").prefix(titleMaxLength))
    }

    /// 正文派生的自动标题候选：第一条非空 Markdown 行去掉块级/行内标记后的纯文本；没有可用文本时返回 nil。
    static func derivedTitleCandidate(from content: String) -> String? {
        for rawLine in normalizedLines(content) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let stripped = stripBlockMarkdown(trimmed)
            guard !stripped.isEmpty else { continue }
            let plain = inlinePlainText(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !plain.isEmpty else { continue }
            let normalized = normalizedTitle(plain)
            return normalized.isEmpty ? nil : normalized
        }
        return nil
    }

    /// 从 Markdown 正文派生纯文本标题：剥掉标题井号、引用、列表、任务框与行内标记。
    static func derivedTitle(from content: String, fallback: String = "未命名笔记") -> String {
        derivedTitleCandidate(from: content) ?? fallback
    }

    /// 无自定义标题时的自动标题：正文首行 → 手写识别文本首行 →「手写笔记 · 月日」→「未命名笔记」。
    static func autoTitle(
        content: String,
        handwritingOCRText: String?,
        hasInk: Bool,
        createdAt: Date
    ) -> String {
        if let fromContent = derivedTitleCandidate(from: content) { return fromContent }
        if let ocr = handwritingOCRText, let fromOCR = derivedTitleCandidate(from: ocr) { return fromOCR }
        if hasInk { return "手写笔记 · \(handwritingFallbackDateFormatter.string(from: createdAt))" }
        return "未命名笔记"
    }

    private static let handwritingFallbackDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日"
        return formatter
    }()

    /// 列表摘要用的 Markdown 纯文本：去掉块级标记与行内标记，保留可读内容。
    static func plainText(from content: String, limit: Int? = nil) -> String {
        var lines: [String] = []
        for rawLine in normalizedLines(content) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let stripped = stripBlockMarkdown(trimmed)
            guard !stripped.isEmpty else { continue }
            let plain = inlinePlainText(stripped).trimmingCharacters(in: .whitespacesAndNewlines)
            if !plain.isEmpty { lines.append(plain) }
        }
        var joined = lines.joined(separator: " ")
        if let limit, limit > 0, joined.count > limit {
            joined = String(joined.prefix(limit)) + "…"
        }
        return joined
    }

    private static func normalizedLines(_ content: String) -> [String] {
        content
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    /// 剥掉单行开头可重复出现的块级 Markdown 标记（标题 / 引用 / 列表 / 任务框 / 分隔线 / 代码围栏）。
    private static func stripBlockMarkdown(_ original: String) -> String {
        var current = original.trimmingCharacters(in: .whitespacesAndNewlines)
        var didStrip = true
        while didStrip {
            didStrip = false
            guard !current.isEmpty else { return "" }

            let compact = current.replacingOccurrences(of: " ", with: "")
            if compact.count >= 3,
               let first = compact.first,
               "-*_".contains(first),
               Set(compact).count == 1 {
                return ""
            }
            if current.hasPrefix("```") { return "" }

            // 标题：1...6 个 #；去掉可选的闭合 # 串。
            let hashes = current.prefix(while: { $0 == "#" }).count
            if (1...6).contains(hashes) {
                var rest = String(current.dropFirst(hashes)).trimmingCharacters(in: .whitespaces)
                let trailingHashes = rest.reversed().prefix(while: { $0 == "#" }).count
                if trailingHashes > 0, trailingHashes < rest.count {
                    let beforeIndex = rest.index(rest.endIndex, offsetBy: -trailingHashes)
                    let before = rest[rest.index(before: beforeIndex)]
                    if before == " " || before == "\t" {
                        rest = String(rest[..<beforeIndex]).trimmingCharacters(in: .whitespaces)
                    }
                }
                if rest.isEmpty { return "" }
                current = rest
                didStrip = true
                continue
            }

            if current.hasPrefix(">") {
                current = String(current.dropFirst()).trimmingCharacters(in: .whitespaces)
                didStrip = true
                continue
            }

            if let first = current.first, "-*+".contains(first) {
                let after = current.dropFirst()
                if after.first == " " || after.first == "\t" {
                    current = after.trimmingCharacters(in: .whitespaces)
                    didStrip = true
                    continue
                }
            }

            let digits = current.prefix(while: { $0.isNumber })
            if !digits.isEmpty, digits.count <= 3 {
                let afterDigits = current.dropFirst(digits.count)
                if let marker = afterDigits.first, marker == "." || marker == ")",
                   afterDigits.dropFirst().first == " " {
                    current = afterDigits.dropFirst().trimmingCharacters(in: .whitespaces)
                    didStrip = true
                    continue
                }
            }

            for prefix in ["[ ] ", "[x] ", "[X] "] where current.hasPrefix(prefix) {
                current = String(current.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                didStrip = true
                break
            }
        }
        return current
    }

    private static func inlinePlainText(_ text: String) -> String {
        guard let attributed = try? AttributedString(
            markdown: text,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace
            )
        ) else {
            return text
        }
        return String(attributed.characters)
    }
}

/// 个人笔记键的统一约定：`word:` / `grammar:` / `exam:` / `exercise:` 为关联笔记，`custom:` 为随记。
enum NoteKey {
    static let customPrefix = "custom:"
    static let exercisePrefix = "exercise:"
    static let conflictMarker = ":conflict-"

    /// 解析 `exercise:<questionID>`，返回题库题目 id；非习题笔记返回 nil。
    static func exerciseQuestionID(_ key: String) -> String? {
        let base = baseKey(key)
        guard base.hasPrefix(exercisePrefix) else { return nil }
        let id = String(base.dropFirst(exercisePrefix.count))
        return id.isEmpty ? nil : id
    }

    static func isCustom(_ key: String) -> Bool {
        key.hasPrefix(customPrefix)
    }

    static func newCustomKey() -> String {
        "\(customPrefix)\(UUID().uuidString)"
    }

    /// 去掉冲突副本追加的后缀，得到原笔记键（单词 / 语法 / 真题 / 随记）。
    static func baseKey(_ key: String) -> String {
        guard let range = key.range(of: conflictMarker, options: .backwards) else { return key }
        return String(key[..<range.lowerBound])
    }

    static func conflictCopyKey(for key: String, hash: String) -> String {
        baseKey(key) + conflictMarker + hash
    }

    static func isConflictCopy(_ key: String) -> Bool {
        key.range(of: conflictMarker, options: .backwards) != nil
    }
}

/// 句子结构解析记录：每句保留最近一次解析原文、参考译文与结果，供「历史记录」回看。
struct SentenceAnalysisRecord: Codable, Hashable, Identifiable {
    /// 与解析键一致：去掉首尾空白的原句。
    var sentence: String
    var reference: String
    var result: String
    var createdAt: Date
    var updatedAt: Date

    var id: String { sentence }
}

/// 测试结果按「单词/语法 × 级别」累计的正确 / 总题数，用于强弱项分析。
struct QuizBucket: Codable, Hashable {
    var correct: Int = 0
    var total: Int = 0

    var accuracy: Double { total > 0 ? Double(correct) / Double(total) : 0 }
}

struct PersistedState: Codable, Equatable {
    var wordStates: [String: WordState] = [:]
    var plans: [String: PlanProgress] = [:]
    var lastLevelRaw: String?
    var studyLog: [String: StudyDayRecord] = [:]
    /// 各设备对学习统计的累计贡献，键为 `day\u{1F}deviceID`；用于同步合并，本地展示读取 `studyLog`。
    var studyLogContributions: [String: StudyDayRecord]? = nil
    /// 语法掌握 / 语法本状态，键为 grammar.json 或 grammar_ext.json 的条目 id。
    var grammarStates: [String: GrammarState]? = nil
    /// 语法学习计划库，键为 `N5…N1` 或 `collection:<合集ID>`；切换计划不会删除其他计划。
    var grammarPlans: [String: GrammarPlanProgress]? = nil
    /// 当前激活的语法计划键。
    var grammarLastKeyRaw: String? = nil
    /// AI 释义缓存，键为 `word:<id>` / `grammar:<id>` / `examQuestion:<examID>:<questionID>`。
    var aiExplanations: [String: AIExplanation]? = nil
    /// 错题本：真题错题、平时练习错题与手动添加的题目。
    var wrongBook: [WrongBookEntry]? = nil
    /// 考试记录：每次交卷或时间到的成绩与各板块统计。
    var examRecords: [ExamRecord]? = nil
    /// 学习会话时长记录（按天累计秒数）。
    var studySessions: [StudySession]? = nil
    /// 个人笔记，键为 `word:<id>` / `grammar:<id>` / `exam:<examID>:<questionID>`。
    var notes: [String: UserNote]? = nil
    /// 测试结果强弱项分析，键为 `word:<级别>` / `grammar:<级别>`。
    var quizBuckets: [String: QuizBucket]? = nil
    /// 各设备对测试强弱项统计的累计贡献，键为 `bucketKey\u{1F}deviceID`；用于同步合并。
    var quizBucketContributions: [String: QuizBucket]? = nil
    /// 句子结构解析历史记录，键为去掉首尾空白的原句。
    var sentenceAnalyses: [String: SentenceAnalysisRecord]? = nil
    /// 单词「当天完成、等待提前开始下一天」提示卡编码（planKey\ndayKey\nday），随状态同步，
    /// 让多台设备在完成当天都停在提示卡，任一台点「提前开始」后再一起进入下一天。
    var wordCompletionBannerRaw: String? = nil
    /// 语法计划对应的完成提示卡编码，随状态同步。
    var grammarCompletionBannerRaw: String? = nil
}

/// 手动导入备份的结果。
enum BackupImportResult: Equatable {
    case success
    case invalid
    case unsupportedVersion
}

/// 备份格式不兼容时用于向用户展示明确原因。
enum BackupArchiveError: LocalizedError, Equatable {
    case unsupportedVersion
    case invalidFormat

    var errorDescription: String? {
        switch self {
        case .unsupportedVersion:
            return "备份文件版本较新，请先更新 App。"
        case .invalidFormat:
            return "该文件不是有效的备份文件。"
        }
    }
}

/// 备份文件内容：主状态、独立保存在 SQLite `exam_answers` 表的真题练习作答，以及暂停中的考试会话。
struct BackupArchive: Codable {
    static let currentSchemaVersion = 1

    var state: PersistedState
    var examAnswers: [String: [String: Int]] = [:]
    var examSessions: [String: ExamSessionSnapshot]
    var settings: AppSettingsSnapshot
    /// 五十音练习错题计数（随备份导出/导入，旧备份缺失时为 nil）。
    var kanaMistakes: [String: Int]? = nil
    var schemaVersion: Int = BackupArchive.currentSchemaVersion

    init(
        state: PersistedState,
        examAnswers: [String: [String: Int]] = [:],
        examSessions: [String: ExamSessionSnapshot],
        settings: AppSettingsSnapshot,
        kanaMistakes: [String: Int]? = nil,
        schemaVersion: Int = BackupArchive.currentSchemaVersion
    ) {
        self.state = state
        self.examAnswers = examAnswers
        self.examSessions = examSessions
        self.settings = settings
        self.kanaMistakes = kanaMistakes
        self.schemaVersion = schemaVersion
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion, state, examAnswers, examSessions, settings, kanaMistakes
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let version = try c.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? 1
        guard version >= 1 else { throw BackupArchiveError.invalidFormat }
        if version > Self.currentSchemaVersion {
            // 先确认它确实是备份文件，避免损坏 JSON 恰好带高版本号时误导用户去升级 App。
            guard c.contains(.state), c.contains(.examSessions), c.contains(.settings) else {
                throw BackupArchiveError.invalidFormat
            }
            throw BackupArchiveError.unsupportedVersion
        }
        schemaVersion = version
        state = try c.decode(PersistedState.self, forKey: .state)
        examAnswers = try c.decodeIfPresent([String: [String: Int]].self, forKey: .examAnswers) ?? [:]
        examSessions = try c.decode([String: ExamSessionSnapshot].self, forKey: .examSessions)
        settings = try c.decode(AppSettingsSnapshot.self, forKey: .settings)
        kanaMistakes = try c.decodeIfPresent([String: Int].self, forKey: .kanaMistakes)
    }
}

// MARK: - Learning tasks

enum TaskKind: String, Codable {
    case learn
    case review

    var title: String { self == .learn ? "记忆" : "复习" }
}

struct StudyTask: Identifiable, Hashable {
    var id: String
    var kind: TaskKind
    var listIndex: Int
    var done: Bool

    var listNumber: Int { listIndex + 1 }

    var displayName: String { "词单\(listNumber)" }

    var actionTitle: String { "完成词单\(listNumber)的\(kind.title)打卡" }
}

/// 今日学习计划中的单个模块（单词或语法）：当天要新学与复习的任务及完成情况。
struct TodayPlanModule: Equatable {
    let totalTasks: Int
    let doneTasks: Int
    let newItems: Int
    let reviewItems: Int
    let unit: String

    var isDone: Bool { totalTasks > 0 && doneTasks >= totalTasks }
    var progress: Double { totalTasks > 0 ? Double(doneTasks) / Double(totalTasks) : 0 }

    /// 例：「新学 20 词 · 复习 40 词」；没有对应项时省略。
    var itemsText: String {
        var parts: [String] = []
        if newItems > 0 { parts.append("新学 \(newItems) \(unit)") }
        if reviewItems > 0 { parts.append("复习 \(reviewItems) \(unit)") }
        return parts.joined(separator: " · ")
    }
}

/// 今日学习计划汇总：当日需新学 / 复习的单词与语法任务。
struct TodayPlanSummary: Equatable {
    let word: TodayPlanModule?
    let grammar: TodayPlanModule?
    /// 今天是否已经完成过打卡（切换计划后会保留）。
    var todayCheckedIn: Bool = false
    /// 例如「单词新计划明天开始」；nil 表示没有延后计划。
    var deferredNotice: String? = nil
    /// 当前是否存在任意学习计划（当日任务为空时用于区分“没有计划”和“今天没任务”）。
    var hasPlan: Bool = true

    var hasTasks: Bool { word != nil || grammar != nil }

    var allDone: Bool {
        let modules = [word, grammar].compactMap { $0 }
        if modules.isEmpty { return todayCheckedIn }
        return modules.allSatisfy { $0.isDone }
    }

    var completedTasks: Int {
        [word, grammar].compactMap { $0 }.reduce(0) { $0 + $1.doneTasks }
    }

    var totalTasks: Int {
        [word, grammar].compactMap { $0 }.reduce(0) { $0 + $1.totalTasks }
    }

    /// 顶栏状态胶囊/窄屏条用的短文案。
    var shortText: String {
        guard hasTasks else { return "今日无学习任务" }
        if allDone { return "今日计划已完成" }
        return "今日计划 \(completedTasks) / \(totalTasks) 组"
    }
}

// MARK: - Deterministic RNG for stable shuffles

struct SeededRNG: RandomNumberGenerator {
    var state: UInt64

    init(state: UInt64) { self.state = state == 0 ? 0x9E3779B97F4A7C15 : state }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
