import SwiftUI

private struct GrammarSpellTile: Identifiable, Equatable {
    let id: String
    let ch: String
}

private struct SavedGrammarSpellState {
    let tiles: [GrammarSpellTile]
    let picked: [String]
    let pickedTileIDs: [String]
    let typedAnswer: String
    let solved: Bool
    let showHint: Bool
}

/// 拼句模式：使用内置润色题库，给出简短中文线索（有例句时显示挖空例句），
/// 支持点选卡片或打字输入；可按総仮名或漢字表記拼出答案。
struct GrammarSpellingView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tileNamespace
    @AppStorage("grammarSpellingInputMode") private var inputModeRaw = SpellingInputMode.tiles.rawValue
    @AppStorage("grammarSpellingForm") private var formRaw = SpellingForm.kana.rawValue
    /// 答完自动发音开关（拼词 / 拼句 / 强化测试共用，可在各练习设置页关闭）。
    @AppStorage("practiceAutoSpeak") private var autoSpeak = true
    @FocusState private var answerFocused: Bool

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }
    private var inputMode: SpellingInputMode { SpellingInputMode(rawValue: inputModeRaw) ?? .tiles }
    private var spellingForm: SpellingForm { SpellingForm(rawValue: formRaw) ?? .kana }
    private var inputModeBinding: Binding<SpellingInputMode> {
        Binding(get: { inputMode }, set: { inputModeRaw = $0.rawValue })
    }
    private var spellingFormBinding: Binding<SpellingForm> {
        Binding(get: { spellingForm }, set: { formRaw = $0.rawValue })
    }

    private let bookPointsSnapshot: [GrammarPoint]?
    private var bookOnly: Bool { bookPointsSnapshot != nil }

    @State private var scope: GrammarQuizScope
    @State private var selectedBookIDs: Set<String>
    @State private var autoRemoveCorrect: Bool
    @State private var showFilter = false
    @State private var queue: [GrammarSpellingItem] = []
    @State private var index = 0
    @State private var tiles: [GrammarSpellTile] = []
    @State private var picked: [String] = []
    @State private var pickedTileIDs: [String] = []
    @State private var wrongTileID: String?
    @State private var shakeCounts: [String: Int] = [:]
    @State private var solved = false
    @State private var typedAnswer = ""
    @State private var typedWrong = false
    @State private var typedShakeCount: CGFloat = 0
    @State private var correctCount = 0
    @State private var wrongCount = 0
    @State private var showHint = false
    @State private var savedStates: [Int: SavedGrammarSpellState] = [:]
    @State private var detailPoint: GrammarPoint?
    @State private var started = false
    @State private var showEmptyAlert = false

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private var contentMaxWidth: CGFloat { wideLayout ? 720 : .infinity }
    private var tileColumns: Int { wideLayout ? 8 : 5 }

    /// 干扰项字符池：取自题库全部答案的假名，保证候选字符贴近语法读音。
    private static let kanaPool: [String] = Array(Set(
        GrammarSpellingBank.shared.items.flatMap { $0.answerKana.map(String.init) }
    ))

    init(bookPoints: [GrammarPoint]? = nil) {
        self.bookPointsSnapshot = bookPoints
        _scope = State(initialValue: bookPoints == nil ? .current : .starred)
        _selectedBookIDs = State(initialValue: Set((bookPoints ?? []).map(\.id)))
        _autoRemoveCorrect = State(initialValue: true)
    }

    private var availableBookPoints: [GrammarPoint] {
        guard let snapshot = bookPointsSnapshot else { return [] }
        let starred = Set(store.starredGrammarPoints().map(\.id))
        return snapshot.filter { starred.contains($0.id) }
    }

    private var selectedBookPoints: [GrammarPoint] {
        availableBookPoints.filter { selectedBookIDs.contains($0.id) }
    }

    private var scopePoints: [GrammarPoint] {
        if bookOnly { return selectedBookPoints }
        return scope.points(in: store)
    }

    /// 当前范围在拼句题库中实际可练的题目（同读音去重，题目数与实际轮次一致）。
    private var scopeItems: [GrammarSpellingItem] {
        var seen = Set<String>()
        var list: [GrammarSpellingItem] = []
        for item in GrammarSpellingBank.shared.items(for: scopePoints) where !item.answerKana.isEmpty {
            if seen.insert(item.answerKana).inserted {
                list.append(item)
            }
        }
        return list
    }

    private var current: GrammarSpellingItem? {
        index >= 0 && index < queue.count ? queue[index] : nil
    }

    /// 需要用户拼出的字符序列：総仮名取 answerKana，漢字表記取 answer。
    private var target: [String] {
        guard let item = current else { return [] }
        return spellingForm.targetCharacters(kana: item.answerKana, japanese: item.answer)
    }

    private func answerDisplayText(_ item: GrammarSpellingItem) -> String {
        item.answer == item.answerKana ? item.answer : "\(item.answer)（\(item.answerKana)）"
    }

    var body: some View {
        NavigationStack {
            Group {
                if !started {
                    setupView
                } else if let item = current {
                    questionView(item)
                } else if queue.isEmpty {
                    emptyView
                } else {
                    summaryView
                }
            }
            .navigationTitle("拼句模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("暂无可用题目", isPresented: $showEmptyAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(emptyHint)
            }
            .adaptiveFullScreen(item: $detailPoint) { point in
                NavigationStack {
                    GrammarDetailView(point: point)
                }
                .presentationDragIndicator(.visible)
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Setup

    private var setupView: some View {
        Form {
            if bookOnly {
                Section("范围") {
                    HStack(spacing: 10) {
                        Image(systemName: "bookmark")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.brandAccent)
                        Text("语法本")
                            .font(.system(size: 17, weight: .semibold))
                        Spacer(minLength: 8)
                        Text("\(bookPointsSnapshot?.count ?? 0) 条语法")
                            .font(.system(size: 15))
                            .foregroundColor(.secondary)
                    }
                    Button {
                        showFilter = true
                    } label: {
                        HStack(spacing: 8) {
                            Text("筛选")
                                .foregroundColor(.primary)
                            Spacer(minLength: 8)
                            Text("已选 \(selectedBookPoints.count)/\(bookPointsSnapshot?.count ?? 0)")
                                .font(.system(size: 15))
                                .foregroundColor(.secondary)
                                .monospacedDigit()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(Color.secondary.opacity(0.5))
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("筛选语法，已选 \(selectedBookPoints.count) / \(bookPointsSnapshot?.count ?? 0)")
                }
            } else {
                Section("范围") {
                    Picker("范围", selection: $scope) {
                        ForEach(GrammarQuizScope.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("共 \(scopeItems.count) 题")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
            }

            Section {
                Picker("作答方式", selection: inputModeBinding) {
                    ForEach(SpellingInputMode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                Picker("拼写形式", selection: spellingFormBinding) {
                    ForEach(SpellingForm.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
                Text(spellingForm.explanation)
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                Toggle("答完自动发音", isOn: $autoSpeak)
            } header: {
                Text("拼句设置")
            } footer: {
                Text(inputMode == .typing
                     ? "点「检查」或回车提交。"
                     : "按顺序点选。")
            }

            if bookOnly {
                Section("正确作答后") {
                    Toggle("自动移出语法本", isOn: $autoRemoveCorrect)
                }
            }

            Section {
                Button {
                    startSpelling()
                } label: {
                    Text("开始拼句")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentFill)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            }
        }
        .sheet(isPresented: $showFilter) {
            GrammarPracticeFilterSheet(
                points: bookPointsSnapshot ?? [],
                selectedIDs: $selectedBookIDs
            )
        }
    }

    private var emptyHint: String {
        if bookOnly {
            let snapshot = bookPointsSnapshot ?? []
            if snapshot.isEmpty { return "语法本暂无语法。" }
            if selectedBookIDs.isEmpty { return "请至少选择一条语法。" }
            if scopePoints.isEmpty { return "语法本中已无可用语法。" }
            return "所选语法暂无可用题目。"
        }
        if scopePoints.isEmpty {
            switch scope {
            case .weak: return "请先将语法不熟次数标记到 2 以上。"
            case .starred: return "语法本暂无语法。"
            case .current: return "当前语法任务暂无语法。"
            }
        }
        return "当前范围暂无可用题目。"
    }

    private var emptyView: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 44))
                .foregroundColor(.secondary)
            Text("当前范围暂无可用题目")
                .font(.system(size: 16, weight: .medium))
            Button("返回列表") { dismiss() }
                .buttonStyle(.bordered)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func questionView(_ item: GrammarSpellingItem) -> some View {
        Group {
            if inputMode == .typing {
                ScrollView {
                    questionContent(item)
                }
                .scrollDismissesKeyboard(.interactively)
            } else {
                questionContent(item)
            }
        }
        .frame(maxWidth: contentMaxWidth)
        .frame(maxWidth: .infinity)
        .onChange(of: typedAnswer) { _, _ in
            typedWrong = false
        }
    }

    @ViewBuilder
    private func questionContent(_ item: GrammarSpellingItem) -> some View {
        VStack(spacing: 0) {
            questionHeader(item)

            if inputMode == .tiles {
                tileSlots
            } else {
                typingInputArea(chars: target)
            }

            answerFeedback(item)

            Spacer(minLength: 10)

            if inputMode == .tiles {
                tileGrid
            }

            bottomActions(item)
                .padding(.top, 14)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
    }

    private func questionHeader(_ item: GrammarSpellingItem) -> some View {
        VStack(spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                Text("第 \(index + 1) / \(queue.count) 题")
                    .font(.system(size: 13))
                    .foregroundColor(.secondary)
                    .fixedSize()
                HStack(spacing: 6) {
                    Text(item.level)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.brandAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.brandAccent.opacity(0.12)))
                    if !item.category.isEmpty {
                        Text(item.category)
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            Text(item.question)
                .font(.system(size: 21, weight: .semibold))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
                .fixedSize(horizontal: false, vertical: true)
            if let patternPrompt = item.patternPrompt, !patternPrompt.isEmpty {
                contextText(patternPrompt)
                    .font(.system(size: 17, weight: .medium))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.softFill)
                    )
                    .padding(.horizontal, 20)
                    .padding(.top, 2)
            }
            if let context = item.context, !context.isEmpty {
                VStack(spacing: 4) {
                    contextText(context)
                        .font(.system(size: 16))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    if solved, let zh = item.contextZh, !zh.isEmpty {
                        Text(zh)
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.softFill)
                )
                .padding(.horizontal, 20)
                .padding(.top, 2)
            }
        }
        .padding(.top, 22)
    }

    private var tileSlots: some View {
        let chars = target
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(chars.enumerated()), id: \.offset) { ordinal, ch in
                    let isPicked = ordinal < picked.count
                    let hint = showHint && ordinal == picked.count
                    let hintChar = hint ? ch : ""
                    let matchedID: String? = (isPicked && ordinal < pickedTileIDs.count)
                        ? "spell-\(pickedTileIDs[ordinal])"
                        : nil
                    slotCell(
                        text: isPicked ? picked[ordinal] : (hintChar.isEmpty ? " " : hintChar),
                        isPicked: isPicked,
                        isHint: hint,
                        matchedID: matchedID
                    )
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.top, 24)
    }

    private func typingInputArea(chars: [String]) -> some View {
        VStack(spacing: 8) {
            TextField(typingPlaceholder, text: $typedAnswer)
                .font(.system(size: 24, weight: .medium))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.done)
                .focused($answerFocused)
                .disabled(solved)
                .onSubmit { submitTypedAnswer() }
                .frame(maxWidth: .infinity, minHeight: 56)
                .padding(.horizontal, 64)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.softFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(
                            solved ? Color.doneGreen.opacity(0.7) : (typedWrong ? Color.red.opacity(0.75) : Color.clear),
                            lineWidth: 1.5
                        )
                )
                .overlay(alignment: .trailing) {
                    if solved {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.doneGreen)
                            .padding(.trailing, 14)
                    } else {
                        Button("检查") {
                            submitTypedAnswer()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.accentFill)
                        .disabled(typedAnswer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .padding(.trailing, 8)
                    }
                }
                .modifier(ShakeEffect(animatableData: typedShakeCount))
                .padding(.horizontal, 16)

            Text("\(spellingForm.title) · 共 \(chars.count) 个字符")
                .font(.system(size: 13))
                .foregroundColor(.secondary)
        }
        .padding(.top, 24)
    }

    private var typingPlaceholder: String {
        switch spellingForm {
        case .kana: return "输入総仮名"
        case .japanese: return "输入漢字表記"
        }
    }

    @ViewBuilder
    private func answerFeedback(_ item: GrammarSpellingItem) -> some View {
        if solved {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("✓ 正确：\(answerDisplayText(item))")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.doneGreen)
                        .multilineTextAlignment(.center)
                    PracticeSpeakerButton { playGrammar(item) }
                }
                .padding(.horizontal, 20)

                if let point = GrammarStore.shared.point(id: item.id) {
                    let connections = grammarConnections(for: point)
                    if !connections.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("接续")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.secondary)
                            ForEach(connections, id: \.self) { conn in
                                Text(conn)
                                    .font(.system(size: 15))
                                    .foregroundColor(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.softFill)
                        )
                        .padding(.horizontal, 20)
                    }
                }
            }
            .padding(.top, 14)
        } else {
            Group {
                if inputMode == .typing, showHint, let first = target.first {
                    Text("提示：首字为「\(first)」，共 \(target.count) 个字符")
                } else if inputMode == .typing {
                    Text("点「检查」或回车提交。")
                } else {
                    Text("按顺序点选。")
                }
            }
            .font(.system(size: 13))
            .foregroundColor(.secondary)
            .padding(.top, 14)
        }
    }

    private var tileGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: tileColumns), spacing: 10) {
            ForEach(tiles) { tile in
                Button {
                    handleTap(tile)
                } label: {
                    Text(tile.ch)
                        .font(.system(size: 22, weight: .medium))
                        .foregroundColor(.primary)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(wrongTileID == tile.id ? Color.red.opacity(0.22) : Color.softFill)
                        )
                        .matchedGeometryEffect(id: "spell-\(tile.id)", in: tileNamespace)
                        .modifier(ShakeEffect(animatableData: CGFloat(shakeCounts[tile.id] ?? 0)))
                }
                .buttonStyle(.plain)
                .disabled(solved)
            }
        }
        .padding(.horizontal, 16)
        .animation(motionAllowed ? MotionSpec.state : nil, value: tiles.count)
    }

    private func bottomActions(_ item: GrammarSpellingItem) -> some View {
        HStack(spacing: 10) {
            Button {
                goPrevious()
            } label: {
                Label("上一题", systemImage: "chevron.left")
            }
            .buttonStyle(.bordered)
            .disabled(index == 0)

            if solved {
                if GrammarStore.shared.point(id: item.id) != nil {
                    Button {
                        detailPoint = GrammarStore.shared.point(id: item.id)
                    } label: {
                        Label("查看详情", systemImage: "text.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                }

                Button {
                    advance()
                } label: {
                    Label(index + 1 < queue.count ? "下一个" : "完成", systemImage: "chevron.right")
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentFill)
            } else {
                Button {
                    showHint = true
                } label: {
                    Label("提示", systemImage: "lightbulb")
                }
                .buttonStyle(.bordered)
                .disabled(inputMode == .tiles && picked.count >= target.count)

                Button {
                    advance()
                } label: {
                    Label(index + 1 < queue.count ? "跳过" : "结束", systemImage: "forward.end")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    @ViewBuilder
    private func slotCell(
        text: String,
        isPicked: Bool,
        isHint: Bool,
        matchedID: String?
    ) -> some View {
        let base = Text(text)
            .font(.system(size: 24, weight: .medium))
            .foregroundColor(isPicked ? .brandAccent : (isHint ? .secondary : .clear))
            .frame(minWidth: 34, minHeight: 46)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHint ? Color.brandAccent.opacity(0.07) : Color.softFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isHint ? Color.brandAccent.opacity(0.4) : Color.clear, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            )
        if let matchedID {
            base.matchedGeometryEffect(id: matchedID, in: tileNamespace)
        } else {
            base
        }
    }

    /// 语法的接续列表（按义项去重，保持原顺序）。
    private func grammarConnections(for point: GrammarPoint) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for sense in point.senses {
            let text = sense.connection.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty, seen.insert(text).inserted {
                result.append(text)
            }
        }
        return result
    }

    /// 把例句中的挖空（＿＿＿）渲染成朱色，其余保持正文样式。
    private func contextText(_ raw: String) -> Text {
        let parts = raw.components(separatedBy: "＿＿＿")
        guard parts.count > 1 else { return Text(raw) }
        var result = Text("")
        for (i, part) in parts.enumerated() {
            if i > 0 {
                result = result + Text("＿＿＿").foregroundStyle(Color.brandAccent)
            }
            result = result + Text(part)
        }
        return result
    }

    private var summaryView: some View {
        VStack(spacing: 16) {
            CompletionSeal()
            Text("拼句练习完成")
                .font(.system(size: 22, weight: .bold))
            Text("正确 \(correctCount) 题 · 错误 \(wrongCount) 次")
                .font(.system(size: 15))
                .foregroundColor(.secondary)
            HStack(spacing: 12) {
                if !queue.isEmpty {
                    Button("上一题") { goPrevious() }
                        .buttonStyle(.bordered)
                }
                Button("再来一轮") { restartFromSummary() }
                    .buttonStyle(.borderedProminent)
                Button("返回列表") { dismiss() }
                    .buttonStyle(.bordered)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func startSpelling() {
        guard !scopeItems.isEmpty else {
            showEmptyAlert = true
            return
        }
        started = true
        restart()
    }

    private func restartFromSummary() {
        guard !scopeItems.isEmpty else {
            showEmptyAlert = true
            return
        }
        restart()
    }

    private func restart() {
        // 只取所选范围、题库已收录的条目；同一读音只保留一题，避免一轮里出现重复答案。
        queue = scopeItems.shuffled()
        index = 0
        correctCount = 0
        wrongCount = 0
        savedStates = [:]
        typedAnswer = ""
        typedWrong = false
        typedShakeCount = 0
        answerFocused = false
        loadCurrent()
    }

    /// 载入当前题：优先恢复该题已保存的作答进度，否则生成新卡片。
    private func loadCurrent() {
        wrongTileID = nil
        shakeCounts = [:]
        typedWrong = false
        guard current != nil else {
            tiles = []
            picked = []
            pickedTileIDs = []
            typedAnswer = ""
            solved = false
            showHint = false
            answerFocused = false
            return
        }
        if let saved = savedStates[index] {
            tiles = saved.tiles
            picked = saved.picked
            pickedTileIDs = saved.pickedTileIDs
            typedAnswer = saved.typedAnswer
            solved = saved.solved
            showHint = saved.showHint
            focusTypingInputIfNeeded()
            return
        }
        picked = []
        pickedTileIDs = []
        typedAnswer = ""
        solved = false
        showHint = false
        let chars = target
        guard !chars.isEmpty else {
            tiles = []
            answerFocused = false
            return
        }
        var items: [GrammarSpellTile] = chars.enumerated().map { GrammarSpellTile(id: "t\($0.offset)", ch: $0.element) }
        let extraCount = max(2, min(4, 10 - chars.count))
        for i in 0..<extraCount {
            let ch = Self.kanaPool.randomElement() ?? "あ"
            items.append(GrammarSpellTile(id: "x\(i)", ch: ch))
        }
        tiles = items.shuffled()
        focusTypingInputIfNeeded()
    }

    private func focusTypingInputIfNeeded() {
        guard inputMode == .typing, !solved else {
            answerFocused = false
            return
        }
        DispatchQueue.main.async { answerFocused = true }
    }

    /// 每题首次答对时计数；从语法本进入并按设置开启时，把该语法移出语法本。
    private func registerCorrect(_ item: GrammarSpellingItem) {
        correctCount += 1
        if bookOnly && autoRemoveCorrect {
            store.unstarGrammar(item.id)
        }
    }

    private func grammarPoint(for item: GrammarSpellingItem) -> GrammarPoint? {
        GrammarStore.shared.point(id: item.id)
            ?? GrammarStore.shared.allItemsAcrossLibraries.first { $0.id == item.id }
    }

    /// 朗读答对题目的语法句型；题库条目找不到对应语法点时退回朗读答案本身。
    private func playGrammar(_ item: GrammarSpellingItem) {
        let raw: String
        let speech: String
        if let point = grammarPoint(for: item), let text = GrammarSpeech.patternText(point.pattern) {
            raw = point.pattern
            speech = text
        } else if let text = GrammarSpeech.patternText(item.answer) {
            raw = item.answer
            speech = text
        } else {
            return
        }
        SpeechService.shared.speakExample(
            rawText: raw,
            fallbackSpeech: speech,
            kind: .grammar,
            rate: Float(store.settings.speechRate)
        )
    }

    private func saveCurrent() {
        guard current != nil else { return }
        savedStates[index] = SavedGrammarSpellState(
            tiles: tiles,
            picked: picked,
            pickedTileIDs: pickedTileIDs,
            typedAnswer: typedAnswer,
            solved: solved,
            showHint: showHint
        )
    }

    private func submitTypedAnswer() {
        guard !solved, let item = current else { return }
        let chars = target
        guard !chars.isEmpty else { return }
        let answer = typedAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return }
        let expected = spellingForm.normalizedAnswer(chars.joined())
        if spellingForm.normalizedAnswer(answer) == expected {
            answerFocused = false
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                solved = true
                registerCorrect(item)
            }
            ToolHaptic.success()
            if autoSpeak { playGrammar(item) }
        } else {
            wrongCount += 1
            ToolHaptic.warning()
            if motionAllowed {
                withAnimation(MotionSpec.quick) { typedWrong = true }
                withAnimation(.linear(duration: 0.28)) { typedShakeCount += 1 }
            } else {
                typedWrong = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                typedWrong = false
            }
        }
    }

    private func handleTap(_ tile: GrammarSpellTile) {
        guard !solved, let item = current else { return }
        let chars = target
        guard picked.count < chars.count else { return }
        let expected = chars[picked.count]
        if tile.ch == expected {
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                picked.append(tile.ch)
                pickedTileIDs.append(tile.id)
                tiles.removeAll { $0.id == tile.id }
                if picked.count == chars.count {
                    solved = true
                    registerCorrect(item)
                }
            }
            ToolHaptic.tap()
            if picked.count == chars.count {
                ToolHaptic.success()
                if autoSpeak { playGrammar(item) }
            }
        } else {
            wrongCount += 1
            ToolHaptic.warning()
            if motionAllowed {
                withAnimation(MotionSpec.quick) { wrongTileID = tile.id }
                withAnimation(.linear(duration: 0.28)) {
                    shakeCounts[tile.id, default: 0] += 1
                }
            } else {
                wrongTileID = tile.id
            }
            let tid = tile.id
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                if wrongTileID == tid { wrongTileID = nil }
            }
        }
    }

    private func advance() {
        saveCurrent()
        index += 1
        loadCurrent()
    }

    private func goPrevious() {
        if index >= queue.count {
            guard !queue.isEmpty else { return }
            index = queue.count - 1
            loadCurrent()
            return
        }
        guard index > 0 else { return }
        saveCurrent()
        index -= 1
        loadCurrent()
    }
}
