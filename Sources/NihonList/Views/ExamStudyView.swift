import SwiftUI

/// 真题首页：按级别（N5–N1）列出试卷，点击进入试卷详情（听力播放 + 题目 + 解析）。
/// 布局对齐记单词 / 记语法：
/// - iPhone：液态玻璃顶栏（搜索 + 排序 / 真题 / 真题成绩 + 更多）+ 级别 Chips + 列表
/// - iPad：300pt 侧栏（级别分类 + 工具）+ 右侧主屏（当前级别全部试卷 / 试卷详情）
struct ExamStudyView: View {
    @AppStorage("examSelectedLevel") private var selectedLevel: String = "N1"
    @AppStorage("examSortNewestFirst") private var sortNewestFirst: Bool = true
    @EnvironmentObject private var examPresenter: ExamDetailPresenter
    @EnvironmentObject private var exercisePresenter: ExercisePresenter
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var levelChipNamespace
    @State private var sheetItem: ExamSheet?
    @State private var selectedBankCategory: BankCategory = .exercises
    @State private var selectedExerciseLevel: String = ExerciseBank.allLevel

    private var canSlide: Bool { appAnimationsEnabled && !reduceMotion }
    private var transitionAnimation: Animation? {
        appAnimationsEnabled ? (reduceMotion ? MotionSpec.quick : MotionSpec.screen) : nil
    }

    private enum BankCategory: String, CaseIterable, Identifiable {
        case exercises
        case exams

        var id: String { rawValue }
        var title: String { self == .exercises ? "习题" : "真题" }
    }

    private enum ExamSheet: String, Identifiable {
        case search
        case stats
        case records
        case wrongBook
        case favoriteBook
        case notes

        var id: String { rawValue }
    }

    private let levels = ["N1", "N2", "N3", "N4", "N5"]
    private let exerciseFallbackLevels = ["N1", "N2", "N3"]

    private var isWide: Bool { horizontalSizeClass == .regular }

    /// 习题答题页打开期间锁定题库页侧栏与分类入口，避免误触静默丢弃当前练习进度。
    private var isExerciseSessionActive: Bool { exercisePresenter.isActive }

    /// 真题详情 / 考试打开期间，同样锁定 iPad 侧栏，保持与习题答题页一致的置灰反馈。
    private var isExamDetailActive: Bool {
        selectedBankCategory == .exams && examPresenter.activeID != nil
    }

    private var isWideSidebarLocked: Bool { isExerciseSessionActive || isExamDetailActive }

    private var exerciseLevels: [String] {
        let available = ExerciseBank.shared.levels
        let jlptLevels = available.isEmpty ? exerciseFallbackLevels : available
        return [ExerciseBank.allLevel] + jlptLevels
    }

    /// 笔记列表在手机端也全屏呈现，避免内部推入的手写编辑页与 sheet 下拉手势冲突。
    private var sheetBindingWithoutNotes: Binding<ExamSheet?> {
        Binding(
            get: { sheetItem == .notes ? nil : sheetItem },
            set: { sheetItem = $0 }
        )
    }

    private var notesFullScreenBinding: Binding<ExamSheet?> {
        Binding(
            get: { sheetItem == .notes ? sheetItem : nil },
            set: { sheetItem = $0 }
        )
    }

    private var exams: [ExamIndexEntry] {
        let list = ExamStore.shared.exams(level: selectedLevel)
        return sortNewestFirst ? list : Array(list.reversed())
    }

    private var allExamCount: Int {
        ExamStore.shared.allExams.count
    }

    /// 与单词 / 语法页统一的标题结构：主标题为当前级别，副标题为数量。
    private var pageTitle: String {
        selectedBankCategory == .exams ? selectedLevel : selectedExerciseLevel
    }

    private var pageSubtitle: String {
        selectedBankCategory == .exams ? "\(exams.count) 套真题" : "\(ExerciseSubject.allCases.count) 个分类"
    }

    private var listSectionTitle: String { "\(pageTitle) · \(pageSubtitle)" }

