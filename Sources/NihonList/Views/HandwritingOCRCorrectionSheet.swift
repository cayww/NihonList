import SwiftUI

/// 手写识别结果的手动校正页：逐行修改 OCR 文本，保存后立即用于手写搜索；
/// 被纠正过的词会同时写入本地自定义词库，供后续 Vision 请求参考。
struct HandwritingOCRCorrectionSheet: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let noteKey: String

    @State private var lines: [EditableHandwritingLine] = []
    @State private var fullText = ""
    @State private var usesFullText = false
    @State private var loaded = false
    @State private var isCorrectionListExpanded = false
    @State private var showRerecognizeConfirm = false

    var body: some View {
        NavigationStack {
            Form {
                if !lines.isEmpty {
                    Section {
                        SettingsDisclosureHeader(
                            title: "逐行校正",
                            summary: "\(lines.count) 行",
                            isExpanded: $isCorrectionListExpanded
                        )
                        if isCorrectionListExpanded {
                            ForEach($lines) { $line in
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack(spacing: 8) {
                                        Text("第 \(line.original.page) 页")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundColor(.brandAccent)
                                        Spacer(minLength: 8)
                                        if line.original.confidence > 0 {
                                            Text("置信度 \(Int((line.original.confidence * 100).rounded()))%")
                                                .font(.system(size: 11))
                                                .foregroundColor(.secondary)
                                                .monospacedDigit()
                                        }
                                    }
                                    TextField("识别文本", text: $line.text, axis: .vertical)
                                        .font(.system(size: 15))
                                        .lineLimit(1...4)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }
                } else if usesFullText {
                    Section {
                        TextEditor(text: $fullText)
                            .font(.system(size: 15))
                            .frame(minHeight: 180)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } header: {
                        Text("识别文本")
                    }
                } else {
                    Section {
                        Text("暂无可校正的手写识别结果，请先保存笔记并等待识别完成。")
                            .font(.system(size: 14))
                            .foregroundColor(.secondary)
                    }
                }
                Section {
                    Button {
                        showRerecognizeConfirm = true
                    } label: {
                        Label("重新识别整篇", systemImage: "arrow.clockwise")
                    }
                    .confirmationDialog(
                        "重新识别整篇？",
                        isPresented: $showRerecognizeConfirm,
                        titleVisibility: .visible
                    ) {
                        Button("重新识别", role: .destructive) {
                            store.resetHandwritingOCRForFreshRecognition(for: noteKey)
                            HandwritingOCRService.shared.scheduleRecognition(for: noteKey, store: store, force: true)
                            dismiss()
                        }
                        Button("取消", role: .cancel) {}
                    } message: {
                        Text("现有识别文本和手动校正会被替换为按当前墨迹重新识别的结果。")
                    }
                }
            }
            .navigationTitle("校正手写识别")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if !lines.isEmpty || usesFullText {
                        Button("保存") {
                            saveCorrection()
                        }
                    }
                }
            }
            .onAppear(perform: load)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let note = store.state.notes?[noteKey] else { return }
        if let savedLines = note.handwritingOCRLines, !savedLines.isEmpty {
            lines = savedLines.map { EditableHandwritingLine(original: $0, text: $0.text) }
            usesFullText = false
        } else if let text = note.handwritingOCRText,
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            fullText = text
            usesFullText = true
        }
    }

    private func saveCorrection() {
        if usesFullText && lines.isEmpty {
            let trimmed = fullText.trimmingCharacters(in: .whitespacesAndNewlines)
            HandwritingOCRService.recordCorrectedWords([trimmed])
            store.applyHandwritingOCRCorrection(text: trimmed, lines: nil, for: noteKey)
        } else {
            var correctedLines: [NoteHandwritingLine] = []
            var correctedTexts: [String] = []
            for draft in lines {
                let trimmed = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }
                var line = draft.original
                let originalText = draft.original.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed != originalText {
                    line.alternatives = nil
                    correctedTexts.append(trimmed)
                }
                line.text = trimmed
                correctedLines.append(line)
            }
            if !correctedTexts.isEmpty {
                HandwritingOCRService.recordCorrectedWords(correctedTexts)
            }
            store.applyHandwritingOCRCorrection(
                text: correctedLines.map(\.text).joined(separator: "\n"),
                lines: correctedLines,
                for: noteKey
            )
        }
        ToolHaptic.success()
        dismiss()
    }
}

private struct EditableHandwritingLine: Identifiable {
    let id = UUID()
    let original: NoteHandwritingLine
    var text: String
}