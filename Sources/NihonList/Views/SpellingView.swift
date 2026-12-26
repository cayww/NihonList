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

enum SpellingInputMode: String, CaseIterable, Identifiable {
    case tiles
    case typing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .tiles: return "点选字符"
        case .typing: return "键盘输入"
        }
    }
}

enum SpellingForm: String, CaseIterable, Identifiable {
    case kana
    case japanese

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kana: return "纯假名"
        case .japanese: return "日文书写"
        }
    }

    var explanation: String {
        switch self {
        case .kana: return "仅按假名读音作答。"
        case .japanese: return "按日文标准书写形式作答，纯假名词保持假名。"
        }
    }

    func targetText(kana: String, japanese: String) -> String {
        switch self {
        case .kana:
            return kana
        case .japanese:
            return japanese.isEmpty ? kana : japanese
        }
    }

    func targetText(for word: VocabWord) -> String {
        targetText(kana: word.k, japanese: word.w)
    }

    func targetCharacters(from text: String) -> [String] {
        text.filter { !$0.isWhitespace }.map { String($0) }
    }

    func targetCharacters(for word: VocabWord) -> [String] {
        targetCharacters(from: targetText(for: word))
    }

    func targetCharacters(kana: String, japanese: String) -> [String] {
        targetCharacters(from: targetText(kana: kana, japanese: japanese))
    }

    /// 打字输入归一化：全半角统一、去空白、片假名转平假名、忽略大小写；
    /// 同时把「〜 / ∼ / ~ / ～」「_」等占位符以及弯引号统一，避免用户被词库排版符号卡住。
    /// 日文书写形下再走一遍公共归一化，兼容简体中文输入（时间 → 時間、对 → 対）。
    func normalizedAnswer(_ text: String) -> String {
        let compact = String(text.precomposedStringWithCompatibilityMapping.filter { !$0.isWhitespace })
        let cleaned = Self.toHiragana(compact)
            .lowercased()
            .replacingOccurrences(of: "~", with: "")
            .replacingOccurrences(of: "～", with: "")
            .replacingOccurrences(of: "∼", with: "")
            .replacingOccurrences(of: "〜", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "“", with: "\"")
            .replacingOccurrences(of: "”", with: "\"")
        guard self == .japanese else { return cleaned }
        return SearchTextNormalizer.normalize(cleaned)
    }

    private static func toHiragana(_ text: String) -> String {
        var out = String()
        out.reserveCapacity(text.utf8.count)
        for scalar in text.unicodeScalars {
            let value = scalar.value
            let shouldConvert = (0x30A1...0x30F6).contains(value) || (0x30FD...0x30FE).contains(value)
            if shouldConvert, let mapped = Unicode.Scalar(value - 0x60) {
                out.unicodeScalars.append(mapped)
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        return out
    }
}

/// 拼词模式：给出释义与单词，支持点选卡片或打字输入；可按纯假名读音或日式汉字写法拼词。
struct SpellingView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var tileNamespace
    @AppStorage("spellingInputMode") private var inputModeRaw = SpellingInputMode.tiles.rawValue
    @AppStorage("spellingForm") private var formRaw = SpellingForm.kana.rawValue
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

    @State private var scope: QuizScope = .current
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

    private var wideLayout: Bool { horizontalSizeClass == .regular }
    private var contentMaxWidth: CGFloat { wideLayout ? 720 : .infinity }
    private var tileColumns: Int { wideLayout ? 8 : 5 }

    private var scopeWords: [VocabWord] {
        scope.words(in: store)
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
            .sheet(item: $detailWord) { word in
                DictionarySheet(word: word)
            }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: Setup

    private var setupView: some View {
        Form {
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
            } header: {
                Text("拼词设置")
            } footer: {
                Text(inputMode == .typing
                     ? "支持日文输入法，点「检查」或回车提交。"
                     : "按顺序点选字符卡片。")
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
    }

    private var emptyHint: String {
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
                    Spacer(minLength: 8)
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
        case .kana: return "输入假名读音"
        case .japanese: return "输入日文书写"
        }
    }

    private func instructionView(chars: [String]) -> some View {
        Group {
            if inputMode == .typing, showHint, let first = chars.first {
                Text("提示：首字为「\(first)」，共 \(chars.count) 个字符")
            } else if inputMode == .typing {
                Text("输入后点「检查」或按回车提交。")
            } else if spellingForm == .kana {
                Text("按顺序点选假名。")
            } else {
                Text("按顺序点选字符。")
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
            .foregroundColor(isPicked ? .brandBlue : (isHint ? .secondary : .clear))
            .frame(minWidth: 36, minHeight: 48)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isHint ? Color.brandBlue.opacity(0.07) : Color.softFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(isHint ? Color.brandBlue.opacity(0.4) : Color.clear, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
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
            Text("✓ 正确")
                .font(.system(size: 16, weight: .medium))
                .foregroundColor(.doneGreen)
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
                Button("再来一轮") { restart() }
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
        guard !solved, current != nil else { return }
        let chars = target
        guard !chars.isEmpty else { return }
        let answer = typedAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else { return }
        let expected = spellingForm.normalizedAnswer(chars.joined())
        if spellingForm.normalizedAnswer(answer) == expected {
            answerFocused = false
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                solved = true
                correctCount += 1
            }
            ToolHaptic.success()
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
        guard !solved, current != nil else { return }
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
                    correctCount += 1
                }
            }
            ToolHaptic.tap()
            if picked.count == chars.count {
                ToolHaptic.success()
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