    private var exerciseLevelSummary: String {
        let jlptLevels = exerciseLevels.filter { $0 != ExerciseBank.allLevel && $0 != "未分级" }
        let first = jlptLevels.first ?? "N1"
        let last = jlptLevels.last ?? first
        let range = first == last ? first : "\(first)–\(last)"
        let ungraded = exerciseLevels.contains("未分级") ? " · 未分级" : ""
        return "JLPT \(range)\(ungraded) · \(ExerciseBank.shared.questions.count) 题"
    }

    var body: some View {
        Group {
            if isWide {
                wideLayout
            } else {
                compactLayout
            }
        }
        .background(AppBackground())
        .adaptiveFullScreen(item: sheetBindingWithoutNotes) { sheet in
            sheetContent(for: sheet)
        }
        .fullScreenCover(item: notesFullScreenBinding) { sheet in
            sheetContent(for: sheet)
        }
        .onChange(of: examPresenter.activeID) { _, newValue in
            // iPad 上从搜索等入口打开真题详情时，题库页自动回到「真题」分类。
            if isWide, newValue != nil {
                if exercisePresenter.isActive {
                    exercisePresenter.close()
                }
                if selectedBankCategory != .exams {
                    selectedBankCategory = .exams
                }
            }
        }
    }

    // MARK: - iPhone

