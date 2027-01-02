import SwiftUI

/// 当前打开的习题大类：先按「文字・語彙 / 文法 / 読解」进入，再选择题型。
struct ExerciseSubjectLaunch: Identifiable, Equatable {
    let id: UUID
    let subject: ExerciseSubject
    let level: String

    init(subject: ExerciseSubject, level: String) {
        self.id = UUID()
        self.subject = subject
        self.level = level
    }
}

/// 当前打开的习题：按 JLPT 科目与题型进入，级别在进入时固定。
struct ExerciseLaunch: Identifiable, Equatable {
    let id: UUID
    let subject: ExerciseSubject
    let type: ExerciseType
    let level: String
    /// 从搜索定位到具体题目时，新一组的第一题固定为该题。
    let startQuestionID: String?

    init(
        subject: ExerciseSubject = .grammar,
        type: ExerciseType,
        level: String,
        startQuestionID: String? = nil
    ) {
        self.id = UUID()
        self.subject = subject
        self.type = type
        self.level = level
        self.startQuestionID = startQuestionID
    }
}

/// 开始练习前的配置。
struct ExerciseQuizConfiguration: Equatable {
    /// nil 表示当前范围内的全部题目；固定题数会被可用题数收敛。
    var questionCount: Int?
    var scope: ExerciseQuestionScope
    /// 答题后自动展开普通解析；AI 解析仍需手动展开。
    var autoOpenAnalysis: Bool

    static let standard = ExerciseQuizConfiguration(
        questionCount: 10,
        scope: .all,
        autoOpenAnalysis: false
    )
}

/// 一次习题答题会话的快照：用于 iPad 窗口尺寸变化导致承载视图重建时恢复做题进度。
struct ExerciseQuizSession {
    var questions: [ClozeQuestion]
    var optionOrders: [[Int]]
    var index: Int
    var selected: Int?
    var correctCount: Int
    var wrongQuestions: [ClozeQuestion]
    var finished: Bool
    var analysisExpanded: Bool
    var aiExpanded: Bool
}

/// 习题答题页常驻容器：与试卷做题页一致，用全屏覆盖而非 sheet 打开。
final class ExercisePresenter: ObservableObject {
    /// 先选择题型分类（文字・語彙 / 文法 / 読解）时的启动信息。
    @Published var activeSubject: ExerciseSubjectLaunch?
    /// 已选择题型后的启动信息。
    @Published var active: ExerciseLaunch?
    /// false 时显示配置页，true 后进入答题页。
    @Published private(set) var isQuizStarted = false

    var isActive: Bool { activeSubject != nil || active != nil }
    /// 当前答题页的进度快照；不发布变更，避免每次作答额外触发外层视图刷新。
    var session: ExerciseQuizSession?
    /// 配置页草稿：iPad 窗口尺寸变化导致配置页重建时保留选择。
    var setupDraft: ExerciseQuizConfiguration?
    var configuration: ExerciseQuizConfiguration?

    /// 从习题分类列表进入该分类下的题型列表。
    func openSubject(_ subject: ExerciseSubject, level: String) {
        guard subject.isAvailable else { return }
        session = nil
        setupDraft = nil
        configuration = nil
        isQuizStarted = false
        active = nil
        activeSubject = ExerciseSubjectLaunch(subject: subject, level: level)
    }

    /// 从题型列表进入配置页；从搜索定位到具体题目时保留直接开始的行为。
    func open(type: ExerciseType, level: String, startQuestionID: String? = nil) {
        guard type.isAvailable else { return }
        session = nil
        setupDraft = nil
        if startQuestionID != nil {
            configuration = .standard
            isQuizStarted = true
        } else {
            configuration = nil
            isQuizStarted = false
        }
        activeSubject = nil
        active = ExerciseLaunch(subject: type.subject, type: type, level: level, startQuestionID: startQuestionID)
    }

    func start(configuration: ExerciseQuizConfiguration) {
        self.configuration = configuration
        setupDraft = configuration
        session = nil
        isQuizStarted = true
    }

    func close() {
        active = nil
        activeSubject = nil
        session = nil
        configuration = nil
        setupDraft = nil
        isQuizStarted = false
        ExerciseBank.shared.clearCache()
    }
}
