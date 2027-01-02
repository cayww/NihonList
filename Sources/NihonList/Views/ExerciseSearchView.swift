import SwiftUI

/// 习题搜索：在全部习题题库中按级别、题干、译文或语法检索，点结果直接打开对应题目。
/// 没输入关键词时不列出全部题目；输入带防抖，匹配很多时只渲染前若干道。
struct ExerciseSearchView: View {
    @EnvironmentObject private var presenter: ExercisePresenter
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    @State private var query = ""
    @State private var settledQuery = ""
    @State private var showSearch = true
    @State private var levelFilter = "全部"
    @State private var snapshot = ExerciseSearchView.emptySnapshot
    @State private var searchTask: Task<Void, Never>?

    private var levels: [String] { ["全部"] + ExerciseBank.shared.levels }

    private static let maxVisible = 60

    private struct Snapshot {
        let countText: String
        let groups: [(level: String, items: [ClozeQuestion])]
        let isTruncated: Bool
        let isEmptyQuery: Bool
    }

    private static let emptySnapshot = Snapshot(
        countText: "输入关键词搜索",
        groups: [],
        isTruncated: false,
        isEmptyQuery: true
    )

    private func makeSnapshot(result: ExerciseSearchResult) -> Snapshot {
        let shown = result.questions
        var buckets: [String: [ClozeQuestion]] = [:]
        for question in shown {
            buckets[question.level, default: []].append(question)
        }
        let groups: [(level: String, items: [ClozeQuestion])] = ExerciseBank.shared.levels.compactMap { level in
            guard let items = buckets[level], !items.isEmpty else { return nil }
            return (level, items)
        }
        let countText = result.total > shown.count
            ? "找到 \(result.total) 道习题 · 显示前 \(Self.maxVisible) 道"
            : "找到 \(result.total) 道习题"
        return Snapshot(
            countText: countText,
            groups: groups,
            isTruncated: result.total > shown.count,
            isEmptyQuery: false
        )
    }