    private var compactLayout: some View {
        VStack(spacing: 0) {
            topBar
            if selectedBankCategory == .exams {
                levelChipsRow(levels: levels, currentLevel: selectedLevel) { level in
                    selectLevel(level)
                }
                examList(showsHeader: true)
            } else {
                levelChipsRow(levels: exerciseLevels, currentLevel: selectedExerciseLevel) { level in
                    selectExerciseLevel(level)
                }
                exerciseList(showsHeader: true)
            }
        }
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 8) {
            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    searchGlassButton
                    if selectedBankCategory == .exams {
                        sortGlassMenu
                    }
                }
            }

            Spacer(minLength: 0)

            categorySwitch

            Spacer(minLength: 0)

            LiquidGlassGroup(spacing: 8) {
                HStack(spacing: 8) {
                    if selectedBankCategory == .exams {
                        recordsGlassButton
                    }
                    moreGlassMenu
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 2)
        .padding(.bottom, 8)
    }

    /// 与学习统计里「汇总 / 单词 / 语法 / 真题 / 习题」一致的系统分段控件（iOS 26 自动呈现液态玻璃）。
    private var categorySwitch: some View {
        Picker("", selection: categorySelection) {
            ForEach(BankCategory.allCases) { category in
                Text(category.title).tag(category)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .frame(width: 132)
        // 分段控件默认高度 32pt；上下各补 2pt，让侧栏头部与单词 / 语法页的 36pt 进度行高度对齐。
        .padding(.vertical, 2)
        .animation(canSlide ? MotionSpec.selection : nil, value: selectedBankCategory)
    }

    private var categorySelection: Binding<BankCategory> {
        Binding(
            get: { selectedBankCategory },
            set: { selectBankCategory($0) }
        )
    }

    private var searchGlassButton: some View {
        Button {
            sheetItem = .search
        } label: {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(selectedBankCategory == .exams ? "搜索试卷" : "搜索习题")
    }

    private var sortGlassMenu: some View {
        Menu {
            sortMenuContent
        } label: {
            Image(systemName: StudyTopBarMetrics.sortSymbol)
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("试卷排序")
    }

    private var recordsGlassButton: some View {
        Button {
            sheetItem = .records
        } label: {
            Image(systemName: "checkmark.seal")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("真题成绩")
    }

    private var moreGlassMenu: some View {
        Menu {
            moreMenuContent
        } label: {
            Image(systemName: "square.grid.2x2")
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: StudyTopBarMetrics.glassButtonSize, height: StudyTopBarMetrics.glassButtonSize)
                .contentShape(Circle())
                .liquidGlassCircle()
        }
        .accessibilityLabel("更多")
    }

    @ViewBuilder
    private var sortMenuContent: some View {
        Button {
            sortNewestFirst = true
        } label: {
            HStack {
                Text("最新优先")
                if sortNewestFirst { Image(systemName: "checkmark") }
            }
        }
        Button {
            sortNewestFirst = false
        } label: {
            HStack {
                Text("最早优先")
                if !sortNewestFirst { Image(systemName: "checkmark") }
            }
        }
    }

    @ViewBuilder
    private var moreMenuContent: some View {
        Button {
            sheetItem = .stats
        } label: {
            Label("学习统计", systemImage: "chart.bar")
        }
        Divider()
        Button {
            sheetItem = .wrongBook
        } label: {
            Label("错题本", systemImage: "bookmark")
        }
        Button {
            sheetItem = .favoriteBook
        } label: {
            Label("收藏本", systemImage: "heart")
        }
        Button {
            sheetItem = .notes
        } label: {
            Label("笔记本", systemImage: "note.text")
        }
    }

    /// 级别 Chips：与单词 / 语法页的任务 Chips 同一套样式。
    private func levelChipsRow(
        levels: [String],
        currentLevel: String,
        onSelect: @escaping (String) -> Void
    ) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(levels, id: \.self) { level in
                    let selected = level == currentLevel
                    Button {
                        onSelect(level)
                    } label: {
                        Text(level)
                            .font(.system(size: 14, weight: selected ? .semibold : .regular))
                            .foregroundColor(selected ? .brandAccent : .primary)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background {
                                if selected {
                                    Capsule(style: .continuous)
                                        .fill(Color.brandAccent.opacity(0.14))
                                        .matchedGeometryEffect(id: "selectedLevelChip", in: levelChipNamespace)
                                } else {
                                    Capsule(style: .continuous)
                                        .fill(Color.card)
                                }
                            }
                            // 与单词 / 语法页的任务 Chips 保持同样的 44pt 可点击高度，
                            // 让顶栏图标到标签行、标签行到列表的视觉间距完全一致。
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
    }

    // MARK: - iPad 分栏

    private var wideLayout: some View {
        // 显式顶部对齐并让两栏各自填满高度，避免右侧详情层的安全区变化把整页往上拽。
        HStack(alignment: .top, spacing: 0) {
            wideSidebar
                .frame(width: 300)
                .frame(maxHeight: .infinity, alignment: .top)
                .opacity(isWideSidebarLocked ? 0.55 : 1)
                .allowsHitTesting(!isWideSidebarLocked)
                .accessibilityHidden(isWideSidebarLocked)
                .animation(transitionAnimation, value: isWideSidebarLocked)
            Divider()
            wideDetail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    private var wideSidebar: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 4) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(selectedBankCategory == .exams ? "真题" : "习题")
                            .font(.system(size: 28, weight: .bold))
                            .foregroundColor(.primary)
                        Text(selectedBankCategory == .exams
                             ? "JLPT N1–N5 · \(allExamCount) 套"
                             : exerciseLevelSummary)
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Spacer(minLength: 0)
                    sidebarIcon("magnifyingglass") { sheetItem = .search }
                }

                categorySwitch
            }
            .padding(16)

            Divider()

            List {
                if selectedBankCategory == .exams {
                    examSidebarSections
                } else {
                    exerciseSidebarSections
                }
            }
            .listStyle(.insetGrouped)
        }
        .background(Color(.secondarySystemGroupedBackground))
    }

    @ViewBuilder
    private var examSidebarSections: some View {
        Section("级别") {
            ForEach(levels, id: \.self) { level in
                let selected = level == selectedLevel
                Button {
                    selectLevel(level)
                } label: {
                    levelSidebarRow(level, selected: selected)
                }
                .buttonStyle(.plain)
                .listRowBackground(selected ? Color.brandAccent.opacity(0.12) : nil)
            }
        }

        Section("工具") {
            Button {
                sheetItem = .wrongBook
            } label: {
                Label("错题本", systemImage: "bookmark")
            }
            Button {
                sheetItem = .favoriteBook
            } label: {
                Label("收藏本", systemImage: "heart")
            }
            Button {
                sheetItem = .notes
            } label: {
                Label("笔记本", systemImage: "note.text")
            }
            Button {
                sheetItem = .records
            } label: {
                Label("真题成绩", systemImage: "checkmark.seal")
            }
            Button {
                sheetItem = .stats
            } label: {
                Label("学习统计", systemImage: "chart.bar")
            }
        }
    }

    @ViewBuilder
    private var exerciseSidebarSections: some View {
        Section("级别") {
            ForEach(exerciseLevels, id: \.self) { level in
                let selected = level == selectedExerciseLevel
                Button {
                    selectExerciseLevel(level)
                } label: {
                    levelSidebarRow(level, selected: selected)
                }
                .buttonStyle(.plain)
                .listRowBackground(selected ? Color.brandAccent.opacity(0.12) : nil)
            }
        }

        Section("工具") {
            Button {
                sheetItem = .wrongBook
            } label: {
                Label("错题本", systemImage: "bookmark")
            }
            Button {
                sheetItem = .favoriteBook
            } label: {
                Label("收藏本", systemImage: "heart")
            }
            Button {
                sheetItem = .notes
            } label: {
                Label("笔记本", systemImage: "note.text")
            }
            Button {
                sheetItem = .stats
            } label: {
                Label("学习统计", systemImage: "chart.bar")
            }
        }
    }

    private func sidebarIcon(_ name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: name)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(.primary)
                .frame(width: 36, height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func levelSidebarRow(_ level: String, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Text(level)
                .font(.system(size: 17, weight: selected ? .semibold : .regular))
                .foregroundColor(selected ? .brandAccent : .primary)
            Spacer(minLength: 8)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.brandAccent)
            }
        }
        .contentShape(Rectangle())
    }

    private var wideDetail: some View {
        let isShowingExam = selectedBankCategory == .exams && examPresenter.activeID != nil
        let isShowingExercise = selectedBankCategory == .exercises && exercisePresenter.isActive
        let isShowingDetail = isShowingExam || isShowingExercise
        // 列表与试卷详情层不能作为 ZStack 兄弟一起参与定尺寸：详情层里的 NavigationStack
        // 会忽略顶部安全区，作为兄弟会把 ZStack / HStack 撑高，导致列表和侧栏整体上移。
        // 改用 overlay，让详情层只覆盖在上面、不改变列表所在页面的布局尺寸；关闭后仍保留各试卷状态。
        return VStack(spacing: 0) {
            mainHeader
            if selectedBankCategory == .exams {
                examList(showsHeader: false)
            } else {
                exerciseList(showsHeader: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .opacity(isShowingDetail ? 0 : 1)
        .offset(x: isShowingDetail && canSlide ? -14 : 0)
        .allowsHitTesting(!isShowingDetail)
        .accessibilityHidden(isShowingDetail)
        .overlay {
            ExamOverlayHost(usesNavigationChrome: false)
                .opacity(isShowingExam ? 1 : 0)
                .offset(x: isShowingExam ? 0 : (canSlide ? 14 : 0))
                .allowsHitTesting(isShowingExam)
                .accessibilityHidden(!isShowingExam)
        }
        .overlay {
            ExerciseOverlayHost(usesNavigationChrome: false)
                .opacity(isShowingExercise ? 1 : 0)
                .offset(x: isShowingExercise ? 0 : (canSlide ? 14 : 0))
                .allowsHitTesting(isShowingExercise)
                .accessibilityHidden(!isShowingExercise)
        }
        .animation(transitionAnimation, value: isShowingExam)
        .animation(transitionAnimation, value: isShowingExercise)
    }

    private var mainHeader: some View {
        GeometryReader { geo in
            let showsText = geo.size.width >= StudyTopBarMetrics.wideHeaderLabelMinWidth
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pageTitle)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundColor(.primary)
                        .lineLimit(1)
                    Text(pageSubtitle)
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 0)
                if selectedBankCategory == .exams {
                    Menu {
                        sortMenuContent
                    } label: {
                        StudyHeaderMenuLabel(
                            title: "排序",
                            systemImage: StudyTopBarMetrics.sortSymbol,
                            showsText: showsText
                        )
                    }
                }
            }
            .padding(.horizontal, 20)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .frame(height: 56)
        .background(.bar)
    }

    // MARK: - 列表

    @ViewBuilder
    private var examRows: some View {
        if exams.isEmpty {
            emptyRow
        } else {
            ForEach(exams) { exam in
                let selected = isWide && examPresenter.activeID == nil && isExamSelected(exam)
                Button {
                    open(exam)
                } label: {
                    examRow(exam, selected: selected)
                }
                .buttonStyle(.plain)
                .listRowBackground(selected ? Color.brandAccent.opacity(0.12) : nil)
            }
        }
    }

    @ViewBuilder
    private func examList(showsHeader: Bool) -> some View {
        List {
            if showsHeader {
                Section {
                    examRows
                } header: {
                    Text(listSectionTitle)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .textCase(nil)
                }
            } else {
                Section {
                    examRows
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 10)
    }

    @ViewBuilder
    private var exerciseRows: some View {
        ForEach(ExerciseSubject.allCases) { subject in
            let count = ExerciseBank.shared.count(subject: subject, level: selectedExerciseLevel)
            let available = subject.isAvailable && count > 0
            Button {
                openExercise(subject)
            } label: {
                exerciseSubjectRow(subject, count: count, available: available)
            }
            .buttonStyle(.plain)
            .disabled(!available)
        }
    }

    @ViewBuilder
    private func exerciseList(showsHeader: Bool) -> some View {
        List {
            if showsHeader {
                Section {
                    exerciseRows
                } header: {
                    Text("\(selectedExerciseLevel) · 题型")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .textCase(nil)
                }
            } else {
                Section {
                    exerciseRows
                }
            }
        }
        .listStyle(.insetGrouped)
        .contentMargins(.top, 8, for: .scrollContent)
        .environment(\.defaultMinListRowHeight, 10)
    }

    private func exerciseSubjectRow(_ subject: ExerciseSubject, count: Int, available: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: subject.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(available ? .brandAccent : .secondary)
                .frame(width: 42, height: 42)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(available ? Color.brandAccent.opacity(0.10) : Color.softFill)
                )

            Text(subject.title)
                .font(.system(size: 17, weight: .medium))
                .foregroundColor(available ? .primary : .secondary)

            Spacer(minLength: 8)

            if available {
                Text("\(count) 题")
                    .font(.system(size: 14))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color.secondary.opacity(0.5))
            } else {
                Text("即将上线")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule(style: .continuous).fill(Color.softFill))
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel(available ? "\(subject.title)，\(count) 题" : "\(subject.title)，即将上线")
    }

    private var emptyRow: some View {
        VStack(spacing: 12) {
            Image(systemName: "doc.text.magnifyingglass")
                .font(.system(size: 28))
                .foregroundColor(.secondary)
            Text("该级别暂无试卷")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 32)
        .listRowSeparator(.hidden)
    }

    private func open(_ exam: ExamIndexEntry) {
        examPresenter.openOverview(exam)
    }

    private func selectBankCategory(_ category: BankCategory) {
        guard selectedBankCategory != category else { return }
        guard !isExerciseSessionActive else { return }
        if examPresenter.activeID != nil {
            // 考试进行中不允许离开真题页；仅在浏览试卷详情时关闭详情再切换。
            guard !examPresenter.examRunning else { return }
            examPresenter.close()
        }
        if category == .exercises, !exerciseLevels.contains(selectedExerciseLevel) {
            selectedExerciseLevel = ExerciseBank.allLevel
        }
        withAnimation(canSlide ? MotionSpec.selection : nil) {
            selectedBankCategory = category
        }
    }

    private func selectExerciseLevel(_ level: String) {
        guard !isExerciseSessionActive else { return }
        withAnimation(canSlide ? MotionSpec.selection : nil) {
            selectedExerciseLevel = level
        }
    }

    private func openExercise(_ subject: ExerciseSubject) {
        guard !isExerciseSessionActive else { return }
        let count = ExerciseBank.shared.count(subject: subject, level: selectedExerciseLevel)
        guard subject.isAvailable, count > 0 else { return }
        exercisePresenter.openSubject(subject, level: selectedExerciseLevel)
    }

    private func selectLevel(_ level: String) {
        withAnimation(canSlide ? MotionSpec.selection : nil) {
            selectedLevel = level
        }
        // iPad 上切级别时先退出当前试卷详情，回到该级别的试卷列表。
        if examPresenter.activeID != nil {
            examPresenter.close()
        }
    }

    private func isExamSelected(_ exam: ExamIndexEntry) -> Bool {
        guard let active = examPresenter.activeID else { return false }
        if active == "overview:\(exam.id)" { return true }
        return active.hasPrefix("session:\(exam.id):")
    }

    private func examRow(_ exam: ExamIndexEntry, selected: Bool = false) -> some View {
        let examID = exam.examID ?? ""
        return HStack(spacing: 12) {
            Text(exam.tag ?? "JLPT")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(.brandAccent)
                .frame(width: 42, height: 42)
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .stroke(Color.brandAccent.opacity(selected ? 0.9 : 0.45), lineWidth: 1.2)
                )

            VStack(alignment: .leading, spacing: 4) {
                Text(exam.title)
                    .font(.system(size: 17, weight: selected ? .semibold : .medium))
                    .foregroundColor(selected ? .brandAccent : .primary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text("JLPT \(exam.tag ?? "")")
                    ExamPausedSessionBadge(examID: examID)
                }
                .font(.system(size: 14))
                .foregroundColor(.secondary)
            }

            Spacer(minLength: 8)
            if isWide {
                if selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(.brandAccent)
                }
            } else {
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(Color.secondary.opacity(0.5))
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func sheetContent(for sheet: ExamSheet) -> some View {
        switch sheet {
        case .search:
            if selectedBankCategory == .exercises {
                ExerciseSearchView()
            } else {
                ExamPaperSearchView()
            }
        case .stats:
            StatsView(initialScope: selectedBankCategory == .exercises ? .exercise : .exam)
        case .records:
            ExamRecordsView()
        case .wrongBook:
            WrongBookView(
                kind: .wrong,
                scope: selectedBankCategory == .exercises ? .exercise : .exam
            )
        case .favoriteBook:
            WrongBookView(
                kind: .favorite,
                scope: selectedBankCategory == .exercises ? .exercise : .exam
            )
        case .notes:
            NotesListView(scope: selectedBankCategory == .exercises ? .exercise : .exam)
        }
    }
}

// MARK: - 暂停考试状态徽标

/// 只订阅考试会话集合的小徽标：有暂停中的考试时在试卷列表显示图标 + 文案。
struct ExamPausedSessionBadge: View {
    let examID: String
    @State private var isPaused = false

    var body: some View {
        Group {
            if isPaused {
                HStack(spacing: 3) {
                    Image(systemName: "pause.circle.fill")
                    Text("考试暂停")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.brandAccent)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule(style: .continuous).fill(Color.brandAccent.opacity(0.12)))
                .accessibilityLabel("考试暂停中")
            }
        }
        .onAppear { refresh(ExamSessionStore.shared.sessions) }
        .onReceive(ExamSessionStore.shared.$sessions) { sessions in refresh(sessions) }
    }

    /// 直接使用 `@Published` 随通知发出的新值：它在属性写入前发布，回调里再读 store 会拿到旧会话集合。
    private func refresh(_ sessions: [String: ExamSessionSnapshot]) {
        let value = Self.isPaused(examID: examID, in: sessions)
        if value != isPaused {
            isPaused = value
        }
    }

    /// 徽标是否显示只取决于给定会话集合，便于独立验证新增 / 移除会话后的状态变化。
    static func isPaused(examID: String, in sessions: [String: ExamSessionSnapshot]) -> Bool {
        !examID.isEmpty && sessions[examID] != nil
    }
}

// MARK: - 听力下载状态叶子视图

/// 试卷信息页的听力状态文字（已下载 / 按需下载 / 暂无），同样只跟随下载集合变化。
struct ExamAudioAvailabilityText: View {
    let examID: String
    let hasAudio: Bool
    @State private var downloaded = false

    var body: some View {
        Text(hasAudio ? (downloaded ? "已下载" : "按需下载") : "暂无")
            .onAppear { refresh() }
            .onReceive(ExamAudioCache.shared.$downloading) { _ in refresh() }
            .onReceive(ExamAudioCache.shared.$cachedBytes) { _ in refresh() }
    }

    private func refresh() {
        let value = !examID.isEmpty && ExamAudioCache.shared.hasLocal(examID)
        if value != downloaded { downloaded = value }
    }
}
