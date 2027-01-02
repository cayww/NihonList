import SwiftUI

/// 五十音图：平假名 / 片假名切换，点按任意假名朗读，附带浊音 / 半浊音 / 拗音。
struct KanaTableView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var script: KanaScriptKind = .hiragana
    @State private var activeKana: String? = nil
    @State private var strokeItem: KanaStrokeItem? = nil
    @State private var showsStrokeOnTap = true
    @State private var showPractice = false

    private var contentMaxWidth: CGFloat { horizontalSizeClass == .regular ? PadContentWidth.regular : .infinity }

    private func speak(_ hira: String, display text: String) {
        guard !text.isEmpty else { return }
        activeKana = text
        let rate = Float(store.settings.speechRate)
        if let clip = KanaCatalog.clipKey(for: hira) {
            // 优先播随包附带的真人录音，缺失时由 speakKana 内部回退系统 TTS
            SpeechService.shared.speakKana(clip: clip, text: text, rate: rate)
        } else {
            SpeechService.shared.speak(text, language: "ja-JP", rate: rate)
        }
        ToolHaptic.tap()
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("假名", selection: $script) {
                        ForEach(KanaScriptKind.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    HStack(spacing: 12) {
                        Text(showsStrokeOnTap ? "点按任意假名查看笔顺与发音" : "点按任意假名听发音")
                            .font(.system(size: 13))
                            .foregroundColor(.secondary)
                        Spacer(minLength: 8)
                        Toggle("点击显示笔顺弹窗", isOn: $showsStrokeOnTap)
                            .labelsHidden()
                            .tint(.brandAccent)
                    }

                    // 清音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("清音")
                        ForEach(Array(KanaCatalog.baseRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(0..<KanaCatalog.colCount, id: \.self) { c in
                                    kanaCell(row[c])
                                        .frame(maxWidth: .infinity)
                                }
                            }
                        }
                        // ん 与お列对齐
                        HStack(spacing: 4) {
                            ForEach(0..<KanaCatalog.colCount, id: \.self) { c in
                                kanaCell(c == KanaCatalog.colCount - 1 ? "ん" : "")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }

                    // 浊音 / 半浊音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("浊音 · 半浊音")
                        ForEach(Array(KanaCatalog.voicedRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(0..<KanaCatalog.colCount, id: \.self) { c in
                                    if let semi = row.semi {
                                        VStack(spacing: 4) {
                                            kanaCell(row.voiced[c])
                                            kanaCell(semi[c])
                                        }
                                        .frame(maxWidth: .infinity)
                                    } else {
                                        kanaCell(row.voiced[c])
                                            .frame(maxWidth: .infinity)
                                    }
                                }
                            }
                        }
                    }

                    // 拗音
                    VStack(alignment: .leading, spacing: 8) {
                        sectionTitle("拗音")
                        LazyVGrid(
                            columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3),
                            spacing: 4
                        ) {
                            ForEach(KanaCatalog.youon, id: \.self) { y in
                                kanaCell(y)
                            }
                        }
                    }
                }
                .padding(16)
                .frame(maxWidth: contentMaxWidth)
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground())
            .navigationTitle("五十音表")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("练习") { showPractice = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { dismiss() }
                }
            }
            .onDisappear { SpeechService.shared.stop() }
            .sheet(item: $strokeItem, onDismiss: { activeKana = nil }) { item in
                KanaStrokeSheet(item: item) {
                    speak(item.hira, display: item.display)
                }
            }
        }
        .presentationDragIndicator(.visible)
        .adaptiveFullScreen(isPresented: $showPractice) {
            KanaPracticeView()
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundColor(.primary)
    }

    /// 传入平假名写法（空串表示空位），内部按当前假名种类显示并附带罗马音。
    private func kanaCell(_ hira: String) -> some View {
        Group {
            if hira.isEmpty {
                Color.clear.frame(height: 46)
            } else {
                let text = script == .hiragana ? hira : KanaCatalog.toKatakana(hira)
                let roman = KanaCatalog.romaji[hira] ?? ""
                let isActive = activeKana == text
                Button {
                    if showsStrokeOnTap {
                        activeKana = text
                        strokeItem = KanaStrokeItem(hira: hira, display: text, romaji: roman)
                    } else {
                        speak(hira, display: text)
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(text)
                            .font(.system(size: 20))
                            .foregroundColor(isActive ? .white : .primary)
                        Text(roman)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundColor(isActive ? Color.white.opacity(0.85) : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isActive ? Color.brandAccent : Color.card)
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }
}