    /// 搜索在后台按题库逐个扫描，避免把全部题库与检索串常驻内存；过期结果直接丢弃。
    private func runSearch(for query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            snapshot = Self.emptySnapshot
            return
        }
        let level = levelFilter
        searchTask = Task { @MainActor in
            let result = await ExerciseBank.shared.search(
                query: trimmed,
                level: level,
                limit: Self.maxVisible
            )
            guard !Task.isCancelled else { return }
            guard settledQuery == query, levelFilter == level else { return }
            snapshot = makeSnapshot(result: result)
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header(snapshot)
                List {
                    if snapshot.groups.isEmpty {
                        Section {
                            VStack(spacing: 10) {
                                Image(systemName: "text.magnifyingglass")
                                    .font(.system(size: 32))
                                    .foregroundColor(.secondary)
                                Text(emptyMessage)
                                    .font(.system(size: 15))
                                    .foregroundColor(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 28)
                            .listRowSeparator(.hidden)
                        }
                    } else {
                        ForEach(snapshot.groups, id: \.level) { group in
                            Section("\(group.level) · \(group.items.count) 题") {
                                ForEach(group.items) { question in
                                    Button {
                                        open(question)
                                    } label: {
                                        row(question)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        if snapshot.isTruncated {
                            Section {
                                Text("匹配结果较多，仅显示前 \(Self.maxVisible) 道，输入更具体的关键词可缩小范围。")
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .listRowSeparator(.hidden)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollDismissesKeyboard(.interactively)
            }
            .frame(maxWidth: PadContentWidth.regular)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("搜索习题")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onDebouncedSearch(query) { value in
                settledQuery = value
                runSearch(for: value)
            }
            .task(id: levelFilter) {
                runSearch(for: settledQuery)
            }
            .onDisappear {
                searchTask?.cancel()
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private func header(_ snapshot: Snapshot) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                levelMenu
                Text(snapshot.countText)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Button {
                    withAnimation(motionAllowed ? MotionSpec.quick : nil) {
                        showSearch.toggle()
                        if !showSearch { query = "" }
                    }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(width: 36, height: 38)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(showSearch ? "关闭搜索" : "搜索习题")
            }
            if showSearch {
                searchField
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    private var levelMenu: some View {
        Menu {
            ForEach(levels, id: \.self) { lv in
                Button {
                    levelFilter = lv
                } label: {
                    HStack {
                        Text(lv)
                        if levelFilter == lv { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            HStack(spacing: 4) {
                Text(levelFilter)
                    .font(.system(size: 16, weight: .semibold))
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(.secondary)
            }
            .foregroundColor(.primary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule(style: .continuous).fill(Color.card))
        }
        .accessibilityLabel("按级别筛选：\(levelFilter)")
    }

    private var searchField: some View {
        SearchField(placeholder: "搜索习题：题干、译文、词语或语法", text: $query)
    }

    private var emptyMessage: String {
        if !showSearch { return "点击右上角放大镜搜索习题" }
        if snapshot.isEmptyQuery { return "输入关键词搜索习题" }
        return "没有匹配的习题"
    }

    private func row(_ question: ClozeQuestion) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("\(question.level) · \(question.exerciseType.title)")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.brandAccent)
                Text(question.displayPrompt)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.primary)
                    .lineLimit(2)
                if !question.translationZh.isEmpty {
                    Text(question.translationZh)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(Color.secondary.opacity(0.5))
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    private func open(_ question: ClozeQuestion) {
        dismiss()
        presenter.open(type: question.exerciseType, level: question.level, startQuestionID: question.id)
    }
}


/// 已答题目历史：按最近一次作答记录列出已做过的习题，支持搜索查看答案与解析。
struct ExerciseAnsweredHistoryView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var progress = ExamProgressStore.shared
    @State private var query = ""
    @State private var expandedID: String?
    @State private var allItems: [AnsweredItem] = []
    @State private var isLoadingItems = true

    private struct AnsweredItem: Identifiable {
        let question: ClozeQuestion
        let selected: Int
        var id: String { question.id }
    }

    private var answers: [String: Int] {
        progress.answers[ExerciseProgressStore.storageExamID] ?? [:]
    }

    private var filteredItems: [AnsweredItem] {
        let items = allItems
        let tokens = SearchIndex.tokens(from: query)
        guard !tokens.isEmpty else { return items }
        return items.filter { item in
            let question = item.question
            let selectedText = question.options.indices.contains(item.selected)
                ? question.options[item.selected]
                : ""
            let haystack = [
                question.level,
                question.displayPrompt,
                question.translationZh,
                question.grammarPattern,
                question.grammarMeaning,
                question.answer,
                selectedText,
                question.options.joined(separator: " ")
            ].joined(separator: " ")
            let normalized = SearchTextNormalizer.normalize(haystack)
            return tokens.allSatisfy { normalized.contains($0) }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SearchField(placeholder: "搜索已答题目", text: $query)
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 8)

                if isLoadingItems {
                    ProgressView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if allItems.isEmpty {
                    emptyState(
                        icon: "clock.arrow.circlepath",
                        title: "还没有已答题目"
                    )
                } else if filteredItems.isEmpty {
                    emptyState(
                        icon: "text.magnifyingglass",
                        title: "没有匹配的已答题目"
                    )
                } else {
                    List {
                        ForEach(filteredItems) { item in
                            historyRow(item)
                        }
                    }
                    .listStyle(.insetGrouped)
                    .scrollDismissesKeyboard(.interactively)
                }
            }
            .frame(maxWidth: PadContentWidth.regular)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("已答题目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
        }
        .task {
            let answers = self.answers
            let loaded = await ExerciseBank.shared.questions(forIDs: Set(answers.keys))
            guard !Task.isCancelled else { return }
            allItems = loaded.compactMap { question in
                guard let selected = answers[question.id] else { return nil }
                return AnsweredItem(question: question, selected: selected)
            }
            isLoadingItems = false
        }
        .presentationDragIndicator(.visible)
    }

    private func emptyState(icon: String, title: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 32))
                .foregroundColor(.secondary)
            Text(title)
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(.primary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }

    private func historyRow(_ item: AnsweredItem) -> some View {
        let question = item.question
        let selectedText = question.options.indices.contains(item.selected)
            ? question.options[item.selected]
            : "—"
        let correct = item.selected == question.answerIndex
        let expanded = expandedID == question.id
        return Button {
            withAnimation(.easeOut(duration: 0.18)) {
                expandedID = expanded ? nil : question.id
            }
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("\(question.level) · \(question.exerciseType.title)")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.brandAccent)
                    Spacer(minLength: 8)
                    Image(systemName: correct ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(correct ? .doneGreen : .red)
                    Text(correct ? "答对" : "答错")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(correct ? .doneGreen : .red)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(.secondary)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                Text(question.displayPrompt)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.primary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(expanded ? nil : 2)
                if !question.translationZh.isEmpty {
                    Text(question.translationZh)
                        .font(.system(size: 14))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(expanded ? nil : 2)
                }
                if expanded {
                    Divider()
                    HStack(spacing: 6) {
                        Text("你的答案：\(selectedText)")
                            .foregroundColor(correct ? .doneGreen : .red)
                        if !correct {
                            Text("· 正确答案：\(question.answer)")
                                .foregroundColor(.secondary)
                        }
                    }
                    .font(.system(size: 13, weight: .medium))
                    if !question.displayAnalysis.isEmpty {
                        Text(question.displayAnalysis)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(question.level) 已答题目，\(correct ? "答对" : "答错")，点按\(expanded ? "收起" : "查看")详情")
    }
}
