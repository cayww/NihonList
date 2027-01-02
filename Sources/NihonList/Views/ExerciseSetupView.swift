import SwiftUI

/// 习题配置页：选题型后先配置题数、题目范围与解析展开方式，再开始答题。
struct ExerciseSetupView: View {
    let launch: ExerciseLaunch

    @EnvironmentObject private var presenter: ExercisePresenter
    @ObservedObject private var progress = ExamProgressStore.shared

    @State private var selectedScope: ExerciseQuestionScope = .all
    /// -1 表示当前范围内的全部题目。
    @State private var selectedCount: Int = -1
    @State private var autoOpenAnalysis = false
    @State private var didLoad = false
    @State private var showAnsweredHistory = false
    @State private var baseQuestions: [ClozeQuestion] = []
    @State private var isLoadingQuestions = true

    private struct CountOption: Identifiable {
        let count: Int?
        var id: Int { count ?? -1 }
        var title: String { count.map(String.init) ?? "全部" }
        var menuTitle: String { count.map { "\($0) 题" } ?? "全部" }
    }

    private var answers: [String: Int] {
        progress.answers[ExerciseProgressStore.storageExamID] ?? [:]
    }

    private var levelLabel: String {
        launch.level == ExerciseBank.allLevel ? "全部级别" : launch.level
    }

    private func count(for scope: ExerciseQuestionScope) -> Int {
        scope.filter(baseQuestions, answers: answers).count
    }

    private var currentCount: Int { count(for: selectedScope) }

    private var effectiveCount: Int {
        guard currentCount > 0 else { return 0 }
        if selectedCount < 0 { return currentCount }
        return min(selectedCount, currentCount)
    }

    private var countOptionsForCurrent: [CountOption] {
        let total = currentCount
        guard total > 0 else { return [] }
        var options = [5, 10, 15, 20]
            .filter { $0 < total }
            .map { CountOption(count: $0) }
        options.append(CountOption(count: nil))
        return options
    }

    private var currentConfiguration: ExerciseQuizConfiguration {
        ExerciseQuizConfiguration(
            questionCount: selectedCount < 0 ? nil : selectedCount,
            scope: selectedScope,
            autoOpenAnalysis: autoOpenAnalysis
        )
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: launch.type.symbol)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.brandAccent)
                        .frame(width: 44, height: 44)
                        .background(
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Color.brandAccent.opacity(0.12))
                        )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(levelLabel) · \(launch.subject.title) · \(launch.type.title)")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.primary)
                        Text("题库共 \(baseQuestions.count) 题")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 4)
            }

            Section {
                ForEach(ExerciseQuestionScope.allCases) { option in
                    let optionCount = count(for: option)
                    Button {
                        selectScope(option)
                    } label: {
                        HStack(spacing: 12) {
                            Text(option.title)
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(optionCount == 0 ? .secondary : .primary)
                            Spacer(minLength: 8)
                            Text("\(optionCount) 题")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.brandAccent)
                                .opacity(selectedScope == option ? 1 : 0)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(optionCount == 0)
                    .accessibilityLabel("\(option.title)，\(optionCount) 题")
                    .accessibilityAddTraits(selectedScope == option ? .isSelected : [])
                }
            } header: {
                Text("题目范围")
            }

            Section {
                if countOptionsForCurrent.count > 1 {
                    Menu {
                        ForEach(countOptionsForCurrent) { option in
                            Button {
                                selectCount(option.id)
                            } label: {
                                if selectedCount == option.id {
                                    Label(option.menuTitle, systemImage: "checkmark")
                                } else {
                                    Text(option.menuTitle)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(selectedCountLabel)
                                .font(.system(size: 16))
                                .foregroundColor(.primary)
                                .monospacedDigit()
                            Spacer(minLength: 8)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(.secondary)
                        }
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("题目数量，\(selectedCountLabel)")
                } else {
                    HStack {
                        Text("题目数量")
                            .font(.system(size: 16))
                        Spacer(minLength: 8)
                        Text(currentCount > 0 ? "全部 \(currentCount) 题" : "暂无题目")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                            .monospacedDigit()
                    }
                }
            } header: {
                Text("题目数量")
            }

            Section {
                Toggle("答题后自动展开解析", isOn: Binding(
                    get: { autoOpenAnalysis },
                    set: { newValue in
                        autoOpenAnalysis = newValue
                        saveDraft()
                    }
                ))
            } header: {
                Text("答题后")
            }

            Section {
                GlassProminentActionButton(title: "开始练习") {
                    start()
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                .disabled(effectiveCount == 0)
                .accessibilityHint("使用当前配置开始一组习题")
            }
        }
        .readableFormWidth()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAnsweredHistory = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .accessibilityLabel("已答题目历史")
            }
        }
        .sheet(isPresented: $showAnsweredHistory) {
            ExerciseAnsweredHistoryView()
        }
        .task {
            baseQuestions = await ExerciseBank.shared.questionsAsync(
                subject: launch.subject,
                type: launch.type,
                level: launch.level
            )
            guard !Task.isCancelled else { return }
            isLoadingQuestions = false
            loadDraftIfNeeded()
        }
        .overlay {
            if isLoadingQuestions {
                ZStack {
                    Color(.systemBackground).opacity(0.88)
                        .ignoresSafeArea()
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("正在加载题目…")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
        .onChange(of: progress.answers) { _, _ in
            normalizeSelection()
        }
    }

    private func loadDraftIfNeeded() {
        guard !isLoadingQuestions, !didLoad else { return }
        didLoad = true
        if let draft = presenter.setupDraft {
            selectedScope = count(for: draft.scope) > 0 ? draft.scope : .all
            autoOpenAnalysis = draft.autoOpenAnalysis
            let requested = draft.questionCount ?? -1
            let options = countOptionsForCurrent
            selectedCount = options.contains(where: { $0.id == requested }) ? requested : -1
        } else {
            selectedScope = .all
            autoOpenAnalysis = false
            selectedCount = count(for: .all) > 10 ? 10 : -1
            saveDraft()
        }
    }

    private var selectedCountLabel: String {
        if selectedCount < 0 {
            return currentCount > 0 ? "全部（\(currentCount) 题）" : "全部"
        }
        return "\(selectedCount) 题"
    }

    private func selectCount(_ newValue: Int) {
        guard selectedCount != newValue else { return }
        selectedCount = newValue
        saveDraft()
        ToolHaptic.tap()
    }

    private func saveDraft() {
        presenter.setupDraft = currentConfiguration
    }

    private func selectScope(_ scope: ExerciseQuestionScope) {
        selectedScope = scope
        normalizeCountForCurrentScope()
        saveDraft()
        ToolHaptic.tap()
    }

    private func normalizeCountForCurrentScope() {
        let options = countOptionsForCurrent
        if !options.contains(where: { $0.id == selectedCount }) {
            selectedCount = -1
        }
    }

    private func normalizeSelection() {
        guard !isLoadingQuestions else { return }
        if count(for: selectedScope) == 0 {
            selectedScope = .all
        }
        normalizeCountForCurrentScope()
        saveDraft()
    }

    private func start() {
        guard effectiveCount > 0 else { return }
        ToolHaptic.tap()
        presenter.start(configuration: currentConfiguration)
    }
}





