import SwiftUI

/// 习题答题页：按配置抽取当前题型的题目，作答后即时反馈并展示解析，结束后可回顾错题。
struct ClozeQuizView: View {
    let subject: ExerciseSubject
    let type: ExerciseType
    let level: String
    let startQuestionID: String?
    let configuration: ExerciseQuizConfiguration
    let onClose: () -> Void

    init(
        subject: ExerciseSubject,
        type: ExerciseType,
        level: String,
        startQuestionID: String? = nil,
        configuration: ExerciseQuizConfiguration = .standard,
        onClose: @escaping () -> Void
    ) {
        self.subject = subject
        self.type = type
        self.level = level
        self.startQuestionID = startQuestionID
        self.configuration = configuration
        self.onClose = onClose
    }

    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var presenter: ExercisePresenter
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var questions: [ClozeQuestion] = []
    @State private var allQuestions: [ClozeQuestion] = []
    @State private var isLoadingQuestions = true
    @State private var loadTask: Task<Void, Never>?
    @State private var index = 0
    @State private var optionOrders: [[Int]] = []
    @State private var selected: Int?
    @State private var correctCount = 0
    @State private var wrongQuestions: [ClozeQuestion] = []
    @State private var wrongReviewExpanded = false
    @State private var finished = false
    @State private var didStart = false
    @State private var showNote = false
    @State private var analysisExpanded = false
    @State private var consumedStartQuestion = false
    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var aiExpanded = false
    @State private var showAISettings = false
    @State private var aiTask: Task<Void, Never>?

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    var body: some View {
        Group {
            if isLoadingQuestions {
                loadingView
            } else if questions.isEmpty {
                emptyView
            } else if finished {
                resultView
            } else {
                questionView
            }
        }
        .frame(maxWidth: PadContentWidth.regular)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .task {
            guard !didStart else { return }
            didStart = true
            if let saved = presenter.session {
                restoreSession(saved)
                isLoadingQuestions = false
                return
            }
            let loaded = await ExerciseBank.shared.questionsAsync(
                subject: subject,
                type: type,
                level: level
            )
            guard !Task.isCancelled else {
                isLoadingQuestions = false
                didStart = false
                return
            }
            allQuestions = loaded
            startSession(allQuestions: loaded)
            isLoadingQuestions = false
        }
        .onDisappear {
            loadTask?.cancel()
            cancelAIExplanationTask()
        }
        .fullScreenCover(isPresented: $showNote) {
            noteEditor
        }
        .sheet(isPresented: $showAISettings) {
            NavigationStack {
                AISettingsView()
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("完成") { showAISettings = false }
                        }
                    }
            }
            .presentationDragIndicator(.visible)
        }
    }

    @ViewBuilder
    private var noteEditor: some View {
        if questions.indices.contains(index) {
            let question = questions[index]
            let entryID = "exercise:\(question.id)"
            let savedNote = store.state.notes?[entryID]
            NoteEditorView(
                noteKey: entryID,
                title: "\(question.level) · \(question.exerciseType.title)",
                subtitle: question.displayPrompt,
                initialText: store.note(for: entryID),
                initialInkData: store.noteInk(for: entryID),
                initialPaperStyle: savedNote?.paperStyle ?? .blank,
                initialPaperDensity: savedNote?.paperDensity ?? .standard,
                initialHandwritingPageCount: savedNote?.handwritingPageCount ?? 1,
                initialHandwritingPageHeight: savedNote?.handwritingPageHeight,
                selectedOverride: selected
            )
        }
    }

    // MARK: - Loading / Empty

    private var loadingView: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text("正在加载题目…")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .padding(24)
    }

    private var emptyView: some View {
        VStack(spacing: 12) {
            Image(systemName: "tray")
                .font(.system(size: 30))
                .foregroundColor(.secondary)
            Text(configuration.scope == .all ? "该级别暂无题目" : "当前范围暂无可用题目")
                .font(.system(size: 16, weight: .medium))
            Button("关闭") { onClose() }
                .font(.system(size: 16))
                .padding(.top, 4)
        }
        .padding(24)
    }

    // MARK: - Question

    private var questionView: some View {
        let question = questions[index]
        return VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    progressHeader
                    promptCard(question)
                    optionsView(question)
                    if selected != nil {
                        questionActions(question)
                        feedbackRow(question)
                        analysisDisclosure(question)
                        aiSection(question)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }

            if selected != nil {
                nextBar
            }
        }
        .animation(motionAllowed ? MotionSpec.quick : nil, value: selected)
    }

    private var progressHeader: some View {
        VStack(spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("第 \(index + 1) / \(questions.count) 题")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Spacer()
                Text("答对 \(correctCount)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(correctCount > 0 ? .doneGreen : .secondary)
                    .monospacedDigit()
            }
            ProgressView(value: Double(index + 1), total: Double(questions.count))
                .tint(.brandAccent)
                .animation(motionAllowed ? MotionSpec.quick : nil, value: index)
        }
    }

    private func promptCard(_ question: ClozeQuestion) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text(question.level)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(.brandAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
                Text(question.exerciseType.title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.secondary)
            }

            promptText(question.prompt)
                .font(.system(
                    size: question.exerciseType.subject == .reading ? 17 : 21,
                    weight: question.exerciseType.subject == .reading ? .regular : .semibold
                ))
                .foregroundColor(.primary)
                .lineSpacing(7)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
    }

    private func optionsView(_ question: ClozeQuestion) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(optionOrders[index].enumerated()), id: \.offset) { position, offset in
                optionButton(position: position, offset: offset, text: question.options[offset], question: question)
            }
        }
    }

    private func optionButton(position: Int, offset: Int, text: String, question: ClozeQuestion) -> some View {
        let answered = selected != nil
        let isCorrect = offset == question.answerIndex
        let isPicked = selected == offset

        var fillColor: Color = Color.card
        var borderColor: Color = .clear
        var textColor: Color = .primary
        var badgeFill: Color = Color.brandAccent.opacity(0.10)
        var badgeText: Color = .brandAccent
        var symbol: String?

        if answered {
            if isCorrect {
                fillColor = Color.doneGreen.opacity(0.10)
                borderColor = .doneGreen
                badgeFill = .doneGreen
                badgeText = .white
                symbol = "checkmark.circle.fill"
            } else if isPicked {
                fillColor = Color.red.opacity(0.10)
                borderColor = .red
                badgeFill = .red
                badgeText = .white
                symbol = "xmark.circle.fill"
            } else {
                textColor = .secondary
                badgeFill = Color.softFill
                badgeText = .secondary
            }
        }

        let numbers = ["1", "2", "3", "4", "5", "6"]
        let number = position < numbers.count ? numbers[position] : "?"

        return Button {
            choose(offset, question: question)
        } label: {
            HStack(spacing: 12) {
                Text(number)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(badgeText)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(badgeFill))

                Text(text)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(textColor)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)

                Spacer(minLength: 0)

                if let symbol {
                    optionSymbol(symbol, isCorrect: isCorrect)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(fillColor))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(borderColor, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(answered)
        .accessibilityLabel("选项 \(number)，\(text)")
    }

    @ViewBuilder
    private func optionSymbol(_ name: String, isCorrect: Bool) -> some View {
        let symbol = FeedbackSymbol(
            name: name,
            color: isCorrect ? .doneGreen : .red
        )
        if motionAllowed {
            symbol
                .transition(.scale(scale: 0.7).combined(with: .opacity))
        } else {
            symbol
        }
    }

    private func questionActions(_ question: ClozeQuestion) -> some View {
        let entry = WrongBookEntry.exercise(question: question, selected: selected)
        let favorite = store.isFavorite(entry.id)
        let inWrongBook = store.isInWrongBook(entry.id)
        let hasNote = store.hasNote(for: entry.id)
        return HStack(spacing: 14) {
            Spacer(minLength: 0)
            Button {
                showNote = true
            } label: {
                Label(hasNote ? "已写笔记" : "笔记", systemImage: hasNote ? "note.text.badge.plus" : "note.text")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(hasNote ? Color.brandAccent : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(hasNote ? "已写笔记，打开笔记" : "写笔记")

            Button {
                store.toggleFavorite(entry)
                ToolHaptic.tap()
            } label: {
                Label(favorite ? "已收藏" : "收藏题目", systemImage: favorite ? "star.fill" : "star")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(favorite ? Color.brandAccent : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(favorite ? "取消收藏" : "收藏题目")

            Button {
                store.toggleWrongBook(entry)
                ToolHaptic.tap()
            } label: {
                Label(inWrongBook ? "已收录" : "加入错题本", systemImage: inWrongBook ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(inWrongBook ? Color.brandAccent : .secondary)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(inWrongBook ? "移出错题本" : "加入错题本")
        }
        .padding(.horizontal, 2)
    }

    private func feedbackRow(_ question: ClozeQuestion) -> some View {
        let correct = selected == question.answerIndex
        return HStack(spacing: 6) {
            Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(correct ? .doneGreen : .red)
            Text(correct ? "回答正确" : "回答错误 · 正确答案：\(question.answer)")
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.primary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func analysisDisclosure(_ question: ClozeQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                    analysisExpanded.toggle()
                }
                saveSession()
            } label: {
                HStack(spacing: 4) {
                    Text("解析")
                        .font(.system(size: 15, weight: .semibold))
                    Image(systemName: analysisExpanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .semibold))
                }
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)

            if analysisExpanded {
                explanationContent(question)
                    .transition(appAnimationsEnabled ? .opacity : .identity)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func explanationContent(_ question: ClozeQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !question.translationZh.isEmpty {
                Text(question.translationZh)
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !question.explanation.isEmpty {
                Text(question.explanation)
                    .font(.system(size: 15))
                    .foregroundColor(.primary)
                    .lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !question.grammarPattern.isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(question.grammarPattern)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(.brandAccent)
                    if !question.grammarMeaning.isEmpty {
                        Text(question.grammarMeaning)
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// AI 解析默认收起，展开后读取缓存或生成；与错题本详情共用习题缓存键。
    private func aiSection(_ question: ClozeQuestion) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if !AIService.isConfigured(store.settings) {
                Button {
                    showAISettings = true
                } label: {
                    Label("配置 AI 解析", systemImage: "key")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(.secondary)
                        .frame(minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                        aiExpanded.toggle()
                    }
                    saveSession()
                } label: {
                    HStack(spacing: 4) {
                        Text("AI 解析")
                            .font(.system(size: 15, weight: .semibold))
                        Image(systemName: aiExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)

                if aiExpanded {
                    if let aiText {
                        VStack(alignment: .leading, spacing: 4) {
                            MarkdownContentView(source: aiText)
                                .textSelection(.enabled)
                            Text("AI 生成，仅供参考")
                                .font(.system(size: 13))
                                .foregroundColor(.secondary)
                        }
                        .transition(appAnimationsEnabled ? .opacity : .identity)
                    }
                    if let aiError {
                        Text(aiError)
                            .font(.system(size: 14))
                            .foregroundColor(.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        generateAIExplanation(for: question)
                    } label: {
                        HStack(spacing: 8) {
                            Text(aiText == nil ? "生成 AI 解析" : "重新生成")
                                .font(.system(size: 14, weight: .medium))
                            Spacer(minLength: 8)
                            ZStack { if aiLoading { ProgressView().controlSize(.small) } }
                                .frame(width: 18, height: 18)
                        }
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .disabled(aiLoading)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
    }

    private func aiCacheID(for question: ClozeQuestion) -> String {
        "exercise:\(question.level):\(question.id)"
    }

    private func cancelAIExplanationTask() {
        aiTask?.cancel()
        aiTask = nil
        aiLoading = false
    }

    private func isCurrentQuestion(index expectedIndex: Int, id expectedID: String) -> Bool {
        questions.indices.contains(expectedIndex) && questions[expectedIndex].id == expectedID
    }

    private func loadAIExplanation(for question: ClozeQuestion) {
        cancelAIExplanationTask()
        aiText = store.cachedAIExplanation(kind: .examQuestion, id: aiCacheID(for: question))
        aiError = nil
    }

    private func generateAIExplanation(for question: ClozeQuestion) {
        cancelAIExplanationTask()
        let questionID = question.id
        let requestIndex = index
        aiLoading = true
        aiError = nil
        let entry = WrongBookEntry.exercise(question: question, selected: selected)
        let settings = store.settings
        let cacheID = aiCacheID(for: question)
        aiTask = Task { @MainActor in
            do {
                let result = try await AIService.explain(entry: entry, settings: settings)
                store.saveAIExplanation(kind: .examQuestion, id: cacheID, content: result)
                guard !Task.isCancelled,
                      isCurrentQuestion(index: requestIndex, id: questionID) else { return }
                aiTask = nil
                withAnimation(motionAllowed ? MotionSpec.state : nil) {
                    aiText = result
                    aiLoading = false
                }
            } catch {
                guard !Task.isCancelled,
                      isCurrentQuestion(index: requestIndex, id: questionID) else { return }
                aiTask = nil
                aiError = error.localizedDescription
                aiLoading = false
            }
        }
    }

    private var nextBar: some View {
        GlassProminentActionButton(title: index + 1 == questions.count ? "查看结果" : "下一题") {
            advance()
        }
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 8)
    }

    // MARK: - Result

    private var resultView: some View {
        let accuracy = Int((Double(correctCount) / Double(max(questions.count, 1)) * 100).rounded())
        let levelLabel = level == ExerciseBank.allLevel ? "全部级别" : level
        return ScrollView {
            VStack(spacing: 18) {
                VStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(Color.brandAccent.opacity(0.10))
                            .frame(width: 124, height: 124)
                        VStack(spacing: 0) {
                            Text("\(correctCount)")
                                .font(.system(size: 44, weight: .bold))
                                .foregroundColor(.brandAccent)
                                .monospacedDigit()
                            Text("/ \(questions.count)")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                        }
                    }

                    Text(resultHeadline(accuracy: accuracy))
                        .font(.system(size: 20, weight: .semibold))
                    Text("\(levelLabel) · 正确率 \(accuracy)%")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                .padding(.top, 8)

                if !wrongQuestions.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Button {
                            withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                                wrongReviewExpanded.toggle()
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text("错题回顾")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.primary)
                                Image(systemName: wrongReviewExpanded ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(.secondary)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("错题回顾")
                        .accessibilityHint(wrongReviewExpanded ? "收起错题" : "展开错题")

                        if wrongReviewExpanded {
                            VStack(alignment: .leading, spacing: 12) {
                                ForEach(Array(wrongQuestions.enumerated()), id: \.element.id) { offset, question in
                                    VStack(alignment: .leading, spacing: 6) {
                                        promptText(question.prompt)
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundColor(.primary)
                                            .lineLimit(2)
                                            .multilineTextAlignment(.leading)
                                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                                            Text("正确答案")
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                            Text(question.answer)
                                                .font(.system(size: 14, weight: .semibold))
                                                .foregroundColor(.brandAccent)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    if offset < wrongQuestions.count - 1 {
                                        Divider()
                                    }
                                }
                            }
                            .transition(appAnimationsEnabled ? .opacity : .identity)
                        }
                    }
                    .padding(16)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.card))
                }

                GlassProminentActionButton(title: "再来一组") {
                    restartSession()
                }

                Button("完成") { onClose() }
                    .font(.system(size: 16, weight: .medium))
                    .padding(.vertical, 6)
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
    }

    private func resultHeadline(accuracy: Int) -> String {
        if correctCount == questions.count { return "全部答对" }
        if accuracy >= 80 { return "掌握得不错" }
        if accuracy >= 60 { return "再巩固一下" }
        return "重点复习错题"
    }

    // MARK: - Logic

    private func restartSession() {
        if !allQuestions.isEmpty {
            startSession(allQuestions: allQuestions)
            return
        }
        loadTask?.cancel()
        isLoadingQuestions = true
        loadTask = Task { @MainActor in
            let loaded = await ExerciseBank.shared.questionsAsync(
                subject: subject,
                type: type,
                level: level
            )
            guard !Task.isCancelled else {
                isLoadingQuestions = false
                return
            }
            allQuestions = loaded
            startSession(allQuestions: loaded)
            isLoadingQuestions = false
        }
    }

    private func startSession(allQuestions: [ClozeQuestion]) {
        cancelAIExplanationTask()
        let answers = ExamProgressStore.shared.answers[ExerciseProgressStore.storageExamID] ?? [:]
        let candidates = configuration.scope.filter(allQuestions, answers: answers)
        let requested = configuration.questionCount ?? candidates.count
        let limit = min(max(requested, 1), max(candidates.count, 0))
        if !consumedStartQuestion,
           let startQuestionID,
           let first = allQuestions.first(where: { $0.id == startQuestionID }) {
            let rest = candidates.filter { $0.id != first.id }.shuffled()
            questions = [first] + Array(rest.prefix(max(limit - 1, 0)))
        } else {
            questions = Array(candidates.shuffled().prefix(limit))
        }
        consumedStartQuestion = true
        optionOrders = questions.map { $0.options.indices.shuffled() }
        index = 0
        selected = nil
        correctCount = 0
        wrongQuestions = []
        wrongReviewExpanded = false
        finished = false
        analysisExpanded = false
        aiExpanded = false
        aiText = nil
        aiError = nil
        saveSession()
    }

    private func saveSession() {
        presenter.session = ExerciseQuizSession(
            questions: questions,
            optionOrders: optionOrders,
            index: index,
            selected: selected,
            correctCount: correctCount,
            wrongQuestions: wrongQuestions,
            finished: finished,
            analysisExpanded: analysisExpanded,
            aiExpanded: aiExpanded
        )
    }

    /// 承载视图因 iPad 窗口尺寸 / 布局切换被重建时，恢复当前题目、选项与答题进度。
    private func restoreSession(_ session: ExerciseQuizSession) {
        cancelAIExplanationTask()
        questions = session.questions
        optionOrders = session.optionOrders
        index = session.index
        selected = session.selected
        correctCount = session.correctCount
        wrongQuestions = session.wrongQuestions
        finished = session.finished
        analysisExpanded = session.analysisExpanded
        aiExpanded = session.aiExpanded
        consumedStartQuestion = true
        aiError = nil
        if !finished, questions.indices.contains(index) {
            loadAIExplanation(for: questions[index])
        } else {
            aiText = nil
        }
    }

    private func choose(_ offset: Int, question: ClozeQuestion) {
        guard selected == nil else { return }
        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
            selected = offset
            analysisExpanded = configuration.autoOpenAnalysis
            aiExpanded = false
        }
        ExerciseProgressStore.shared.record(questionID: question.id, selected: offset)
        store.recordExerciseAnswer(correct: offset == question.answerIndex)
        loadAIExplanation(for: question)
        if offset == question.answerIndex {
            correctCount += 1
            ToolHaptic.success()
        } else {
            wrongQuestions.append(question)
            ToolHaptic.tap()
        }
        saveSession()
    }

    private func advance() {
        cancelAIExplanationTask()
        if index + 1 < questions.count {
            withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                index += 1
                selected = nil
                analysisExpanded = false
                aiExpanded = false
                aiText = nil
                aiError = nil
            }
        } else {
            wrongReviewExpanded = false
            withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                finished = true
            }
        }
        saveSession()
    }

    /// 将题干中的 `____` 换成全角下划线，并将 `【...】` 中的目标词渲染为朱色下划线。
    private func promptText(_ raw: String) -> Text {
        guard raw.contains("____") || raw.contains("【") else { return Text(raw) }
        var output = Text("")
        var index = raw.startIndex
        while index < raw.endIndex {
            if raw[index...].hasPrefix("____") {
                output = output + Text("＿＿").foregroundColor(.brandAccent).fontWeight(.semibold)
                index = raw.index(index, offsetBy: 4)
                continue
            }
            if raw[index] == "【", let close = raw[index...].firstIndex(of: "】") {
                let contentStart = raw.index(after: index)
                let segment = String(raw[contentStart..<close])
                output = output + Text(segment)
                    .foregroundColor(.brandAccent)
                    .fontWeight(.semibold)
                    .underline(true, color: .brandAccent)
                index = raw.index(after: close)
                continue
            }
            let next = raw.index(after: index)
            output = output + Text(String(raw[index]))
            index = next
        }
        return output
    }
}
