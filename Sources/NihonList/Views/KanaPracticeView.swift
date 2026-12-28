import SwiftUI

/// 五十音练习：沿用强化测试与拼词模式的交互，支持看假名选读音、看读音选假名、听音选假名、
/// 平片假名互换与拼假名；答完沿用「答完自动发音」开关，答错的假名会在之后优先出题。
struct KanaPracticeView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @AppStorage("practiceAutoSpeak") private var autoSpeak = true

    @State private var scope: KanaPracticeScope = .seion
    @State private var scriptChoice: KanaPracticeScript = .hiragana
    @State private var mode: KanaPracticeMode = .mixed
    @State private var onlyMistakes = false
    @State private var questions: [KanaQuestion] = []
    @State private var index = 0
    @State private var selected: Int?
    @State private var correctCount = 0
    @State private var wrongItems: [KanaItem] = []
    @State private var finished = false
    @State private var showEmptyAlert = false
    @State private var detailStroke: KanaStrokeItem?

    // 拼假名模式
    @State private var remainingTiles: [KanaTile] = []
    @State private var pickedTiles: [String] = []
    @State private var wrongTileID: String?
    @State private var shakeCounts: [String: Int] = [:]
    @State private var spellingSolved = false
    @State private var showHint = false

    @State private var mistakes: [String: Int] = KanaMistakeStore.shared.counts

    private var currentQuestion: KanaQuestion? {
        index >= 0 && index < questions.count ? questions[index] : nil
    }

    private var isAnswered: Bool {
        guard let q = currentQuestion else { return false }
        return q.mode == .spelling ? spellingSolved : selected != nil
    }

    private var scopeItems: [KanaItem] {
        KanaCatalog.items(in: scope.groups)
    }

    private var weakCount: Int {
        scopeItems.filter { (mistakes[$0.hira] ?? 0) > 0 }.count
    }

    var body: some View {
        NavigationStack {
            Group {
                if questions.isEmpty {
                    setupView
                } else if finished {
                    resultView
                } else {
                    questionView
                }
            }
            .frame(maxWidth: PadContentWidth.regular)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("五十音练习")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
            }
            .adaptiveFullScreen(item: $detailStroke) { item in
                KanaStrokeSheet(item: item) {
                    speak(hira: item.hira, display: item.display)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .onDisappear { SpeechService.shared.stop() }
    }

    // MARK: - Setup

    private var setupView: some View {
        Form {
            Section("范围") {
                Picker("范围", selection: $scope) {
                    ForEach(KanaPracticeScope.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                Text("共 \(scopeItems.count) 个假名")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
            }

            Section("假名") {
                Picker("假名", selection: $scriptChoice) {
                    ForEach(KanaPracticeScript.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                .pickerStyle(.segmented)
            }

            Section("题型") {
                Picker("题型", selection: $mode) {
                    ForEach(KanaPracticeMode.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
            }

            Section {
                Toggle("自动发音", isOn: $autoSpeak)
                if weakCount > 0 {
                    Toggle("只练错题（\(weakCount)）", isOn: $onlyMistakes)
                }
            } header: {
                Text("答题后")
            } footer: {
                Text("答错的假名会在之后的练习里优先出现。")
            }

            Section {
                Button {
                    start()
                } label: {
                    Text("开始练习")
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
        .readableFormWidth()
        .onChange(of: scope) { _, _ in
            if weakCount == 0 { onlyMistakes = false }
        }
        .alert("暂无可练假名", isPresented: $showEmptyAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("当前范围没有可练习的假名。")
        }
    }

    // MARK: - Question

    private var questionView: some View {
        ScrollView {
            if let q = currentQuestion {
                VStack(spacing: 18) {
                    headerView
                    if q.mode == .spelling {
                        spellingPromptView(q)
                        spellingArea(q)
                    } else {
                        choicePromptView(q)
                        optionsGrid(q)
                    }
                    bottomActions(q)
                }
                .padding(20)
                .frame(maxWidth: 620)
                .frame(maxWidth: .infinity)
            }
        }
        .background(Color(.systemGroupedBackground))
        .task(id: index) {
            playListenPromptIfNeeded(currentQuestion)
        }
    }

    private var headerView: some View {
        VStack(spacing: 8) {
            HStack {
                Text("第 \(index + 1) / \(questions.count) 题")
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                Spacer()
                Text("正确 \(correctCount)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(.secondary)
            }
            ProgressView(value: Double(index + 1), total: Double(max(1, questions.count)))
                .tint(.brandAccent)
        }
    }

    @ViewBuilder
    private func choicePromptView(_ q: KanaQuestion) -> some View {
        switch q.mode {
        case .kanaToRomaji, .hiraKataSwap:
            VStack(spacing: 8) {
                Text(q.prompt)
                    .font(.system(size: 56, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .lineLimit(1)
                Text(q.subtitle)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                if isAnswered {
                    PracticeSpeakerButton { speak(q.item, script: q.script) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

        case .romajiToKana:
            VStack(spacing: 8) {
                Text(q.prompt)
                    .font(.system(size: 42, weight: .semibold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(q.subtitle)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                if isAnswered {
                    HStack(spacing: 4) {
                        Text(q.item.display(q.script))
                            .font(.system(size: 24, weight: .semibold))
                        PracticeSpeakerButton { speak(q.item, script: q.script) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)

        case .listenToKana:
            // 听音选假名的喇叭是题面本身，答题前即可重播；答完后按开关自动发音并显示答案。
            VStack(spacing: 10) {
                Button {
                    speak(q.item, script: q.script)
                } label: {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.brandAccent)
                        .frame(width: 72, height: 72)
                        .background(Circle().fill(Color.card))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("播放发音")
                Text(q.subtitle)
                    .font(.system(size: 15))
                    .foregroundColor(.secondary)
                if isAnswered {
                    HStack(spacing: 4) {
                        Text(q.item.display(q.script))
                            .font(.system(size: 24, weight: .semibold))
                        PracticeSpeakerButton { speak(q.item, script: q.script) }
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)

        default:
            EmptyView()
        }
    }

    private func optionsGrid(_ q: KanaQuestion) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { offset, option in
                optionButton(offset: offset, text: option, question: q)
            }
        }
    }

    private func optionButton(offset: Int, text: String, question q: KanaQuestion) -> some View {
        let answered = selected != nil
        let isCorrect = offset == q.answerIndex
        let isPicked = selected == offset
        var borderColor: Color = .clear
        var fillColor: Color = Color.card
        var textColor: Color = .primary
        var symbol: String? = nil

        if answered {
            if isCorrect {
                borderColor = .doneGreen
                fillColor = Color.doneGreen.opacity(0.10)
                symbol = "checkmark.circle.fill"
            } else if isPicked {
                borderColor = .red
                fillColor = Color.red.opacity(0.10)
                symbol = "xmark.circle.fill"
            } else {
                textColor = .secondary
            }
        }

        let isKana = q.mode != .kanaToRomaji
        return Button {
            choose(offset, question: q)
        } label: {
            HStack(spacing: 8) {
                Text(text)
                    .font(isKana
                          ? .system(size: 24, weight: .medium)
                          : .system(size: 20, weight: .medium, design: .rounded))
                    .foregroundColor(textColor)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let symbol {
                    FeedbackSymbol(
                        name: symbol,
                        color: isCorrect ? .doneGreen : .red
                    )
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(fillColor))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(borderColor, lineWidth: 1.2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(answered)
        .accessibilityLabel(text)
    }

    private func spellingPromptView(_ q: KanaQuestion) -> some View {
        VStack(spacing: 8) {
            Text(q.prompt)
                .font(.system(size: 40, weight: .semibold, design: .rounded))
                .multilineTextAlignment(.center)
            Text(q.subtitle)
                .font(.system(size: 15))
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
    }

    private func spellingArea(_ q: KanaQuestion) -> some View {
        VStack(spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(q.targetChars.enumerated()), id: \.offset) { ordinal, ch in
                        let isPicked = ordinal < pickedTiles.count
                        let isHint = showHint && ordinal == pickedTiles.count
                        Text(isPicked ? pickedTiles[ordinal] : (isHint ? ch : " "))
                            .font(.system(size: 28, weight: .medium))
                            .foregroundColor(isPicked ? .brandAccent : (isHint ? .secondary : .clear))
                            .frame(minWidth: 46, minHeight: 56)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(isHint ? Color.brandAccent.opacity(0.07) : Color.softFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(isHint ? Color.brandAccent.opacity(0.4) : Color.clear, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                            )
                    }
                }
                .padding(.horizontal, 4)
            }

            if spellingSolved {
                HStack(spacing: 4) {
                    Text("✓ 正确：\(q.item.display(q.script))（\(q.prompt)）")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundColor(.doneGreen)
                        .multilineTextAlignment(.center)
                    PracticeSpeakerButton { speak(q.item, script: q.script) }
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                    ForEach(remainingTiles) { tile in
                        Button {
                            handleTileTap(tile, question: q)
                        } label: {
                            Text(tile.ch)
                                .font(.system(size: 24, weight: .medium))
                                .foregroundColor(.primary)
                                .frame(maxWidth: .infinity, minHeight: 52)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(wrongTileID == tile.id ? Color.red.opacity(0.22) : Color.softFill)
                                )
                                .modifier(ShakeEffect(animatableData: CGFloat(shakeCounts[tile.id] ?? 0)))
                        }
                        .buttonStyle(.plain)
                        .disabled(spellingSolved)
                    }
                }
                .animation(motionAllowed ? MotionSpec.state : nil, value: remainingTiles.count)
            }
        }
    }

    @ViewBuilder
    private func bottomActions(_ q: KanaQuestion) -> some View {
        if isAnswered {
            Button {
                advance()
            } label: {
                Text(index + 1 == questions.count ? "查看结果" : "下一题")
                    .font(.system(size: 17, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
            }
            .buttonStyle(.borderedProminent)
            .tint(.accentFill)
        } else if q.mode == .spelling {
            HStack(spacing: 10) {
                Button {
                    withAnimation(motionAllowed ? MotionSpec.quick : nil) { showHint = true }
                } label: {
                    Label("提示", systemImage: "lightbulb")
                }
                .buttonStyle(.bordered)
                .disabled(showHint)

                Button {
                    skipSpelling(q)
                } label: {
                    Label(index + 1 < questions.count ? "跳过" : "结束", systemImage: "forward.end")
                }
                .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Result

    private var resultView: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(spacing: 6) {
                    Text("\(correctCount) / \(questions.count)")
                        .font(.system(size: 40, weight: .bold))
                        .monospacedDigit()
                    Text("答对 \(correctCount) 题")
                        .font(.system(size: 15))
                        .foregroundColor(.secondary)
                }
                .padding(.top, 16)

                if !wrongItems.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("错题")
                            .font(.system(size: 16, weight: .semibold))
                        ForEach(wrongItems) { item in
                            Button {
                                detailStroke = KanaStrokeItem(
                                    hira: item.hira,
                                    display: item.display(scriptChoice.script),
                                    romaji: item.romaji
                                )
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(item.hira)
                                        .font(.system(size: 20, weight: .semibold))
                                    Text(item.kata)
                                        .font(.system(size: 16))
                                        .foregroundColor(.secondary)
                                    Spacer(minLength: 8)
                                    Text(item.romaji)
                                        .font(.system(size: 14, weight: .medium, design: .rounded))
                                        .foregroundColor(.secondary)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(.secondary.opacity(0.6))
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            Divider()
                        }
                        Text("点条目查看笔顺与发音")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.card))
                }

                Button {
                    start()
                } label: {
                    Text("再来一组")
                        .font(.system(size: 17, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.accentFill)

                Button("完成") { dismiss() }
                    .font(.system(size: 16))
            }
            .padding(20)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity)
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - Logic

    private func start() {
        let pool = scopeItems
        let weak = pool.filter { (mistakes[$0.hira] ?? 0) > 0 }.shuffled()
        let rest = pool.filter { (mistakes[$0.hira] ?? 0) == 0 }.shuffled()
        let onlyWeak = onlyMistakes && !weak.isEmpty
        let ordered = onlyWeak ? weak : weak + rest
        let picked = Array(ordered.prefix(min(10, ordered.count)))
        guard !picked.isEmpty else {
            showEmptyAlert = true
            return
        }
        questions = picked.map { makeQuestion(for: $0) }
        index = 0
        correctCount = 0
        wrongItems = []
        finished = false
        resetForNewQuestion()
    }

    private func makeQuestion(for item: KanaItem) -> KanaQuestion {
        let resolved: KanaPracticeMode
        if mode == .mixed {
            resolved = [
                KanaPracticeMode.kanaToRomaji,
                .romajiToKana,
                .listenToKana,
                .hiraKataSwap,
                .spelling,
            ].randomElement() ?? .kanaToRomaji
        } else {
            resolved = mode
        }
        let script = scriptChoice.script

        switch resolved {
        case .kanaToRomaji:
            let options = romajiOptions(correct: item.romaji, item: item)
            return KanaQuestion(
                item: item,
                mode: resolved,
                script: script,
                prompt: item.display(script),
                subtitle: "\(script.title) → 罗马音",
                options: options,
                answerIndex: options.firstIndex(of: item.romaji) ?? 0,
                tiles: [],
                targetChars: []
            )

        case .romajiToKana:
            let answer = item.display(script)
            let options = kanaOptions(correct: answer, script: script, item: item)
            return KanaQuestion(
                item: item,
                mode: resolved,
                script: script,
                prompt: item.romaji,
                subtitle: "罗马音 → \(script.title)",
                options: options,
                answerIndex: options.firstIndex(of: answer) ?? 0,
                tiles: [],
                targetChars: []
            )

        case .listenToKana:
            let answer = item.display(script)
            let options = kanaOptions(correct: answer, script: script, item: item)
            return KanaQuestion(
                item: item,
                mode: resolved,
                script: script,
                prompt: "",
                subtitle: "听发音 → \(script.title)",
                options: options,
                answerIndex: options.firstIndex(of: answer) ?? 0,
                tiles: [],
                targetChars: []
            )

        case .hiraKataSwap:
            let promptScript: KanaScriptKind = Bool.random() ? .hiragana : .katakana
            let answerScript: KanaScriptKind = promptScript == .hiragana ? .katakana : .hiragana
            let answer = item.display(answerScript)
            let options = kanaOptions(correct: answer, script: answerScript, item: item)
            return KanaQuestion(
                item: item,
                mode: resolved,
                script: answerScript,
                prompt: item.display(promptScript),
                subtitle: "\(promptScript.title) → \(answerScript.title)",
                options: options,
                answerIndex: options.firstIndex(of: answer) ?? 0,
                tiles: [],
                targetChars: []
            )

        case .spelling:
            let target = Array(item.display(script)).map(String.init)
            var tiles: [KanaTile] = target.enumerated().map { KanaTile(id: "t\($0.offset)", ch: $0.element) }
            let allChars = Set(KanaCatalog.allItems.map { $0.display(script) }).filter { $0.count == 1 }
            let extras = allChars.filter { !target.contains($0) }.shuffled().prefix(max(2, 4 - target.count))
            for (i, ch) in extras.enumerated() {
                tiles.append(KanaTile(id: "x\(i)", ch: ch))
            }
            tiles.shuffle()
            return KanaQuestion(
                item: item,
                mode: resolved,
                script: script,
                prompt: item.romaji,
                subtitle: "用\(script.title)拼出读音",
                options: [],
                answerIndex: -1,
                tiles: tiles,
                targetChars: target
            )

        case .mixed:
            return makeQuestion(for: item)
        }
    }

    private func romajiOptions(correct: String, item: KanaItem) -> [String] {
        var values: [String] = []
        let sameGroup = scopeItems.filter { $0.romaji != correct }.shuffled()
        let others = KanaCatalog.allItems.filter { $0.romaji != correct }.shuffled()
        for candidate in sameGroup + others {
            if !values.contains(candidate.romaji) {
                values.append(candidate.romaji)
                if values.count == 3 { break }
            }
        }
        var options = [correct] + values
        options.shuffle()
        return options
    }

    private func kanaOptions(correct: String, script: KanaScriptKind, item: KanaItem) -> [String] {
        var values: [String] = []
        let sameGroup = scopeItems.filter { $0.hira != item.hira && $0.romaji != item.romaji }.shuffled()
        let others = KanaCatalog.allItems.filter { $0.hira != item.hira && $0.romaji != item.romaji }.shuffled()
        for candidate in sameGroup + others {
            let display = candidate.display(script)
            if display != correct && !values.contains(display) {
                values.append(display)
                if values.count == 3 { break }
            }
        }
        var options = [correct] + values
        options.shuffle()
        return options
    }

    private func resetForNewQuestion() {
        selected = nil
        spellingSolved = false
        pickedTiles = []
        wrongTileID = nil
        shakeCounts = [:]
        showHint = false
        remainingTiles = currentQuestion?.tiles ?? []
    }

    private func choose(_ offset: Int, question q: KanaQuestion) {
        guard selected == nil else { return }
        withAnimation(motionAllowed ? MotionSpec.quick : nil) {
            selected = offset
        }
        let correct = offset == q.answerIndex
        recordOutcome(item: q.item, correct: correct)
        if correct {
            ToolHaptic.success()
        } else {
            ToolHaptic.tap()
        }
        if autoSpeak { speak(q.item, script: q.script) }
    }

    private func handleTileTap(_ tile: KanaTile, question q: KanaQuestion) {
        guard !spellingSolved, pickedTiles.count < q.targetChars.count else { return }
        let expected = q.targetChars[pickedTiles.count]
        if tile.ch == expected {
            withAnimation(motionAllowed ? MotionSpec.selection : nil) {
                pickedTiles.append(tile.ch)
                remainingTiles.removeAll { $0.id == tile.id }
                if pickedTiles.count == q.targetChars.count {
                    spellingSolved = true
                }
            }
            ToolHaptic.tap()
            if spellingSolved {
                ToolHaptic.success()
                recordOutcome(item: q.item, correct: true)
                if autoSpeak { speak(q.item, script: q.script) }
            }
        } else {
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

    /// 跳过拼假名：记为答错（但不发音），直接进入下一题或结果页。
    private func skipSpelling(_ q: KanaQuestion) {
        recordOutcome(item: q.item, correct: false)
        advance()
    }

    private func advance() {
        if index + 1 < questions.count {
            index += 1
            resetForNewQuestion()
        } else {
            finished = true
        }
    }

    private func recordOutcome(item: KanaItem, correct: Bool) {
        if correct {
            correctCount += 1
            if let count = mistakes[item.hira], count > 0 {
                mistakes[item.hira] = count - 1
                KanaMistakeStore.shared.save(mistakes)
            }
        } else {
            mistakes[item.hira, default: 0] += 1
            if !wrongItems.contains(where: { $0.hira == item.hira }) {
                wrongItems.append(item)
            }
            KanaMistakeStore.shared.save(mistakes)
        }
    }

    private func playListenPromptIfNeeded(_ q: KanaQuestion?) {
        guard let q, q.mode == .listenToKana else { return }
        speak(q.item, script: q.script)
    }

    private func speak(_ item: KanaItem, script: KanaScriptKind) {
        speak(hira: item.hira, display: item.display(script))
    }

    private func speak(hira: String, display: String) {
        let rate = Float(store.settings.speechRate)
        if let clip = KanaCatalog.clipKey(for: hira) {
            SpeechService.shared.speakKana(clip: clip, text: display, rate: rate)
        } else {
            SpeechService.shared.speak(display, language: "ja-JP", rate: rate)
        }
    }
}

private enum KanaPracticeScope: String, CaseIterable, Identifiable {
    case seion
    case dakuon
    case youon
    case all

    var id: String { rawValue }

    var title: String {
        switch self {
        case .seion: return "清音"
        case .dakuon: return "浊音 · 半浊音"
        case .youon: return "拗音"
        case .all: return "全部"
        }
    }

    var groups: Set<KanaGroup> {
        switch self {
        case .seion: return [.seion]
        case .dakuon: return [.dakuon]
        case .youon: return [.youon]
        case .all: return Set(KanaGroup.allCases)
        }
    }
}

private enum KanaPracticeScript: String, CaseIterable, Identifiable {
    case hiragana
    case katakana

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hiragana: return "平假名"
        case .katakana: return "片假名"
        }
    }

    var script: KanaScriptKind {
        self == .hiragana ? .hiragana : .katakana
    }
}

private enum KanaPracticeMode: String, CaseIterable, Identifiable {
    case mixed
    case kanaToRomaji
    case romajiToKana
    case listenToKana
    case hiraKataSwap
    case spelling

    var id: String { rawValue }

    var title: String {
        switch self {
        case .mixed: return "混合练习"
        case .kanaToRomaji: return "看假名选读音"
        case .romajiToKana: return "看读音选假名"
        case .listenToKana: return "听音选假名"
        case .hiraKataSwap: return "平片假名互换"
        case .spelling: return "拼假名"
        }
    }
}

private struct KanaQuestion: Identifiable {
    let id = UUID()
    let item: KanaItem
    let mode: KanaPracticeMode
    let script: KanaScriptKind
    let prompt: String
    let subtitle: String
    let options: [String]
    let answerIndex: Int
    let tiles: [KanaTile]
    let targetChars: [String]
}

private struct KanaTile: Identifiable, Equatable {
    let id: String
    let ch: String
}

/// 五十音练习的错题计数（按平假名写法存储，仅保存在本机）。
final class KanaMistakeStore {
    static let shared = KanaMistakeStore()

    private let key = "kanaPracticeMistakes"

    private init() {}

    var counts: [String: Int] {
        let raw = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        var result: [String: Int] = [:]
        for (kana, value) in raw {
            if let count = value as? Int, count > 0 {
                result[kana] = count
            }
        }
        return result
    }

    func save(_ counts: [String: Int]) {
        UserDefaults.standard.set(counts, forKey: key)
    }
}
