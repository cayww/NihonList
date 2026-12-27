import SwiftUI

/// 语法详情：含义、接续、说明、注意、例句与辨析。
struct GrammarDetailView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appAnimationsEnabled) private var appAnimationsEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var grammarAudioMapReady = false
    let point: GrammarPoint

    private var motionAllowed: Bool { appAnimationsEnabled && !reduceMotion }

    @State private var expandedJP: Set<Int> = []
    @State private var aiText: String?
    @State private var aiError: String?
    @State private var aiLoading = false
    @State private var showNote = false
    @State private var showEditor = false

    private var state: GrammarState { store.grammarState(point.id) }
    private var displayMeaning: String { store.grammarMeaning(for: point) }

    /// 系统提供日语 TTS 语音时才显示朗读按钮；没有对应语音时不发音也不显示入口。
    private var ttsAvailable: Bool { SpeechService.japaneseTTSAvailable }

    private func speak(raw: String, speech: String) {
        SpeechService.shared.speakExample(
            rawText: raw,
            fallbackSpeech: speech,
            kind: .grammar,
            rate: Float(store.settings.speechRate)
        )
    }

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 10) {
                        Text(point.pattern)
                            .font(.system(size: 26, weight: .bold))
                            .fixedSize(horizontal: false, vertical: true)
                        if ttsAvailable || (grammarAudioMapReady && ExampleAudioCache.shared.hasAudio(for: point.pattern, kind: .grammar)),
                           let speech = GrammarSpeech.patternText(point.pattern) {
                            Button {
                                speak(raw: point.pattern, speech: speech)
                            } label: {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundColor(.brandAccent)
                                    .frame(width: 34, height: 34)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("朗读句型")
                        }
                    }
                    HStack(spacing: 6) {
                        tag(point.level, color: .brandAccent)
                        if !point.category.isEmpty {
                            tag(point.category, color: .secondary)
                        }
                        if point.basis == "基准外" {
                            tag("基准外", color: .brandOrange)
                        }
                    }
                    if !displayMeaning.isEmpty {
                        Text(displayMeaning)
                            .font(.system(size: 17))
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 4)
            }

            aiSection

            ForEach(Array(point.senses.enumerated()), id: \.offset) { index, sense in
                Section {
                    let senseMeaning = (index == 0 ? state.meaningOverride : nil) ?? sense.meaning
                    if !senseMeaning.isEmpty {
                        field("含义", senseMeaning, emphasized: true)
                    }
                    if !sense.jpMeaning.isEmpty {
                        field("日文释义", sense.jpMeaning)
                    }
                    if !sense.connection.isEmpty {
                        field("接续", sense.connection)
                    }
                    if !sense.explainCN.isEmpty {
                        field("说明", sense.explainCN)
                    }
                    if !sense.attentionCN.isEmpty {
                        field("注意", sense.attentionCN)
                    }
                    if !sense.explainJP.isEmpty || !sense.attentionJP.isEmpty {
                        DisclosureGroup("日文说明", isExpanded: Binding(
                            get: { expandedJP.contains(index) },
                            set: { isOn in
                                if isOn { expandedJP.insert(index) } else { expandedJP.remove(index) }
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 8) {
                                if !sense.explainJP.isEmpty {
                                    Text(sense.explainJP)
                                        .font(.system(size: 15))
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                if !sense.attentionJP.isEmpty {
                                    Text(sense.attentionJP)
                                        .font(.system(size: 15))
                                        .foregroundColor(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 4)
                        }
                    }
                    if !sense.examples.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("例句")
                                .font(.system(size: 14, weight: .medium))
                                .foregroundColor(.secondary)
                            ForEach(Array(sense.examples.enumerated()), id: \.offset) { _, example in
                                HStack(alignment: .top, spacing: 8) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        GrammarHighlightedText(raw: example.jp)
                                            .font(.system(size: 16))
                                            .fixedSize(horizontal: false, vertical: true)
                                        if let reading = example.r, !reading.isEmpty, reading != example.jp {
                                            Text(reading)
                                                .font(.system(size: 13))
                                                .foregroundColor(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                        if !example.zh.isEmpty {
                                            Text(example.zh)
                                                .font(.system(size: 15))
                                                .foregroundColor(.secondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                        }
                                    }
                                    if ttsAvailable || (grammarAudioMapReady && ExampleAudioCache.shared.hasAudio(for: example.jp, kind: .grammar)),
                                       let speech = GrammarSpeech.exampleText(example.jp) {
                                        Button {
                                            speak(raw: example.jp, speech: speech)
                                        } label: {
                                            Image(systemName: "speaker.wave.2.fill")
                                                .font(.system(size: 14, weight: .medium))
                                                .foregroundColor(.brandAccent)
                                                .frame(width: 32, height: 32)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel("朗读例句")
                                    }
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text(point.senses.count > 1 ? "用法 \(index + 1)" : "用法")
                }
            }

            if !point.comparisons.isEmpty {
                Section("辨析") {
                    ForEach(Array(point.comparisons.enumerated()), id: \.offset) { _, comparison in
                        VStack(alignment: .leading, spacing: 4) {
                            if !comparison.names.isEmpty {
                                Text(comparison.names.joined(separator: " / "))
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundColor(.brandAccent)
                            }
                            Text(comparison.text)
                                .font(.system(size: 15))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }

            if !point.similar.isEmpty {
                Section("近义 / 关联") {
                    Text(point.similar.joined(separator: "、"))
                        .font(.system(size: 15))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .listStyle(.insetGrouped)
        .frame(maxWidth: PadContentWidth.regular)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AppBackground())
        .navigationTitle("语法详情")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            expandedJP = Set(point.senses.indices)
            if aiText == nil {
                aiText = store.cachedAIExplanation(kind: .grammar, id: point.id)
            }
        }
        .task {
            await ExampleAudioCache.shared.load(.grammar)
            grammarAudioMapReady = true
        }
        .onDisappear {
            SpeechService.shared.stop()
        }
        .sheet(isPresented: $showEditor) {
            GrammarMeaningEditor(point: point)
        }
        .fullScreenCover(isPresented: $showNote) {
            let key = "grammar:\(point.id)"
            let savedNote = store.state.notes?[key]
            NoteEditorView(
                noteKey: key,
                title: point.pattern,
                subtitle: displayMeaning,
                initialText: store.note(for: key),
                initialInkData: store.noteInk(for: key),
                initialPaperStyle: savedNote?.paperStyle ?? .blank,
                initialPaperDensity: savedNote?.paperDensity ?? .standard,
                initialHandwritingPageCount: savedNote?.handwritingPageCount ?? 1,
                initialHandwritingPageHeight: savedNote?.handwritingPageHeight
            )
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    showEditor = true
                } label: {
                    Image(systemName: "pencil")
                }
                .accessibilityLabel("编辑含义")

                Button {
                    showNote = true
                } label: {
                    Image(systemName: "note.text")
                        .foregroundColor(store.hasNote(for: "grammar:\(point.id)") ? .brandAccent : .primary)
                }
                .accessibilityLabel("笔记")

                Button {
                    withAnimation(motionAllowed ? MotionSpec.state : nil) {
                        store.toggleGrammarStarred(point.id)
                    }
                    ToolHaptic.tap()
                } label: {
                    Image(systemName: state.starred ? "text.book.closed.fill" : "text.book.closed")
                        .foregroundColor(state.starred ? .brandAccent : .primary)
                        .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                }
                .accessibilityLabel(state.starred ? "移出语法本" : "加入语法本")

                Button {
                    let wasMastered = state.mastered
                    withAnimation(motionAllowed ? MotionSpec.state : nil) {
                        store.toggleGrammarMastered(point.id)
                    }
                    ToolHaptic.success()
                    store.toast = wasMastered ? "已取消掌握" : "已标记为掌握"
                } label: {
                    Image(systemName: state.mastered ? "checkmark.circle.fill" : "checkmark.circle")
                        .foregroundColor(state.mastered ? .doneGreen : .primary)
                        .contentTransition(motionAllowed ? .symbolEffect(.replace) : .identity)
                }
                .accessibilityLabel(state.mastered ? "取消掌握" : "掌握")

                Button("完成") { dismiss() }
            }
        }
    }

    private var aiSection: some View {
        Section("AI 释义") {
            if let aiText {
                VStack(alignment: .leading, spacing: 6) {
                    MarkdownContentView(source: aiText)
                        .textSelection(.enabled)
                    Text("AI 生成，仅供参考")
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                }
                .padding(.vertical, 2)
                .transition(appAnimationsEnabled ? .opacity : .identity)
            }
            if let aiError {
                Text(aiError)
                    .font(.system(size: 14))
                    .foregroundColor(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !AIService.isConfigured(store.settings) {
                NavigationLink {
                    AISettingsView()
                } label: {
                    Label("配置 AI 释义", systemImage: "key")
                }
            } else {
                Button {
                    generateAIExplanation()
                } label: {
                    HStack(spacing: 8) {
                        Text(aiText == nil ? "生成 AI 释义" : "重新生成")
                        Spacer(minLength: 8)
                        ZStack {
                            if aiLoading {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .frame(width: 18, height: 18)
                    }
                }
                .disabled(aiLoading)
            }
        }
    }

    private func generateAIExplanation() {
        aiLoading = true
        aiError = nil
        let point = self.point
        let settings = store.settings
        Task {
            do {
                let result = try await AIService.explain(grammar: point, settings: settings)
                store.saveAIExplanation(kind: .grammar, id: point.id, content: result)
                withAnimation(motionAllowed ? MotionSpec.state : nil) {
                    aiText = result
                    aiLoading = false
                }
            } catch {
                aiError = error.localizedDescription
                aiLoading = false
            }
        }
    }

    private func tag(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(color)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }

    private func field(_ title: String, _ content: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.secondary)
            Text(content)
                .font(.system(size: emphasized ? 16 : 15, weight: emphasized ? .medium : .regular))
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 2)
    }
}

/// 修改语法中文含义：与单词释义编辑保持一致，保存后语法详情、列表、笔记与搜索统一使用新含义。
struct GrammarMeaningEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let point: GrammarPoint

    @State private var text: String = ""
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section("语法") {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(point.pattern)
                            .font(.system(size: 22, weight: .medium))
                        if !point.kana.isEmpty, point.kana != point.pattern {
                            Text(point.kana)
                                .font(.system(size: 14))
                                .foregroundColor(.secondary)
                        }
                    }
                }
                Section("中文含义") {
                    TextEditor(text: $text)
                        .font(.system(size: 16))
                        .frame(minHeight: 140)
                }
                Section {
                    Button("恢复默认含义") {
                        text = point.displayMeaning
                    }
                }
            }
            .navigationTitle("编辑含义")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        store.setGrammarMeaning(for: point, text: text)
                        dismiss()
                    }
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                text = store.grammarMeaning(for: point)
            }
        }
    }
}

/// 把例句中的 <hi>…</hi> 渲染为朱色加粗，其余标签忽略。
struct GrammarHighlightedText: View {
    let raw: String

    var body: some View {
        GrammarHighlightBuilder.build(raw)
    }
}

enum GrammarHighlightBuilder {
    static func build(_ raw: String) -> Text {
        var result = Text("")
        var buffer = ""
        var highlighted = false
        var index = raw.startIndex

        func flush() {
            guard !buffer.isEmpty else { return }
            let piece = Text(buffer)
            if highlighted {
                result = result + piece.foregroundColor(.brandAccent).fontWeight(.semibold)
            } else {
                result = result + piece
            }
            buffer = ""
        }

        while index < raw.endIndex {
            let ch = raw[index]
            if ch == "<", let close = raw[index...].firstIndex(of: ">") {
                flush()
                let tag = String(raw[raw.index(after: index)..<close])
                if tag == "hi" {
                    highlighted = true
                } else if tag == "/hi" {
                    highlighted = false
                }
                index = raw.index(after: close)
                continue
            }
            buffer.append(ch)
            index = raw.index(after: index)
        }
        flush()
        return result
    }
}
