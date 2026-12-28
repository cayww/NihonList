import SwiftUI

private struct SpellTile: Identifiable, Equatable {
    let id: String
    let ch: String
}

private struct SavedSpellState {
    let tiles: [SpellTile]
    let picked: [String]
    let pickedTileIDs: [String]
    let typedAnswer: String
    let solved: Bool
    let showHint: Bool
}

/// 拼词模式：给出释义与单词，支持点选卡片或打字输入；可按総仮名或漢字表記拼词。
struct SpellingView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tileNamespace
    @AppStorage("spellingInputMode") private var inputModeRaw = SpellingInputMode.tiles.rawValue
    @AppStorage("spellingForm") private var formRaw = SpellingForm.kana.rawValue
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

    private let bookWordsSnapshot: [VocabWord]?
    private var bookOnly: Bool { bookWordsSnapshot != nil }

    @State private var scope: QuizScope
    @State private var selectedBookIDs: Set<String>
    @State private var autoRemoveCorrect: Bool
    @State private var showFilter = false
    @State private var queue: [VocabWord] = []
    @State private var index = 0
    @State private var tiles: [SpellTile] = []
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
    @State private var savedStates: [Int: SavedSpellState] = [:]
    @State private var detailWord: VocabWord?
    @State private var started = false
    @State private var showEmptyAlert = false

    private static let kanaPool = Array("あいうえおかきくけこさしすせそたちつてとなにぬねのはひふへほまみむめもやゆよらりるれろわをんがぎぐげござじずぜぞだでどばびぶべぼぱぴぷぺぽっゃゅょーアイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワヲン")

    init(bookWords: [VocabWord]? = nil) {
        self.bookWordsSnapshot = bookWords
        _scope = State(initialValue: bookWords == nil ? .current : .starred)
        _selectedBookIDs = State(initialValue: Set((bookWords ?? []).map(\.id)))
        _autoRemoveCorrect = State(initialValue: true)
    }

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private var contentMaxWidth: CGFloat { wideLayout ? 720 : .infinity }
    private var tileColumns: Int { wideLayout ? 8 : 5 }

    private var availableBookWords: [VocabWord] {
        guard let snapshot = bookWordsSnapshot else { return [] }
        let starred = Set(store.starredWords().map(\.id))
        return snapshot.filter { starred.contains($0.id) }
    }

    private var selectedBookWords: [VocabWord] {
        availableBookWords.filter { selectedBookIDs.contains($0.id) }
    }

    private var scopeWords: [VocabWord] {
        if bookOnly { return selectedBookWords }
        return scope.words(in: store)
    }

    private var current: VocabWord? {
        index >= 0 && index < queue.count ? queue[index] : nil
    }

    private var target: [String] {
        guard let w = current else { return [] }
        return spellingForm.targetCharacters(for: w)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !started {
                    setupView
                } else if let w = current {
                    questionView(w)
                } else {
                    summaryView
                }
            }
            .navigationTitle("拼词模式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("暂无可用单词", isPresented: $showEmptyAlert) {
                Button("好", role: .cancel) {}
            } message: {
                Text(emptyHint)
            }
            .adaptiveFullScreen(item: $detailWord) { word in
                DictionarySheet(word: word)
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
                        Image(systemName: "character.book.closed")
                            .font(.system(size: 16, weight: .medium))
                            .foregroundColor(.brandAccent)
                        Text("生词本")
                            .font(.system(size: 17, weight: .semibold))
                        Spacer(minLength: 8)
                        Text("\(bookWordsSnapshot?.count ?? 0) 个单词")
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
                            Text("已选 \(selectedBookWords.count)/\(bookWordsSnapshot?.count ?? 0)")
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
                    .accessibilityLabel("筛选生词，已选 \(selectedBookWords.count) / \(bookWordsSnapshot?.count ?? 0)")
                }
            } else {
                Section("范围") {
                    Picker("范围", selection: $scope) {
                        ForEach(QuizScope.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .pickerStyle(.segmented)
                    Text("共 \(scopeWords.count) 个单词")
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
                Text("拼词设置")
            } footer: {
                Text(inputMode == .typing
                     ? "点「检查」或回车提交。"
                     : "按顺序点选。")
            }

            if bookOnly {
                Section("正确作答后") {
                    Toggle("自动移出生词本", isOn: $autoRemoveCorrect)
                }
            }

            Section {
                Button {
                    startSpelling()
                } label: {
                    Text("开始拼词")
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
            WordPracticeFilterSheet(
                words: bookWordsSnapshot ?? [],
                selectedIDs: $selectedBookIDs
            )
        }
    }

    private var emptyHint: String {
        if bookOnly {
            let snapshot = bookWordsSnapshot ?? []
            if snapshot.isEmpty { return "生词本暂无单词。" }
            if selectedBookIDs.isEmpty { return "请至少选择一个单词。" }
            if scopeWords.isEmpty { return "生词本中已无可用单词。" }
            return "所选单词暂无可用题目。"
        }
        switch scope {
        case .weak: return "请先将单词不熟程度标记到 2 以上。"
        case .starred: return "生词本暂无单词。"
        case .current: return "当前词单暂无单词。"
        }
    }

    private func questionView(_ w: VocabWord) -> some View {
        let chars = target
        let pos = w.p?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text("第 \(index + 1) / \(queue.count) 题")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .fixedSize()
                    if !pos.isEmpty {
                        Text(pos)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.brandAccent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color.brandAccent.opacity(0.12)))
                            .accessibilityLabel("词性：\(pos)")
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                Text(store.meaning(for: w))
                    .font(.system(size: 24, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 26)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity)

            if inputMode == .tiles {
                tileSlots(chars)
            } else {
                typingInputArea(chars: chars)
            }

            if solved {
                solvedAnswerView(w)
                    .padding(.top, 14)
            } else {
                instructionView(chars: chars)
                    .padding(.top, 14)
            }

            Spacer(minLength: 10)

            if inputMode == .tiles {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: tileColumns), spacing: 10) {
                    ForEach(tiles) { tile in
                        Button {
                            handleTap(tile)
                        } label: {
                            Text(tile.ch)
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(.primary)
                                .frame(maxWidth: .infinity, minHeight: 52)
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

            HStack(spacing: 10) {
                Button {
                    goPrevious()
                } label: {
                    Label("上一题", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
                .disabled(index == 0)

                if solved {
                    Button {
                        detailWord = w
                    } label: {
                        Label("查看详情", systemImage: "text.magnifyingglass")
                    }
                    .buttonStyle(.bordered)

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
                    .disabled(inputMode == .tiles && picked.count >= chars.count)

                    Button {
                        advance()
                    } label: {
                        Label(index + 1 < queue.count ? "跳过" : "结束", systemImage: "forward.end")
                    }
                    .buttonStyle(.bordered)
                }
            }
            .padding(.top, 14)
            .padding(.bottom, 16)
        }
        .frame(maxWidth: contentMaxWidth)
        .frame(maxWidth: .infinity)
        .onChange(of: typedAnswer) { _, _ in
            typedWrong = false
        }
    }

    private func tileSlots(_ chars: [String]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(chars.enumerated()), id: \.offset) { i, _ in
                    let isPicked = i < picked.count
                    let hint = showHint && i == picked.count
                    let hintChar = hint ? chars[i] : ""
                    let matchedID: String? = (isPicked && i < pickedTileIDs.count)
                        ? "spell-\(pickedTileIDs[i])"
                        : nil
                    slotCell(
                        text: isPicked ? picked[i] : (hintChar.isEmpty ? " " : hintChar),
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

    private func instructionView(chars: [String]) -> some View {
        Group {
            if inputMode == .typing, showHint, let first = chars.first {
                Text("提示：首字为「\(first)」，共 \(chars.count) 个字符")
            } else if inputMode == .typing {
                Text("点「检查」或回车提交。")
            } else {
                Text("按顺序点选。")
            }
        }
        .font(.system(size: 13))
        .foregroundColor(.secondary)
    }

    @ViewBuilder
    private func slotCell(
        text: String,
        isPicked: Bool,
        isHint: Bool,
        matchedID: String?
    ) -> some View {
        let base = Text(text)
            .font(.system(size: 26, weight: .medium))
            .foregroundColor(isPicked ? .brandAccent : (isHint ? .secondary : .clear))
            .frame(minWidth: 36, minHeight: 48)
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

    /// 拼写完成后同时展示书写形（汉字/混合）与假名形，并附音调。
    private func solvedAnswerView(_ w: VocabWord) -> some View {
        let hasKanjiForm = w.w != w.k
        let accent = w.a?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return VStack(spacing: 6) {
            HStack(spacing: 4) {
                Text("✓ 正确")
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.doneGreen)
                PracticeSpeakerButton { playWord(w) }
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if hasKanjiForm {
                    Text(w.w)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(.primary)
                    Text(w.k)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundColor(.secondary)
                } else {
                    Text(w.k)
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(.primary)
                }
                if !accent.isEmpty {
                    Text(accent)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.brandAccent)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
        }
    }

    private var summaryView: some View {
        VStack(spacing: 16) {
            CompletionSeal()
            Text("拼词练习完成")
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
        guard !scopeWords.isEmpty else {
            showEmptyAlert = true
            return
        }
        started = true
        restart()
    }

    private func restartFromSummary() {
        guard !scopeWords.isEmpty else {
            showEmptyAlert = true
            return
        }
        restart()
    }

    private func restart() {
        queue = scopeWords.shuffled()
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
        var items: [SpellTile] = chars.enumerated().map { SpellTile(id: "t\($0.offset)", ch: $0.element) }
        let extraCount = max(2, min(4, 10 - chars.count))
        for i in 0..<extraCount {
            let ch = String(Self.kanaPool.randomElement() ?? "あ")
            items.append(SpellTile(id: "x\(i)", ch: ch))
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

    /// 每题首次答对时计数；从生词本进入并按设置开启时，把该词移出生词本。
    private func registerCorrect(_ word: VocabWord) {
        correctCount += 1
        if bookOnly && autoRemoveCorrect {
            store.unstar(word)
        }
    }

    private func playWord(_ word: VocabWord) {
        SpeechService.shared.speak(word: word, rate: store.settings.speechRate)
    }

    private func saveCurrent() {
        guard current != nil else { return }
        savedStates[index] = SavedSpellState(
            tiles: tiles,
            picked: picked,
            pickedTileIDs: pickedTileIDs,
            typedAnswer: typedAnswer,
            solved: solved,
            showHint: showHint
        )
    }

    private func submitTypedAnswer() {
        guard !solved, let word = current else { return }
        let chars = target
        guard !chars.isEmpty else { return }
        let answer = typedAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return }
        let expected = spellingForm.normalizedAnswer(chars.joined())
        if spellingForm.normalizedAnswer(answer) == expected {
            answerFocused = false
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                solved = true
                registerCorrect(word)
            }
            ToolHaptic.success()
            if autoSpeak { playWord(word) }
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

    private func handleTap(_ tile: SpellTile) {
        guard !solved, let word = current else { return }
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
                    registerCorrect(word)
                }
            }
            ToolHaptic.tap()
            if picked.count == chars.count {
                ToolHaptic.success()
                if autoSpeak { playWord(word) }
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
